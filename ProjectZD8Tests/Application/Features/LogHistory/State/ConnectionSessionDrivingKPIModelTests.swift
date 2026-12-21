import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ConnectionSessionDrivingKPIModel` の遅延集計・世代管理・キャンセル・アカウント切替順序・失敗分離を検証します。
@MainActor
final class ConnectionSessionDrivingKPIModelTests: XCTestCase {
    private enum TestError: Error {
        case computeFailed
    }

    private var activeGate: KPIComputationGate?

    override func tearDown() async throws {
        activeGate?.releaseAll()
        activeGate = nil
        try await super.tearDown()
    }

    /// 既計算済みKPIを持つセッションは即座に `.loaded` になり、UseCase を呼ばないことを検証します。
    ///
    /// 責務: 初期 `.idle`、アカウント未確定時 `.waitingForAccount`、既計算時 `.loaded`（未計算実行）を確認します。
    func testPrecomputedSessionLoadsImmediatelyWithoutInvokingCompute() async {
        var computeCount = 0
        var notifiedCount = 0
        let model = ConnectionSessionDrivingKPIModel(
            computeKPI: { session in
                computeCount += 1
                return session
            },
            onKPIComputed: { _ in notifiedCount += 1 }
        )
        XCTAssertEqual(model.state, ConnectionSessionDrivingKPIState(sessionID: nil, phase: .idle))

        let kpi = ConnectionSessionDrivingKPI(maxRPM: 7_000, computedAt: Date(timeIntervalSince1970: 500))
        let session = makeSession(localState: .available, recordCount: 3, drivingKPI: kpi)

        model.send(.sessionShown(session))
        XCTAssertEqual(model.state, ConnectionSessionDrivingKPIState(sessionID: session.id, phase: .waitingForAccount))

        model.send(.accountIdentifierChanged("account"))
        model.send(.sessionShown(session))
        await model.waitUntilIdle()

        XCTAssertEqual(model.state, ConnectionSessionDrivingKPIState(sessionID: session.id, phase: .loaded(kpi)))
        XCTAssertEqual(computeCount, 0)
        XCTAssertEqual(notifiedCount, 0)
    }

    /// `.available` セッションの遅延算出・`onKPIComputed` 通知・同一セッション重複表示抑止を検証します。
    ///
    /// 責務: 計算中は `.loading`、完了後は `.loaded` へ遷移し通知が1回だけ飛び、完了時 `nil` KPI なら `.idle` へ戻すことを確認します。
    func testAvailableSessionComputesAsynchronouslyAndDeduplicatesRepeatedShow() async throws {
        let gate = KPIComputationGate()
        activeGate = gate
        var computedIDs: [ConnectionSessionID] = []
        var notified: [ConnectionSession] = []
        let expectedKPI = ConnectionSessionDrivingKPI(maxRPM: 6_200, computedAt: Date(timeIntervalSince1970: 600))
        let secondSession = makeSession(localState: .available, recordCount: 2)

        let model = ConnectionSessionDrivingKPIModel(
            computeKPI: { session in
                computedIDs.append(session.id)
                await gate.wait(for: session.id)
                try Task.checkCancellation()
                var updated = session
                updated.drivingKPI = session.id == secondSession.id ? nil : expectedKPI
                return updated
            },
            onKPIComputed: { notified.append($0) }
        )
        model.send(.accountIdentifierChanged("account"))

        let session = makeSession(localState: .available, recordCount: 5)
        model.send(.sessionShown(session))
        await gate.waitUntilParked(session.id)
        XCTAssertEqual(model.state, ConnectionSessionDrivingKPIState(sessionID: session.id, phase: .loading))

        // 同じセッションが loading 中に再送されても重複起動しない
        model.send(.sessionShown(session))
        XCTAssertEqual(computedIDs, [session.id])

        gate.release(session.id)
        await model.waitUntilIdle()
        XCTAssertEqual(model.state, ConnectionSessionDrivingKPIState(sessionID: session.id, phase: .loaded(expectedKPI)))
        XCTAssertEqual(notified.map(\.id), [session.id])

        // 計算結果が drivingKPI == nil のままなら .idle に留め通知しない
        model.send(.sessionShown(secondSession))
        await gate.waitUntilParked(secondSession.id)
        gate.release(secondSession.id)
        await model.waitUntilIdle()
        XCTAssertEqual(model.state, ConnectionSessionDrivingKPIState(sessionID: secondSession.id, phase: .idle))
        XCTAssertEqual(notified.count, 1)
    }

    /// `.removed`・未終了・空Rawセッションでは UseCase を呼ばず、`.removed` から `.available` 復元再表示（M-8）で遅延算出が発火することを検証します。
    ///
    /// 責務: `.removed` で無断DLせず `.unavailableLocalRaw` になり、同一IDでも `.available` 復元再表示で `.loaded` へ遷移することを確認します。
    func testRemovedUnendedEmptyAndRestoredAvailableTransitions() async {
        let computedKPI = ConnectionSessionDrivingKPI(maxRPM: 6_100, computedAt: Date(timeIntervalSince1970: 700))
        var computeCount = 0
        let model = ConnectionSessionDrivingKPIModel(computeKPI: { session in
            computeCount += 1
            var updated = session
            updated.drivingKPI = computedKPI
            return updated
        })
        model.send(.accountIdentifierChanged("account"))

        let removed = makeSession(localState: .removed, recordCount: 10)
        model.send(.sessionShown(removed))
        XCTAssertEqual(model.state, ConnectionSessionDrivingKPIState(sessionID: removed.id, phase: .unavailableLocalRaw))
        XCTAssertEqual(computeCount, 0)

        // M-8: 同一 session.id のまま .available へ復元されて再表示されたら遅延集計が発火する
        var restored = removed
        restored.rawLogSummary.localState = .available
        model.send(.sessionShown(restored))
        await model.waitUntilIdle()
        XCTAssertEqual(computeCount, 1)
        XCTAssertEqual(model.state, ConnectionSessionDrivingKPIState(sessionID: removed.id, phase: .loaded(computedKPI)))

        let unended = makeSession(endedAt: nil, localState: .available, recordCount: 10)
        model.send(.sessionShown(unended))
        XCTAssertEqual(model.state, ConnectionSessionDrivingKPIState(sessionID: unended.id, phase: .idle))

        let empty = makeSession(localState: .empty, recordCount: 0)
        model.send(.sessionShown(empty))
        XCTAssertEqual(model.state, ConnectionSessionDrivingKPIState(sessionID: empty.id, phase: .idle))

        XCTAssertEqual(computeCount, 1)
    }

    /// セッション切替時に前のタスクをキャンセルし、後から到着した古い世代の結果を破棄することを検証します。
    ///
    /// 責務: A を保留中に B へ切り替えたとき A が取り消され、A が後から戻っても B の状態が上書きされないことを確認します。
    func testSessionSwitchCancelsPreviousTaskAndDiscardsStaleResult() async {
        let gate = KPIComputationGate()
        activeGate = gate
        let sessionA = makeSession(localState: .available, recordCount: 4)
        let sessionB = makeSession(localState: .available, recordCount: 4)
        let kpiA = ConnectionSessionDrivingKPI(maxRPM: 4_000, computedAt: Date(timeIntervalSince1970: 1))
        let kpiB = ConnectionSessionDrivingKPI(maxRPM: 7_500, computedAt: Date(timeIntervalSince1970: 2))
        var cancelledIDs: [ConnectionSessionID] = []
        var notifiedIDs: [ConnectionSessionID] = []
        var completedIDs: Set<ConnectionSessionID> = []

        let model = ConnectionSessionDrivingKPIModel(
            computeKPI: { session in
                await gate.wait(for: session.id)
                if Task.isCancelled { cancelledIDs.append(session.id) }
                var updated = session
                updated.drivingKPI = session.id == sessionA.id ? kpiA : kpiB
                completedIDs.insert(session.id)
                return updated
            },
            onKPIComputed: { notifiedIDs.append($0.id) }
        )
        model.send(.accountIdentifierChanged("account"))
        model.send(.sessionShown(sessionA))
        await gate.waitUntilParked(sessionA.id)

        model.send(.sessionShown(sessionB))
        await gate.waitUntilParked(sessionB.id)
        gate.release(sessionB.id)
        await model.waitUntilIdle()

        // 意図的にCancellationErrorを投げず値を返しても世代番号で破棄される
        gate.release(sessionA.id)
        await LocationRecordingBoundedWaiter.waitUntil("sessionA 計算終了") {
            completedIDs.contains(sessionA.id)
        }

        XCTAssertEqual(cancelledIDs, [sessionA.id])
        XCTAssertEqual(model.state, ConnectionSessionDrivingKPIState(sessionID: sessionB.id, phase: .loaded(kpiB)))
        XCTAssertEqual(notifiedIDs, [sessionB.id])
    }

    /// `.sessionHidden` が一致セッションのみキャンセル・`.idle` リセットし、他IDでは無変更であることを検証します。
    ///
    /// 責務: 画面離脱時のキャンセルと、別セッションの遅れた `onDisappear` による誤リセット防止を確認します。
    func testSessionHiddenCancelsMatchingSessionAndIgnoresOtherSessionID() async {
        let gate = KPIComputationGate()
        activeGate = gate
        let session = makeSession(localState: .available, recordCount: 3)
        var wasCancelled = false
        var taskFinished = false
        let model = ConnectionSessionDrivingKPIModel(computeKPI: { target in
            await gate.wait(for: target.id)
            wasCancelled = Task.isCancelled
            taskFinished = true
            throw CancellationError()
        })
        model.send(.accountIdentifierChanged("account"))
        model.send(.sessionShown(session))
        await gate.waitUntilParked(session.id)

        model.send(.sessionHidden(ConnectionSessionID()))
        XCTAssertEqual(model.state, ConnectionSessionDrivingKPIState(sessionID: session.id, phase: .loading))

        model.send(.sessionHidden(session.id))
        XCTAssertEqual(model.state, ConnectionSessionDrivingKPIState(sessionID: nil, phase: .idle))
        gate.release(session.id)
        await LocationRecordingBoundedWaiter.waitUntil("sessionHidden キャンセル完了") { taskFinished }
        XCTAssertTrue(wasCancelled)
    }

    /// `.accountIdentifierChanged` の停止→消去順序と、別アカウントセッション拒否を検証します。
    ///
    /// 責務: アカウント切替・サインアウト時に進行中計算がキャンセルされ旧KPIが残留せず、別アカウントセッションを拒否することを確認します。
    func testAccountChangeStopsThenClearsAndRejectsForeignAccountSession() async {
        let gate = KPIComputationGate()
        activeGate = gate
        let sessionA = makeSession(accountIdentifier: "account-a", localState: .available, recordCount: 3)
        let foreignSession = makeSession(accountIdentifier: "account-b", localState: .available, recordCount: 3)
        var notified: [ConnectionSession] = []
        var completedA = false

        let model = ConnectionSessionDrivingKPIModel(
            computeKPI: { target in
                await gate.wait(for: target.id)
                var updated = target
                updated.drivingKPI = ConnectionSessionDrivingKPI(maxRPM: 5_000, computedAt: Date(timeIntervalSince1970: 10))
                completedA = true
                return updated
            },
            onKPIComputed: { notified.append($0) }
        )

        model.send(.accountIdentifierChanged("account-a"))
        model.send(.accountIdentifierChanged("account-a")) // 同一アカウント再通知は維持
        model.send(.sessionShown(sessionA))
        await gate.waitUntilParked(sessionA.id)

        model.send(.accountIdentifierChanged("account-b"))
        XCTAssertEqual(model.state, ConnectionSessionDrivingKPIState(sessionID: nil, phase: .idle))
        gate.release(sessionA.id)
        await LocationRecordingBoundedWaiter.waitUntil("旧アカウント計算終了") { completedA }
        XCTAssertTrue(notified.isEmpty)

        // 別アカウントのセッションを表示しても拒否して計算しない
        model.send(.accountIdentifierChanged("account-a"))
        model.send(.sessionShown(foreignSession))
        XCTAssertEqual(model.state, ConnectionSessionDrivingKPIState(sessionID: nil, phase: .idle))

        // サインアウト（nil / ""）でも状態消去
        let precomputedKPI = ConnectionSessionDrivingKPI(maxRPM: 3_000, computedAt: Date(timeIntervalSince1970: 1))
        let kpiSession = makeSession(
            accountIdentifier: "account-a",
            localState: .available,
            recordCount: 1,
            drivingKPI: precomputedKPI
        )
        model.send(.sessionShown(kpiSession))
        XCTAssertEqual(model.state.phase, .loaded(precomputedKPI))
        model.send(.accountIdentifierChanged(""))
        XCTAssertEqual(model.state, ConnectionSessionDrivingKPIState(sessionID: nil, phase: .idle))
    }

    /// UseCase 失敗時に `.failed` へ遷移し、古い世代の失敗では現在状態を上書きしないことを検証します。
    ///
    /// 責務: エラーがKPI領域のみに隔離され、世代一致時だけ `.failed` になることを確認します。
    func testComputeFailureTransitionsToFailedOnlyForCurrentGeneration() async {
        let gate = KPIComputationGate()
        activeGate = gate
        let session = makeSession(localState: .available, recordCount: 2)
        var failedIDs: Set<ConnectionSessionID> = []
        let model = ConnectionSessionDrivingKPIModel(computeKPI: { target in
            await gate.wait(for: target.id)
            failedIDs.insert(target.id)
            throw TestError.computeFailed
        })

        model.send(.accountIdentifierChanged("account"))
        model.send(.sessionShown(session))
        await gate.waitUntilParked(session.id)
        gate.release(session.id)
        await model.waitUntilIdle()

        XCTAssertEqual(model.state, ConnectionSessionDrivingKPIState(sessionID: session.id, phase: .failed))

        // 古い世代の失敗は破棄
        let session2 = makeSession(localState: .available, recordCount: 2)
        model.send(.sessionShown(session2))
        await gate.waitUntilParked(session2.id)
        model.send(.sessionHidden(session2.id))
        gate.release(session2.id)
        await LocationRecordingBoundedWaiter.waitUntil("旧世代失敗タスク終了") {
            failedIDs.contains(session2.id)
        }
        XCTAssertEqual(model.state, ConnectionSessionDrivingKPIState(sessionID: nil, phase: .idle))
    }

    private func makeSession(
        accountIdentifier: String = "account",
        endedAt: Date? = Date(timeIntervalSince1970: 200),
        localState: ConnectionSessionLocalRawState,
        recordCount: Int64,
        drivingKPI: ConnectionSessionDrivingKPI? = nil
    ) -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: accountIdentifier,
            startedAt: Date(timeIntervalSince1970: 100),
            drivingKPI: drivingKPI
        )
        session.endedAt = endedAt
        session.endReason = endedAt == nil ? nil : .userDisconnected
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: recordCount,
            byteCount: recordCount * 2,
            localState: localState,
            cloudState: .notUploaded,
            manifestDigest: nil,
            macImportReceipt: nil,
            lastAccessedAt: nil
        )
        return session
    }
}

@MainActor
private final class KPIComputationGate {
    private var parkedContinuations: [ConnectionSessionID: CheckedContinuation<Void, Never>] = [:]
    private var waiters: [ConnectionSessionID: CheckedContinuation<Void, Never>] = [:]
    private var releasedIDs: Set<ConnectionSessionID> = []

    func wait(for id: ConnectionSessionID) async {
        if releasedIDs.contains(id) { return }
        await withCheckedContinuation { continuation in
            parkedContinuations[id] = continuation
            waiters.removeValue(forKey: id)?.resume()
        }
    }

    func waitUntilParked(_ id: ConnectionSessionID) async {
        if parkedContinuations[id] != nil { return }
        await withCheckedContinuation { continuation in
            waiters[id] = continuation
        }
    }

    func release(_ id: ConnectionSessionID) {
        releasedIDs.insert(id)
        parkedContinuations.removeValue(forKey: id)?.resume()
    }

    func releaseAll() {
        for (_, continuation) in parkedContinuations { continuation.resume() }
        parkedContinuations.removeAll()
        for (_, continuation) in waiters { continuation.resume() }
        waiters.removeAll()
    }
}
