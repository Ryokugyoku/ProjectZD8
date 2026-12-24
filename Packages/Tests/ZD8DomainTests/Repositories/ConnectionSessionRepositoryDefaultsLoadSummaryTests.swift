import Foundation
import XCTest
@testable import ZD8Domain

/// `ConnectionSessionRepository.saveAcquisitionLoadSummary` のデフォルト実装を検証します。
@MainActor
final class ConnectionSessionRepositoryDefaultsLoadSummaryTests: XCTestCase {
    /// 未終了・他アカウント・不在・既集計時は `nil` で保存されず、終了済み未集計時のみ非破壊保存されることを検証します。
    ///
    /// 責務: デフォルト実装が所有者境界・終了状態・上書き防止を守りつつ負荷要約だけを `save(_:)` 経由で保存することを確認します。
    func testDefaultSaveAcquisitionLoadSummaryGuardsAndPersists() throws {
        let summary = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 210.0,
            completedBatchCount: 40,
            averageRoundDurationSeconds: 1.8,
            effectiveStandardHighRateHz: 0.8,
            hasExtendedHeaderPID: true,
            activePIDCount: 26,
            highFrequencyPIDCount: 8,
            isRateDegradedOrHighLoad: true
        )
        let kpi = ConnectionSessionDrivingKPI(maxRPM: 6_500, computedAt: Date(timeIntervalSince1970: 500))
        let unended = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 10))
        var ended = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 20),
            drivingKPI: kpi
        )
        ended.endedAt = Date(timeIntervalSince1970: 230)
        ended.endReason = .userDisconnected

        let repo = MinimalLoadSummarySessionRepository(sessions: [unended, ended])

        XCTAssertNil(try repo.saveAcquisitionLoadSummary(summary, for: unended.id, accountIdentifier: "account"))
        XCTAssertNil(try repo.saveAcquisitionLoadSummary(summary, for: ended.id, accountIdentifier: "other-account"))
        XCTAssertNil(try repo.saveAcquisitionLoadSummary(summary, for: ConnectionSessionID(), accountIdentifier: "account"))
        XCTAssertEqual(repo.saveCallCount, 0)

        let saved = try XCTUnwrap(repo.saveAcquisitionLoadSummary(summary, for: ended.id, accountIdentifier: "account"))
        XCTAssertEqual(saved.acquisitionLoadSummary, summary)
        XCTAssertEqual(saved.drivingKPI, kpi)
        XCTAssertEqual(repo.saveCallCount, 1)

        // 既に負荷要約が保存済みの場合は上書きせず nil を返す
        let secondSummary = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 10.0,
            completedBatchCount: 5,
            averageRoundDurationSeconds: 2.0,
            effectiveStandardHighRateHz: nil,
            hasExtendedHeaderPID: false,
            activePIDCount: 2,
            highFrequencyPIDCount: 0,
            isRateDegradedOrHighLoad: false
        )
        XCTAssertNil(try repo.saveAcquisitionLoadSummary(secondSummary, for: ended.id, accountIdentifier: "account"))
        XCTAssertEqual(repo.saveCallCount, 1)
        XCTAssertEqual(try repo.sessions(for: "account").first { $0.id == ended.id }?.acquisitionLoadSummary, summary)
    }
}

private final class MinimalLoadSummarySessionRepository: ConnectionSessionRepository {
    private var storage: [ConnectionSessionID: ConnectionSession]
    private(set) var saveCallCount = 0

    init(sessions: [ConnectionSession]) {
        self.storage = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0) })
    }

    func save(_ session: ConnectionSession) throws {
        saveCallCount += 1
        storage[session.id] = session
    }

    func sessions(for accountIdentifier: String) throws -> [ConnectionSession] {
        storage.values.filter { $0.accountIdentifier == accountIdentifier }
    }
}
