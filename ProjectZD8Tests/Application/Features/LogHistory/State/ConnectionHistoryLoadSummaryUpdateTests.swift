import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ConnectionHistoryAction.sessionAcquisitionLoadSummaryUpdated` による非破壊部分更新を検証します。
@MainActor
final class ConnectionHistoryLoadSummaryUpdateTests: XCTestCase {
    /// `.sessionAcquisitionLoadSummaryUpdated` が `phase` を壊さず対象セッションの `acquisitionLoadSummary` だけを更新することを検証します。
    ///
    /// 責務: `state.phase`・並び順・再読込回数・他セッション・既存KPIを維持したまま負荷要約だけを部分反映できることを確認します。
    func testSessionAcquisitionLoadSummaryUpdatedUpdatesMatchingSessionWithoutReloadingOrChangingPhase() {
        let firstKPI = ConnectionSessionDrivingKPI(maxRPM: 7_000, computedAt: Date(timeIntervalSince1970: 300))
        let first = makeEndedSession(startedAt: Date(timeIntervalSince1970: 100), drivingKPI: firstKPI)
        let second = makeEndedSession(startedAt: Date(timeIntervalSince1970: 200))
        let storage = ConnectionHistoryModelPhase6StorageFake(sessions: [first, second])
        let model = ConnectionHistoryModel(repository: storage)

        model.send(.accountIdentifierChanged("account"))
        model.send(.sortOrderChanged(.oldest))
        let loadsBeforeUpdate = storage.loadCallCount
        XCTAssertEqual(model.state.phase, .loaded)

        let summary = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 210.0,
            completedBatchCount: 50,
            averageRoundDurationSeconds: 1.8,
            effectiveStandardHighRateHz: 0.75,
            hasExtendedHeaderPID: true,
            activePIDCount: 26,
            highFrequencyPIDCount: 8,
            isRateDegradedOrHighLoad: true
        )
        var updatedFirst = first
        updatedFirst.acquisitionLoadSummary = summary
        model.send(.sessionAcquisitionLoadSummaryUpdated(updatedFirst))

        XCTAssertEqual(model.state.phase, .loaded)
        XCTAssertEqual(model.state.sortOrder, .oldest)
        XCTAssertEqual(storage.loadCallCount, loadsBeforeUpdate)
        let refreshedFirst = model.state.sessions.first { $0.id == first.id }
        XCTAssertEqual(refreshedFirst?.acquisitionLoadSummary, summary)
        XCTAssertEqual(refreshedFirst?.drivingKPI, firstKPI)
        XCTAssertNil(model.state.sessions.first { $0.id == second.id }?.acquisitionLoadSummary)

        // 同一値の再送は状態を変えない
        let snapshot = model.state.sessions
        model.send(.sessionAcquisitionLoadSummaryUpdated(updatedFirst))
        XCTAssertEqual(model.state.sessions, snapshot)
    }

    /// アカウント不一致・未存在・`acquisitionLoadSummary == nil`・サインアウト後の通知を無視することを検証します。
    ///
    /// 責務: 無関係または不完全な負荷要約通知で現在アカウントの履歴一覧が汚染されないことを確認します。
    func testSessionAcquisitionLoadSummaryUpdatedIgnoresForeignMissingNilAndSignedOutStates() {
        let initialSummary = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 180.0,
            completedBatchCount: 100,
            averageRoundDurationSeconds: 1.0,
            effectiveStandardHighRateHz: 1.0,
            hasExtendedHeaderPID: false,
            activePIDCount: 10,
            highFrequencyPIDCount: 4,
            isRateDegradedOrHighLoad: false
        )
        let owned = makeEndedSession(account: "account-a", startedAt: Date(timeIntervalSince1970: 100), summary: initialSummary)
        let storage = ConnectionHistoryModelPhase6StorageFake(sessions: [owned])
        let model = ConnectionHistoryModel(repository: storage)
        model.send(.accountIdentifierChanged("account-a"))
        let snapshot = model.state.sessions

        var foreign = makeEndedSession(account: "account-b", startedAt: Date(timeIntervalSince1970: 100))
        foreign.acquisitionLoadSummary = initialSummary
        model.send(.sessionAcquisitionLoadSummaryUpdated(foreign))
        XCTAssertEqual(model.state.sessions, snapshot)

        var missing = makeEndedSession(account: "account-a", startedAt: Date(timeIntervalSince1970: 150))
        missing.acquisitionLoadSummary = initialSummary
        model.send(.sessionAcquisitionLoadSummaryUpdated(missing))
        XCTAssertEqual(model.state.sessions, snapshot)

        var withoutSummary = owned
        withoutSummary.acquisitionLoadSummary = nil
        model.send(.sessionAcquisitionLoadSummaryUpdated(withoutSummary))
        XCTAssertEqual(model.state.sessions, snapshot)

        model.send(.accountIdentifierChanged(nil))
        var afterSignOut = owned
        afterSignOut.acquisitionLoadSummary = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 300.0,
            completedBatchCount: 30,
            averageRoundDurationSeconds: 2.0,
            effectiveStandardHighRateHz: 0.5,
            hasExtendedHeaderPID: true,
            activePIDCount: 28,
            highFrequencyPIDCount: 9,
            isRateDegradedOrHighLoad: true
        )
        model.send(.sessionAcquisitionLoadSummaryUpdated(afterSignOut))
        XCTAssertTrue(model.state.sessions.isEmpty)
    }

    private func makeEndedSession(
        account: String = "account",
        startedAt: Date,
        drivingKPI: ConnectionSessionDrivingKPI? = nil,
        summary: ConnectionSessionAcquisitionLoadSummary? = nil
    ) -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: account,
            startedAt: startedAt,
            drivingKPI: drivingKPI,
            acquisitionLoadSummary: summary
        )
        session.endedAt = startedAt.addingTimeInterval(60)
        session.endReason = .userDisconnected
        return session
    }
}
