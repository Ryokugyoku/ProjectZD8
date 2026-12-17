import Foundation
import XCTest
@testable import ProjectZD8

/// `LogHistoryCloudSynchronizationCoordinator` の排他直列化、FIFO 順序、キャンセル伝播、ドレイン、破棄保護を検証します。
@MainActor
final class LogHistoryCloudSynchronizationCoordinatorTests: XCTestCase {
    /// 同時実行を 1 件に制限し、待機中の要求を FIFO 順で直列実行することを検証します。
    ///
    /// 責務: 同時実行数の上限が 1 であること、待機カウント、FIFO 完了順序、終了後の状態復帰を確認します。
    func testPerformSerializesConcurrentOperationsInFIFOOrder() async throws {
        let coordinator = LogHistoryCloudSynchronizationCoordinator()
        let firstGate = CoordinatorGate()
        var activeCount = 0
        var maxActiveCount = 0
        var events: [String] = []

        let firstTask = Task { @MainActor in
            try await coordinator.perform {
                activeCount += 1
                maxActiveCount = max(maxActiveCount, activeCount)
                events.append("start-1")
                try await firstGate.wait()
                events.append("end-1")
                activeCount -= 1
                return 1
            }
        }
        await LocationRecordingBoundedWaiter.waitUntil("1件目が実行中になる") { firstGate.isWaiting }
        XCTAssertTrue(coordinator.isActive)

        let secondTask = Task { @MainActor in
            try await coordinator.perform {
                activeCount += 1
                maxActiveCount = max(maxActiveCount, activeCount)
                events.append("start-2")
                events.append("end-2")
                activeCount -= 1
                return 2
            }
        }
        let thirdTask = Task { @MainActor in
            try await coordinator.perform {
                activeCount += 1
                maxActiveCount = max(maxActiveCount, activeCount)
                events.append("start-3")
                events.append("end-3")
                activeCount -= 1
                return 3
            }
        }

        await LocationRecordingBoundedWaiter.waitUntil("2件が待機列に入る") { coordinator.pendingWaiterCount == 2 }
        XCTAssertEqual(events, ["start-1"])

        firstGate.release()
        let results = try await [firstTask.value, secondTask.value, thirdTask.value]

        XCTAssertEqual(results, [1, 2, 3])
        XCTAssertEqual(maxActiveCount, 1)
        XCTAssertEqual(events, ["start-1", "end-1", "start-2", "end-2", "start-3", "end-3"])
        XCTAssertFalse(coordinator.isActive)
        XCTAssertEqual(coordinator.pendingWaiterCount, 0)
    }

