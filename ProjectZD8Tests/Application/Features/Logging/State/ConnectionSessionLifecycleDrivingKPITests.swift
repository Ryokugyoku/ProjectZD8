import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ConnectionSessionLifecycleModel` における終了後KPIバックグラウンド算出・通知・キャンセル整合を検証します。
@MainActor
final class ConnectionSessionLifecycleDrivingKPITests: XCTestCase {
    private let vehicle = VehicleProfile(
        id: VehicleID(rawValue: UUID(uuidString: "11111111-2222-3333-4444-555555555555")!),
        vin: "VIN",
        name: "BRZ"
    )
    private let lastCommittedAt = Date(timeIntervalSince1970: 1_020)
    private var activeGate: LifecycleKPIGate?

    override func tearDown() async throws {
        activeGate?.releaseAll()
        activeGate = nil
        try await super.tearDown()
    }

    /// `finish`（`.endRequested`）後にバックグラウンドKPI算出が起動し、`drivingKPI != nil` 時のみ `drivingKPIComputed` が呼ばれることを検証します。
    ///
    /// 責務: 正常終了後の非同期集計、`drivingKPIComputed` 通知、および `nil` 結果・未指定時の既定 `historyDidChange` 動作を確認します。
    func testFinishTriggersBackgroundDrivingKPIComputationAndNotifiesWhenComputed() async throws {
        let storage = LifecycleKPIRepositoryFake()
        let kpi = ConnectionSessionDrivingKPI(maxRPM: 7_000, computedAt: Date(timeIntervalSince1970: 300))
        var computedTargets: [ConnectionSession] = []
        var notifiedSessions: [ConnectionSession] = []

        let model = ConnectionSessionLifecycleModel(
            repository: storage,
            now: { Date(timeIntervalSince1970: 200) },
            computeDrivingKPI: { ended in
                computedTargets.append(ended)
                var updated = ended
                updated.drivingKPI = computedTargets.count == 1 ? kpi : nil
                return computedTargets.count == 1 ? updated : nil
            },
            drivingKPIComputed: { notifiedSessions.append($0) }
        )

        model.send(.accountIdentifierChanged("account"))
        model.send(.startRequested)
        model.send(.endRequested(.userDisconnected))
        await model.waitUntilDrivingKPIComputationsIdle()

        XCTAssertEqual(computedTargets.count, 1)
        XCTAssertEqual(notifiedSessions.map(\.drivingKPI), [kpi])

        // 計算結果が nil なら通知しない
        model.send(.startRequested)
        model.send(.endRequested(.userDisconnected))
        await model.waitUntilDrivingKPIComputationsIdle()
        XCTAssertEqual(computedTargets.count, 2)
        XCTAssertEqual(notifiedSessions.count, 1)

        // drivingKPIComputed 未指定時は既定の historyDidChange() が呼ばれる
        var historyChangeCount = 0
        let defaultNotifyModel = ConnectionSessionLifecycleModel(
            repository: storage,
            now: { Date(timeIntervalSince1970: 250) },
            historyDidChange: { historyChangeCount += 1 },
            computeDrivingKPI: { ended in
                var updated = ended
                updated.drivingKPI = kpi
                return updated
            }
        )
        defaultNotifyModel.send(.accountIdentifierChanged("account"))
        defaultNotifyModel.send(.startRequested)
        let beforeEndCount = historyChangeCount
        defaultNotifyModel.send(.endRequested(.userDisconnected))
        await defaultNotifyModel.waitUntilDrivingKPIComputationsIdle()
        XCTAssertEqual(historyChangeCount, beforeEndCount + 2)
    }

    /// `cancelPendingDrivingKPIComputations` およびアカウント切替時に実行中KPI集計がキャンセルされ通知が抑止されることを検証します。
    ///
    /// 責務: サインアウト・アカウント切替・明示キャンセル時に古いタスクの完了結果が通知されないことを確認します。
    func testCancelPendingDrivingKPIComputationsAndAccountSwitchSuppressNotification() async throws {
        let storage = LifecycleKPIRepositoryFake()
        let gate = LifecycleKPIGate()
        activeGate = gate
        var cancelledFlags: [Bool] = []
        var notifiedCount = 0
        let kpi = ConnectionSessionDrivingKPI(maxRPM: 5_000, computedAt: Date(timeIntervalSince1970: 400))

        let model = ConnectionSessionLifecycleModel(
            repository: storage,
            now: { Date(timeIntervalSince1970: 200) },
            computeDrivingKPI: { ended in
                await gate.wait(for: ended.id)
                cancelledFlags.append(Task.isCancelled)
                var updated = ended
                updated.drivingKPI = kpi
                return updated
            },
            drivingKPIComputed: { _ in notifiedCount += 1 }
        )

        model.send(.accountIdentifierChanged("account"))
        model.send(.startRequested)
        let firstID = try XCTUnwrap(model.activeSession?.id)
        model.send(.endRequested(.userDisconnected))
        await gate.waitUntilParked(firstID)

        model.cancelPendingDrivingKPIComputations()
        gate.release(firstID)
        await LocationRecordingBoundedWaiter.waitUntil("1件目のキャンセル完了") { cancelledFlags.count == 1 }
        await model.waitUntilDrivingKPIComputationsIdle()
        XCTAssertEqual(cancelledFlags, [true])
        XCTAssertEqual(notifiedCount, 0)

        model.send(.startRequested)
        let secondID = try XCTUnwrap(model.activeSession?.id)
        model.send(.endRequested(.userDisconnected))
        await gate.waitUntilParked(secondID)

        model.send(.accountIdentifierChanged("other-account"))
        gate.release(secondID)
        await LocationRecordingBoundedWaiter.waitUntil("2件目のキャンセル完了") { cancelledFlags.count == 2 }
        await model.waitUntilDrivingKPIComputationsIdle()
        XCTAssertEqual(cancelledFlags, [true, true])
        XCTAssertEqual(notifiedCount, 0)
    }

    /// `activateAccount`（復帰猶予切れ）と `resolveResumption`（別車両接続での猶予切れ）の両経路でKPI集計が起動することを検証します。
    ///
    /// 責務: `finish` 以外の終了確定2経路でも終了後KPI集計・通知が漏れなく動くことを確認します。
    func testActivateAccountAndResolveResumptionTriggerDrivingKPIComputation() async throws {
        let kpi = ConnectionSessionDrivingKPI(maxRPM: 6_600, computedAt: Date(timeIntervalSince1970: 2_000))

        // 1. activateAccount（プロセス復帰時の猶予切れ終了）
        let expiredFixture = try await makeInterruptedFixture()
        var activatedComputedIDs: [ConnectionSessionID] = []
        var activatedNotifiedIDs: [ConnectionSessionID] = []
        let activatedModel = makeRelaunchModel(
            fixture: expiredFixture,
            now: lastCommittedAt.addingTimeInterval(500),
            computeDrivingKPI: { ended in
                activatedComputedIDs.append(ended.id)
                var updated = ended
                updated.drivingKPI = kpi
                return updated
            },
            drivingKPIComputed: { activatedNotifiedIDs.append($0.id) }
        )
        activatedModel.send(.accountIdentifierChanged("account"))
        await activatedModel.waitUntilDrivingKPIComputationsIdle()
        XCTAssertEqual(activatedComputedIDs, [expiredFixture.sessionID])
        XCTAssertEqual(activatedNotifiedIDs, [expiredFixture.sessionID])

        // 2. resolveResumption（猶予内でも別車両接続で旧セッションを終了）
        let resumeFixture = try await makeInterruptedFixture()
        var resumedComputedIDs: [ConnectionSessionID] = []
        var resumedNotifiedIDs: [ConnectionSessionID] = []
        let resumeModel = makeRelaunchModel(
            fixture: resumeFixture,
            now: lastCommittedAt.addingTimeInterval(30),
            computeDrivingKPI: { ended in
                resumedComputedIDs.append(ended.id)
                var updated = ended
                updated.drivingKPI = kpi
                return updated
            },
            drivingKPIComputed: { resumedNotifiedIDs.append($0.id) }
        )
        resumeModel.send(.accountIdentifierChanged("account"))
        resumeModel.send(.startRequested)
        resumeModel.send(.vehicleResolved(VehicleProfile(vin: "OTHER", name: "Other")))
        await resumeModel.waitUntilDrivingKPIComputationsIdle()
        XCTAssertEqual(resumedComputedIDs, [resumeFixture.sessionID])
        XCTAssertEqual(resumedNotifiedIDs, [resumeFixture.sessionID])
    }

    private func makeInterruptedFixture() async throws -> ConnectionSessionAcquisitionRecorderFixture {
        let fixture = try ConnectionSessionAcquisitionRecorderFixture(storage: .grdb)
        var session = try XCTUnwrap(fixture.sessions.sessions(for: "account").first { $0.id == fixture.sessionID })
        session.vehicle = ConnectionSessionVehicle(profile: vehicle)
        try fixture.sessions.save(session)
        try await fixture.start()
        fixture.dates.set(Date(timeIntervalSince1970: 1_010))
        try await fixture.respondedRound(0, payload: 10)
        fixture.dates.set(lastCommittedAt)
        try await fixture.respondedRound(1, payload: 20)
        try await fixture.recorder.flush(.backgroundTransition, generation: 1)
        return fixture
    }

    private func makeRelaunchModel(
        fixture: ConnectionSessionAcquisitionRecorderFixture,
        now: Date,
        computeDrivingKPI: @escaping @MainActor (ConnectionSession) async -> ConnectionSession?,
        drivingKPIComputed: @escaping @MainActor (ConnectionSession) -> Void
    ) -> ConnectionSessionLifecycleModel {
        ConnectionSessionLifecycleModel(
            repository: fixture.sessions,
            rawLogRepository: fixture.sessions,
            acquisitionTerminationRepository: fixture.acquisition,
            now: { now },
            recoverRelaunchedSession: RecoverRelaunchedConnectionSessionUseCase(
                rawLogRepository: fixture.sessions,
                segmentRepository: fixture.segments,
                gapRepository: fixture.gaps,
                terminationRepository: fixture.acquisition
            ),
            computeDrivingKPI: computeDrivingKPI,
            drivingKPIComputed: drivingKPIComputed
        )
    }
}

private final class LifecycleKPIRepositoryFake: ConnectionSessionRepository {
    var storage: [UUID: ConnectionSession] = [:]
    func save(_ session: ConnectionSession) throws { storage[session.id.rawValue] = session }
    func sessions(for accountIdentifier: String) throws -> [ConnectionSession] {
        storage.values.filter { $0.accountIdentifier == accountIdentifier }
    }
}

@MainActor
private final class LifecycleKPIGate {
    private var parked: [ConnectionSessionID: CheckedContinuation<Void, Never>] = [:]
    private var waiters: [ConnectionSessionID: CheckedContinuation<Void, Never>] = [:]
    private var released: Set<ConnectionSessionID> = []

    func wait(for id: ConnectionSessionID) async {
        if released.contains(id) { return }
        await withCheckedContinuation { continuation in
            parked[id] = continuation
            waiters.removeValue(forKey: id)?.resume()
        }
    }

    func waitUntilParked(_ id: ConnectionSessionID) async {
        if parked[id] != nil { return }
        await withCheckedContinuation { continuation in
            waiters[id] = continuation
        }
    }

    func release(_ id: ConnectionSessionID) {
        released.insert(id)
        parked.removeValue(forKey: id)?.resume()
    }

    func releaseAll() {
        for (_, continuation) in parked { continuation.resume() }
        parked.removeAll()
        for (_, continuation) in waiters { continuation.resume() }
        waiters.removeAll()
    }
}
