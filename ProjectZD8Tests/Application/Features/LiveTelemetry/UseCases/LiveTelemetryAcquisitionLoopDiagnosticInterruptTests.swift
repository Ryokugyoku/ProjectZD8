import Foundation
import Synchronization
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `LiveTelemetryAcquisitionLoop+DiagnosticInterrupt` の調停と `LiveTelemetryReceiveTracker` の割り込み控除を検証します。
@MainActor
final class LiveTelemetryAcquisitionLoopDiagnosticInterruptTests: XCTestCase {
    private var fixture: LiveTelemetryAcquisitionLoopFixture?

    /// 動いている取得を止め、期限待ちを解放します。
    ///
    /// 責務: テストごとに応答待ちの要求・期限待ち・取得Taskを片付けます。
    override func tearDown() async throws {
        await fixture?.tearDown()
        fixture = nil
        try await super.tearDown()
    }

    /// ライブ取得中は現在周回の完了・負荷記録直後にだけ割り込みが実行され、次周回開始と競合しないことを検証します。
    ///
    /// 責務: ラウンド境界での順番待ち・割り込み完了後の次周回再開・`excludedInterruptNanoseconds` による途絶回避を確認します。
    func testInterruptRunsStrictlyAtRoundBoundaryAfterLoadRecording() async throws {
        let fixture = LiveTelemetryAcquisitionLoopFixture()
        self.fixture = fixture
        let definitions = LiveTelemetryTestDefinitions.standard([0x0C, 0x0D])
        let collector = await fixture.start(definitions: definitions)

        await fixture.telemetry.release(.responded([0x10]))
        await fixture.waitForSentRequests(2)

        let events = Mutex<[String]>([])
        let gate = AsyncGate()
        let interruptStarted = AsyncFlag()

        let interruptTask = Task {
            try await fixture.loop.executeDiagnosticInterrupt {
                events.withLock { $0.append("diag:start") }
                await interruptStarted.mark()
                await gate.wait()
                fixture.clock.advance(byNanoseconds: AcquisitionStallPolicy.stallThresholdNanoseconds)
                events.withLock { $0.append("diag:end") }
                return "DTC-OK"
            }
        }

        await LiveTelemetryBoundedWaiter.settle(polls: 20)
        XCTAssertEqual(events.withLock { $0 }, [], "周回完了前には割り込みを開始しない")

        fixture.clock.advance(byNanoseconds: 10_000_000)
        await fixture.telemetry.release(.responded([0x20]))

        let started = await LiveTelemetryBoundedWaiter.waitUntil("診断割り込み開始") {
            await interruptStarted.isSet
        }
        XCTAssertTrue(started)
        XCTAssertEqual(fixture.telemetry.sentRequests.count, 2, "割り込み実行中は次周回を送らない")

        await gate.open()
        let result = try await interruptTask.value
        XCTAssertEqual(result, "DTC-OK")

        await fixture.waitForSentRequests(3)
        XCTAssertEqual(events.withLock { $0 }, ["diag:start", "diag:end"])
        XCTAssertEqual(collector.termination, nil, "割り込み所要時間 3 秒が控除され応答途絶にならない")
    }