    /// 待機中タスクをキャンセルすると即時離脱し、後続の待機者の実行を妨げないことを検証します。
    ///
    /// 責務: `waitForTurn()` のキャンセル離脱と後続 FIFO 継続を確認します。
    func testCancelledWaiterExitsImmediatelyWithoutBlockingNextWaiter() async throws {
        let coordinator = LogHistoryCloudSynchronizationCoordinator()
        let firstGate = CoordinatorGate()
        var thirdDidRun = false

        let firstTask = Task { @MainActor in
            try await coordinator.perform { try await firstGate.wait() }
        }
        await LocationRecordingBoundedWaiter.waitUntil("1件目が実行中になる") { firstGate.isWaiting }

        let cancelledWaiter = Task { @MainActor in
            try await coordinator.perform {
                XCTFail("キャンセルされた待機処理は実行されてはいけません")
            }
        }
        let thirdWaiter = Task { @MainActor in
            try await coordinator.perform {
                thirdDidRun = true
            }
        }
        await LocationRecordingBoundedWaiter.waitUntil("2件が待機列に入る") { coordinator.pendingWaiterCount == 2 }

        cancelledWaiter.cancel()
        do {
            try await cancelledWaiter.value
            XCTFail("待機中キャンセルが CancellationError になりませんでした")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertEqual(coordinator.pendingWaiterCount, 1)

        firstGate.release()
        try await firstTask.value
        try await thirdWaiter.value

        XCTAssertTrue(thirdDidRun)
        XCTAssertFalse(coordinator.isActive)
    }

    /// 実行中タスクを親側からキャンセルすると内側へ伝播し、所有権が解放されて待機者が進むことを検証します。
    ///
    /// 責務: `executeOperation` のキャンセル伝播と `defer { releaseExecution() }` による次待機者引き継ぎを確認します。
    func testCancellingRunningTaskPropagatesCancellationAndReleasesLock() async throws {
        let coordinator = LogHistoryCloudSynchronizationCoordinator()
        let gate = CoordinatorGate()
        var secondDidRun = false

        let runningTask = Task { @MainActor in
            try await coordinator.perform {
                try await gate.wait()
            }
        }
        await LocationRecordingBoundedWaiter.waitUntil("実行中ゲートへ到達する") { gate.isWaiting }

        let waitingTask = Task { @MainActor in
            try await coordinator.perform {
                secondDidRun = true
            }
        }
        await LocationRecordingBoundedWaiter.waitUntil("後続が待機する") { coordinator.pendingWaiterCount == 1 }

        runningTask.cancel()
        do {
            try await runningTask.value
            XCTFail("キャンセルされた実行が成功しました")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        try await waitingTask.value

        XCTAssertTrue(secondDidRun)
        XCTAssertFalse(coordinator.isActive)
    }

    /// エラー送出時もロックが解放され、後続の待機者が正常実行できることを検証します。
    ///
    /// 責務: 非キャンセルエラー送出時の所有権引き継ぎと状態整合を確認します。
    func testOperationThrowingErrorReleasesOwnershipForSubsequentWaiters() async throws {
        let coordinator = LogHistoryCloudSynchronizationCoordinator()
        let expectedError = NSError(domain: "CoordinatorTest", code: 99)

        do {
            try await coordinator.perform {
                throw expectedError
            }
            XCTFail("エラーが伝播しませんでした")
        } catch {
            XCTAssertEqual((error as NSError).domain, "CoordinatorTest")
            XCTAssertEqual((error as NSError).code, 99)
        }

        let nextValue = try await coordinator.perform { 42 }
        XCTAssertEqual(nextValue, 42)
        XCTAssertFalse(coordinator.isActive)
    }

    /// `beginSuspension` と `suspendAndDrain` が待機中・実行中・新規要求を停止させ、`resume` で復帰することを検証します。
    ///
    /// 責務: ドレインの待機完了保証、停止中の即時拒否、`resume` 後の再開を確認します。
    func testSuspensionDrainsActiveAndRejectsNewRequestsUntilResumed() async throws {
        let coordinator = LogHistoryCloudSynchronizationCoordinator()
        let activeGate = CoordinatorGate()
        var drainCompleted = false

        let activeTask = Task { @MainActor in
            try await coordinator.perform {
                try await activeGate.wait()
            }
        }
        await LocationRecordingBoundedWaiter.waitUntil("実行中ゲートへ到達する") { activeGate.isWaiting }

        let waitingTask = Task { @MainActor in
            try await coordinator.perform {
                XCTFail("停止された待機処理は実行されてはいけません")
            }
        }
        await LocationRecordingBoundedWaiter.waitUntil("待機列に入る") { coordinator.pendingWaiterCount == 1 }

        let drainTask = Task { @MainActor in
            await coordinator.suspendAndDrain()
            drainCompleted = true
        }
        await LocationRecordingBoundedWaiter.waitUntil("実行中処理がキャンセルされる") { activeGate.didObserveCancel }

        // 実行中タスクが CancellationError を受け取って抜けるまでドレインは完了しない
        do {
            try await waitingTask.value
            XCTFail("停止中の待機者が CancellationError になりませんでした")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }

        do {
            _ = try await coordinator.perform { 1 }
            XCTFail("停止中の新規 perform が拒否されませんでした")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }

        _ = try? await activeTask.value
        await drainTask.value
        XCTAssertTrue(drainCompleted)
        XCTAssertFalse(coordinator.isActive)

        coordinator.resume()
        let resumedValue = try await coordinator.perform { "resumed" }
        XCTAssertEqual(resumedValue, "resumed")
    }

    /// 先行タスク完了まで `suspendAndDrain` が待機し、原子的引き継ぎ後も待機者をキャンセルして完了することを検証します。
    ///
    /// 責務: `suspendAndDrain` が実行中タスク完了まで早期復帰せず、待機者も実行させずに完了することを確認します。
    func testSuspendAndDrainWaitsForAtomicHandoffToFinish() async throws {
        let coordinator = LogHistoryCloudSynchronizationCoordinator()
        let firstGate = CoordinatorGate(cancelsImmediately: false)
        var drainFinished = false

        let firstTask = Task { @MainActor in
            try await coordinator.perform {
                try await firstGate.wait()
            }
        }
        await LocationRecordingBoundedWaiter.waitUntil("1件目が実行中になる") { firstGate.isWaiting }

        let waitingTask = Task { @MainActor in
            try await coordinator.perform {
                XCTFail("停止後の引き継ぎ待機者は実行前にキャンセルされる必要があります")
            }
        }
        await LocationRecordingBoundedWaiter.waitUntil("待機者が登録される") { coordinator.pendingWaiterCount == 1 }

        let drainTask = Task { @MainActor in
            await coordinator.suspendAndDrain()
            drainFinished = true
        }
        await LocationRecordingBoundedWaiter.settle()
        XCTAssertFalse(drainFinished)

        firstGate.release()
        _ = try? await firstTask.value
        _ = try? await waitingTask.value
        await drainTask.value
        XCTAssertTrue(drainFinished)
        XCTAssertFalse(coordinator.isActive)
    }

    /// 操作・ドレイン完了後にコーディネータの参照を手放すと、循環参照なく確実に破棄されることを検証します。
    ///
    /// 責務: `isolated deinit` 対象インスタンスが実行・待機完了後にリークせず解放されることを確認します。
    func testCoordinatorDeallocatesCleanlyAfterOperationsAndDrain() async {
        let gate = CoordinatorGate()
        var coordinator: LogHistoryCloudSynchronizationCoordinator? = LogHistoryCloudSynchronizationCoordinator()
        weak var weakCoordinator = coordinator

        let activeTask = startPerform(on: coordinator!, gate: gate)
        await LocationRecordingBoundedWaiter.waitUntil("実行中ゲートへ到達する") { gate.isWaiting }
        let waiterTask = startImmediatePerform(on: coordinator!)
        await LocationRecordingBoundedWaiter.waitUntil("待機列に入る") { coordinator?.pendingWaiterCount == 1 }

        await coordinator?.suspendAndDrain()
        _ = try? await activeTask.value
        _ = try? await waiterTask.value

        coordinator = nil
        XCTAssertNil(weakCoordinator)
        XCTAssertTrue(gate.didObserveCancel)
    }

    /// アイドル状態で `suspendAndDrain()` を呼ぶと待機せず即座に戻り、後続の `perform` を拒否することを検証します。
    ///
    /// 責務: `isExecuting == false` 時の `suspendAndDrain()` 単独境界と停止状態の有効化を確認します。
    func testSuspendAndDrainWhenIdleReturnsImmediatelyAndRejectsPerform() async throws {
        let coordinator = LogHistoryCloudSynchronizationCoordinator()

        await coordinator.suspendAndDrain()
        XCTAssertFalse(coordinator.isActive)

        do {
            _ = try await coordinator.perform { 1 }
            XCTFail("アイドル時停止後の perform が拒否されませんでした")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }

        coordinator.resume()
        let value = try await coordinator.perform { 7 }
        XCTAssertEqual(value, 7)
    }

    /// 指定コーディネータ上でゲート待機を行うタスクを起動します。
    ///
    /// 責務: 呼び出し側の参照解放テストでタスク自身がコーディネータを強参照し続けないように分離します。
    private func startPerform(
        on coordinator: LogHistoryCloudSynchronizationCoordinator,
        gate: CoordinatorGate
    ) -> Task<Void, any Error> {
        Task { @MainActor in
            try await coordinator.perform {
                try await gate.wait()
            }
        }
    }

    /// 指定コーディネータ上で即時完了処理を行うタスクを起動します。
    ///
    /// 責務: 待機列に残る継続の破棄テスト用にコーディネータ強参照を持たないタスクを起動します。
    private func startImmediatePerform(
        on coordinator: LogHistoryCloudSynchronizationCoordinator
    ) -> Task<Void, any Error> {
        Task { @MainActor in
            try await coordinator.perform {}
        }
    }
}

/// キャンセル通知を観測でき、非同期停止を制御するテスト用ゲートです。
@MainActor
private final class CoordinatorGate {
    /// キャンセル通知を即時に継続へ反映するかどうかです。
    private let cancelsImmediately: Bool
    /// 待機中の継続です。
    private var continuation: CheckedContinuation<Void, any Error>?
    /// キャンセルが観測されたかどうかです。
    private(set) var didObserveCancel = false

    /// キャンセル反映方針を指定して生成します。
    ///
    /// 責務: 即時キャンセル応答と明示解放待機の両モードを構成します。
    init(cancelsImmediately: Bool = true) {
        self.cancelsImmediately = cancelsImmediately
    }

    /// ゲートで待機しているかどうかです。
    var isWaiting: Bool { continuation != nil }

    /// 解放またはキャンセルされるまで待機します。
    ///
    /// 責務: 実行中タスクをテスト制御可能な状態で停止させ、方針に応じてキャンセル時に `CancellationError` を返します。
    func wait() async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                enqueue(continuation)
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.handleCancel()
            }
        }
    }

    /// 待機継続を登録します。即時キャンセル有効かつ既にキャンセル済みなら即時終了します。
    ///
    /// 責務: 登録とキャンセル検査を同期的に実行します。
    private func enqueue(_ continuation: CheckedContinuation<Void, any Error>) {
        if cancelsImmediately, Task.isCancelled {
            didObserveCancel = true
            continuation.resume(throwing: CancellationError())
            return
        }
        self.continuation = continuation
    }

    /// キャンセル通知を処理します。
    ///
    /// 責務: 即時キャンセル有効時は `@MainActor` 上で安全に 1 回だけ継続を再開します。
    private func handleCancel() {
        didObserveCancel = true
        guard cancelsImmediately else { return }
        continuation?.resume(throwing: CancellationError())
        continuation = nil
    }

    /// 待機中の継続を正常終了させます。
    ///
    /// 責務: 停止していたタスクをエラーなしで再開させます。
    func release() {
        continuation?.resume(returning: ())
        continuation = nil
    }
}
