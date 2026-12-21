import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ConnectionHistoryAction.sessionDrivingKPIUpdated` による非破壊部分更新を検証します。
@MainActor
final class ConnectionHistoryDrivingKPIUpdateTests: XCTestCase {
    /// `.sessionDrivingKPIUpdated` が `phase` を `.loading` に戻さず対象セッションのみ部分更新・非破壊マージすることを検証します。
    ///
    /// 責務: 画面状態（`phase`, フィルタ, 他セッション）と一覧再読込回数を維持したまま `drivingKPI` を更新・補完できることを確認します。
    func testSessionDrivingKPIUpdatedUpdatesMatchingSessionWithoutChangingPhaseOrReloading() {
        let first = makeEndedSession(startedAt: Date(timeIntervalSince1970: 100))
        let secondPartialKPI = ConnectionSessionDrivingKPI(
            maxRPM: 6_100,
            computedAt: Date(timeIntervalSince1970: 300)
        )
        let second = makeEndedSession(startedAt: Date(timeIntervalSince1970: 200), drivingKPI: secondPartialKPI)
        let storage = ConnectionHistoryModelPhase6StorageFake(sessions: [first, second])
        let model = ConnectionHistoryModel(repository: storage)

        model.send(.accountIdentifierChanged("account"))
        model.send(.sortOrderChanged(.oldest))
        let loadsBeforeUpdate = storage.loadCallCount
        XCTAssertEqual(model.state.phase, .loaded)

        // 1件目: nil -> KPI設定
        let firstKPI = ConnectionSessionDrivingKPI(
            maxRPM: 7_200,
            maxSpeedKilometersPerHour: 118,
            computedAt: Date(timeIntervalSince1970: 400)
        )
        var updatedFirst = first
        updatedFirst.drivingKPI = firstKPI
        model.send(.sessionDrivingKPIUpdated(updatedFirst))

        XCTAssertEqual(model.state.phase, .loaded)
        XCTAssertEqual(model.state.sortOrder, .oldest)
        XCTAssertEqual(storage.loadCallCount, loadsBeforeUpdate)
        XCTAssertEqual(model.state.sessions.first { $0.id == first.id }?.drivingKPI, firstKPI)
        XCTAssertEqual(model.state.sessions.first { $0.id == second.id }?.drivingKPI, secondPartialKPI)

        // 2件目: 部分保持 -> 既存maxRPMを維持しつつ欠落指標を補完・computedAtはmax
        var updatedSecond = second
        updatedSecond.drivingKPI = ConnectionSessionDrivingKPI(
            maxRPM: 4_000,
            maxOilTemperatureCelsius: 114,
            computedAt: Date(timeIntervalSince1970: 500)
        )
        model.send(.sessionDrivingKPIUpdated(updatedSecond))

        XCTAssertEqual(
            model.state.sessions.first { $0.id == second.id }?.drivingKPI,
            ConnectionSessionDrivingKPI(
                maxRPM: 6_100,
                maxOilTemperatureCelsius: 114,
                computedAt: Date(timeIntervalSince1970: 500)
            )
        )
    }

    /// アカウント不一致・未存在セッション・`drivingKPI == nil`・サインアウト時は一覧を変更しないことを検証します。
    ///
    /// 責務: 無関係なアカウントや不完全な通知で一覧状態が汚染されないことを確認します。
    func testSessionDrivingKPIUpdatedIgnoresForeignMissingNilKPIAndSignedOutStates() {
        let kpi = ConnectionSessionDrivingKPI(maxRPM: 5_000, computedAt: Date(timeIntervalSince1970: 100))
        let owned = makeEndedSession(account: "account-a", startedAt: Date(timeIntervalSince1970: 100), drivingKPI: kpi)
        let storage = ConnectionHistoryModelPhase6StorageFake(sessions: [owned])
        let model = ConnectionHistoryModel(repository: storage)
        model.send(.accountIdentifierChanged("account-a"))
        let snapshot = model.state.sessions

        var foreign = makeEndedSession(account: "account-b", startedAt: Date(timeIntervalSince1970: 100))
        foreign.drivingKPI = ConnectionSessionDrivingKPI(maxRPM: 9_000, computedAt: Date(timeIntervalSince1970: 200))
        model.send(.sessionDrivingKPIUpdated(foreign))
        XCTAssertEqual(model.state.sessions, snapshot)

        var missing = makeEndedSession(account: "account-a", startedAt: Date(timeIntervalSince1970: 150))
        missing.drivingKPI = ConnectionSessionDrivingKPI(maxRPM: 8_000, computedAt: Date(timeIntervalSince1970: 200))
        model.send(.sessionDrivingKPIUpdated(missing))
        XCTAssertEqual(model.state.sessions, snapshot)

        var withoutKPI = owned
        withoutKPI.drivingKPI = nil
        model.send(.sessionDrivingKPIUpdated(withoutKPI))
        XCTAssertEqual(model.state.sessions, snapshot)

        // 同一KPIの再送も状態を変えない
        model.send(.sessionDrivingKPIUpdated(owned))
        XCTAssertEqual(model.state.sessions, snapshot)

        // サインアウト後の通知も無視
        model.send(.accountIdentifierChanged(nil))
        var updatedAfterSignOut = owned
        updatedAfterSignOut.drivingKPI = ConnectionSessionDrivingKPI(maxRPM: 8_500, computedAt: Date(timeIntervalSince1970: 300))
        model.send(.sessionDrivingKPIUpdated(updatedAfterSignOut))
        XCTAssertTrue(model.state.sessions.isEmpty)
    }

    private func makeEndedSession(
        account: String = "account",
        startedAt: Date,
        drivingKPI: ConnectionSessionDrivingKPI? = nil
    ) -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: account,
            startedAt: startedAt,
            drivingKPI: drivingKPI
        )
        session.endedAt = startedAt.addingTimeInterval(60)
        session.endReason = .userDisconnected
        return session
    }
}