    /// 途切れ検知・回復中・一時停止中の要求および待機中要求が即座に `.acquisitionPaused` で拒否されることを検証します。
    ///
    /// 責務: `LiveTelemetryAcquisitionRecovery` との物理チャネル競合遮断と、回復完了後の再受付を確認します。
    func testInterruptedAndPausedRejectQueuedAndNewInterruptsImmediatelyWithAcquisitionPaused() async {
        let fixture = LiveTelemetryAcquisitionLoopFixture()
        self.fixture = fixture
        let collector = await fixture.start(definitions: LiveTelemetryTestDefinitions.standard([0x0C, 0x0D]))
        await fixture.telemetry.release(.responded([0x10]))
        await fixture.waitForSentRequests(2)

        let executed = Mutex(false)
        let pendingTask = Task<Void, Error> {
            _ = try await fixture.loop.executeDiagnosticInterrupt {
                executed.withLock { $0 = true }
                return 1
            }
        }
        await LiveTelemetryBoundedWaiter.settle(polls: 20)

        await fixture.telemetry.release(.transportFailure)
        await fixture.waitForPause(of: collector)

        do {
            try await pendingTask.value
            XCTFail("途切れ移行で待機中割り込みは .acquisitionPaused で拒否されるべき")
        } catch let error as DiagnosticTroubleCodeReadError {
            XCTAssertEqual(error, .acquisitionPaused)
        } catch {
            XCTFail("想定外エラー: \(error)")
        }
        XCTAssertFalse(executed.withLock { $0 })

        do {
            _ = try await fixture.loop.executeDiagnosticInterrupt {
                executed.withLock { $0 = true }
                return 2
            }
            XCTFail("一時停止中の新規割り込みは即座に .acquisitionPaused で拒否されるべき")
        } catch let error as DiagnosticTroubleCodeReadError {
            XCTAssertEqual(error, .acquisitionPaused)
        } catch {
            XCTFail("想定外エラー: \(error)")
        }
        XCTAssertFalse(executed.withLock { $0 })

        fixture.linkRecovery.schedule([true])
        await fixture.loop.notify(.linkRestored)
        await fixture.telemetry.answer(1) { _ in .responded([0x30]) }
        let resumed = await LiveTelemetryBoundedWaiter.waitUntil("取得再開") {
            collector.phases.last == .acquiring
        }
        XCTAssertTrue(resumed)

        await fixture.waitForSentRequests(4)
        let recoveredTask = Task {
            try await fixture.loop.executeDiagnosticInterrupt { "RECOVERED" }
        }
        await LiveTelemetryBoundedWaiter.settle(polls: 20)
        await fixture.telemetry.release(.responded([0x31]))
        await fixture.waitForSentRequests(5)
        await fixture.telemetry.release(.responded([0x32]))
        let recoveredValue = try? await recoveredTask.value
        XCTAssertEqual(recoveredValue, "RECOVERED")
    }

    /// `stop(reason:)` および世代交代 `start(_:)` で待機中・実行中の割り込みがリークなくドレイン・完了待機されることを検証します。
    ///
    /// 責務: 待機継続の即時 `CancellationError` 解放と、進行中タスク完了後の `endSession()` 実行順を確認します。
    func testStopAndSupersedingStartDrainPendingAndWaitForActiveDiagnosticTask() async {
        let fixture = LiveTelemetryAcquisitionLoopFixture()
        self.fixture = fixture
        _ = await fixture.start(generation: 1, definitions: LiveTelemetryTestDefinitions.standard([0x0C, 0x0D]))
        await fixture.telemetry.release(.responded([0x10]))
        await fixture.waitForSentRequests(2)

        let pendingTask = Task {
            try await fixture.loop.executeDiagnosticInterrupt { "SHOULD_NOT_RUN" }
        }
        await LiveTelemetryBoundedWaiter.settle(polls: 20)

        let stopTask = Task {
            await fixture.loop.stop(reason: .userDisconnected)
        }
        await fixture.telemetry.release(.cancelled)
        let termination = await stopTask.value
        XCTAssertEqual(termination, .stopped)

        do {
            _ = try await pendingTask.value
            XCTFail("stop により待機要求は CancellationError になるべき")
        } catch is CancellationError {
            XCTAssertEqual(fixture.telemetry.endSessionCount, 1)
        } catch {
            XCTFail("想定外エラー: \(error)")
        }

        _ = await fixture.start(generation: 2, definitions: LiveTelemetryTestDefinitions.standard([0x0C, 0x0D]))
        await fixture.telemetry.release(.responded([0x10]))
        await fixture.waitForSentRequests(4)

        let gen2Pending = Task {
            try await fixture.loop.executeDiagnosticInterrupt { "GEN2_CANCELLED" }
        }
        await LiveTelemetryBoundedWaiter.settle(polls: 20)

        _ = await fixture.start(generation: 3, definitions: LiveTelemetryTestDefinitions.standard([0x0C]))
        await fixture.telemetry.release(.cancelled)

        do {
            _ = try await gen2Pending.value
            XCTFail("世代交代 start により前世代待機要求は CancellationError になるべき")
        } catch is CancellationError {
            XCTAssertTrue(true)
        } catch {
            XCTFail("想定外エラー: \(error)")
        }
    }

    /// 呼び出し側のキャンセル（外部直列待機中・外部実行中）がリークなく伝播し先行・後続を妨げないことを検証します。
    ///
    /// 責務: 待機側のみの解除と、実行中タスクへのキャンセル伝播を確認します。
    func testCallerCancellationOutsidePollingDoesNotLeakOrAffectPrecedingExecution() async throws {
        let fixture = LiveTelemetryAcquisitionLoopFixture()
        self.fixture = fixture

        let firstStarted = AsyncFlag()
        let firstGate = AsyncGate()
        let firstFinished = AsyncFlag()
        let firstTask = Task {
            try await fixture.loop.executeDiagnosticInterrupt {
                await firstStarted.mark()
                await firstGate.wait()
                await firstFinished.mark()
                return "FIRST"
            }
        }
        let didStartFirst = await LiveTelemetryBoundedWaiter.waitUntil("1件目の外部診断開始") {
            await firstStarted.isSet
        }
        XCTAssertTrue(didStartFirst)

        let secondExecuted = Mutex(false)
        let secondTask = Task {
            try await fixture.loop.executeDiagnosticInterrupt {
                secondExecuted.withLock { $0 = true }
                return "SECOND"
            }
        }
        await LiveTelemetryBoundedWaiter.settle(polls: 20)
        secondTask.cancel()

        do {
            _ = try await secondTask.value
            XCTFail("待機中にキャンセルされた2件目は CancellationError になるべき")
        } catch is CancellationError {
            XCTAssertFalse(secondExecuted.withLock { $0 })
        }

        let firstDoneBeforeGate = await firstFinished.isSet
        XCTAssertFalse(firstDoneBeforeGate, "2件目の待機キャンセルは1件目に影響しない")
        await firstGate.open()
        let firstResult = try await firstTask.value
        XCTAssertEqual(firstResult, "FIRST")

        let runningStarted = AsyncFlag()
        let runningCancelled = AsyncFlag()
        let runningTask = Task {
            try await fixture.loop.executeDiagnosticInterrupt {
                await runningStarted.mark()
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(2))
                }
                await runningCancelled.mark()
                throw CancellationError()
            }
        }
        let didStartRunning = await LiveTelemetryBoundedWaiter.waitUntil("キャンセル対象外部診断の開始") {
            await runningStarted.isSet
        }
        XCTAssertTrue(didStartRunning)
        runningTask.cancel()
        do {
            _ = try await runningTask.value
            XCTFail("実行中キャンセルで CancellationError が返るべき")
        } catch is CancellationError {
            let wasCancelled = await runningCancelled.isSet
            XCTAssertTrue(wasCancelled)
        }
    }

    /// ラウンド境界待機中に呼び出し側がキャンセルされた場合は次周回境界でスキップされることを検証します。
    ///
    /// 責務: キャンセル済みキュー要素の除外と継続非リークを確認します。
    func testCallerCancellationInRoundQueueSkipsOperationAtBoundary() async {
        let fixture = LiveTelemetryAcquisitionLoopFixture()
        self.fixture = fixture
        _ = await fixture.start(generation: 1, definitions: LiveTelemetryTestDefinitions.standard([0x0C, 0x0D]))
        await fixture.telemetry.release(.responded([0x10]))
        await fixture.waitForSentRequests(2)

        let queuedExecuted = Mutex(false)
        let queuedTask = Task {
            try await fixture.loop.executeDiagnosticInterrupt {
                queuedExecuted.withLock { $0 = true }
                return "QUEUED"
            }
        }
        await LiveTelemetryBoundedWaiter.settle(polls: 20)
        queuedTask.cancel()
        do {
            _ = try await queuedTask.value
            XCTFail("キュー待機キャンセルで CancellationError が返るべき")
        } catch is CancellationError {
            XCTAssertFalse(queuedExecuted.withLock { $0 })
        } catch {
            XCTFail("想定外エラー: \(error)")
        }
        await fixture.telemetry.release(.responded([0x20]))
        await fixture.waitForSentRequests(3)
        XCTAssertFalse(queuedExecuted.withLock { $0 })
    }

    /// `LiveTelemetryReceiveTracker` の割り込み控除上限 10 秒・真の最終受信時刻保持・正応答後再加算ガードを検証します。
    ///
    /// 責務: 連続割り込みによる途絶判定の無限延長防止と `restart` / `.responded` / `.transportFailure` の整合性を確認します。
    func testReceiveTrackerInterruptExclusionCapAndPostResponseReadditionGuard() {
        let threshold = AcquisitionStallPolicy.stallThresholdNanoseconds
        let maxExclusion = LiveTelemetryReceiveTracker.maxPerInterruptExclusionNanoseconds
        let startDate = Date(timeIntervalSince1970: 1_000)
        var tracker = LiveTelemetryReceiveTracker(startedNanoseconds: 100, startedAt: startDate)

        // 上限 10 秒でクランプされ、lastReceivedNanoseconds / lastReceivedAt は不変
        tracker.recordInterruptExclusion(durationNanoseconds: 25_000_000_000)
        XCTAssertEqual(maxExclusion, 10_000_000_000)
        XCTAssertEqual(tracker.excludedInterruptNanoseconds, maxExclusion)
        XCTAssertFalse(tracker.canExcludeNextInterrupt)
        XCTAssertEqual(tracker.lastReceivedNanoseconds, 100)
        XCTAssertEqual(tracker.lastReceivedAt, startDate)

        // 控除分 10 秒を差し引いて途絶閾値を判定
        XCTAssertNil(tracker.interruption(nowNanoseconds: 100 + threshold + maxExclusion - 1))
        XCTAssertEqual(tracker.interruption(nowNanoseconds: 100 + threshold + maxExclusion), .responseStall)

        // 正応答なしでの連続割り込み控除は加算されない（無限延長防止）
        var guardTracker = LiveTelemetryReceiveTracker(startedNanoseconds: 0, startedAt: startDate)
        guardTracker.recordInterruptExclusion(durationNanoseconds: 2_000_000_000)
        guardTracker.recordInterruptExclusion(durationNanoseconds: 4_000_000_000)
        XCTAssertEqual(guardTracker.excludedInterruptNanoseconds, 2_000_000_000)

        // 通常 PID の正応答で控除リセット・再加算許可が復帰
        guardTracker.observe(.responded([0x01]), atNanoseconds: 5_000_000_000, at: Date(timeIntervalSince1970: 1_005))
        XCTAssertEqual(guardTracker.excludedInterruptNanoseconds, 0)
        XCTAssertTrue(guardTracker.canExcludeNextInterrupt)
        guardTracker.recordInterruptExclusion(durationNanoseconds: 4_000_000_000)
        XCTAssertEqual(guardTracker.excludedInterruptNanoseconds, 4_000_000_000)

        // 通信喪失は控除にかかわらず即時 .linkLost、restart で控除状態も初期化
        guardTracker.observe(.transportFailure, atNanoseconds: 5_000_000_001, at: Date(timeIntervalSince1970: 1_005))
        XCTAssertEqual(guardTracker.interruption(nowNanoseconds: 5_000_000_001), .linkLost)

        guardTracker.restart(atNanoseconds: 9_000_000_000, at: Date(timeIntervalSince1970: 1_009))
        XCTAssertEqual(guardTracker.excludedInterruptNanoseconds, 0)
        XCTAssertTrue(guardTracker.canExcludeNextInterrupt)
        XCTAssertFalse(guardTracker.observedLinkLoss)
    }
}

/// 非同期到達フラグを保持するテスト補助アクターです。
private actor AsyncFlag {
    private(set) var isSet = false

    /// フラグを成立状態にします。
    ///
    /// 責務: 待機側に到達を通知します。
    func mark() {
        isSet = true
    }
}

/// 単一継続で開門を待機するテスト補助アクターです。
private actor AsyncGate {
    private var isOpen = false
    private var continuations: [CheckedContinuation<Void, Never>] = []

    /// 開門されるまで待機します。
    ///
    /// 責務: テストが開門するまで処理を一時停止します。
    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { continuations.append($0) }
    }

    /// 開門し、待機中の処理をすべて再開します。
    ///
    /// 責務: 保留していた継続を1回ずつ解放します。
    func open() {
        isOpen = true
        let pending = continuations
        continuations.removeAll()
        for continuation in pending {
            continuation.resume()
        }
    }
}
