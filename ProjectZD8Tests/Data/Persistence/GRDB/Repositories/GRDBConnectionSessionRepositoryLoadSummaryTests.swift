import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `GRDBConnectionSessionRepository` における `acquisitionLoadSummary` の保存・非破壊保持・異常値正規化を検証します。
@MainActor
final class GRDBConnectionSessionRepositoryLoadSummaryTests: XCTestCase {
    /// `save(_:)` が `acquisitionLoadSummary` の全フィールドを往復保持し、後続の `nil` 保存では既存値を保持することを検証します。
    ///
    /// 責務: 負荷要約の初回保存・非破壊保持（`incoming == nil`）・明示更新の一連の契約を確認します。
    func testSavePreservesExistingAcquisitionLoadSummaryWhenIncomingIsNilAndUpdatesWhenProvided() throws {
        let repository = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let initialSummary = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 210.5,
            completedBatchCount: 45,
            averageRoundDurationSeconds: 1.8,
            effectiveStandardHighRateHz: 0.75,
            hasExtendedHeaderPID: true,
            activePIDCount: 26,
            highFrequencyPIDCount: 8,
            isRateDegradedOrHighLoad: true
        )
        var session = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            acquisitionLoadSummary: initialSummary
        )
        try repository.save(session)

        let loadedInitial = try XCTUnwrap(repository.sessions(for: "account").first)
        XCTAssertEqual(loadedInitial.acquisitionLoadSummary, initialSummary)

        // メタデータ更新等で acquisitionLoadSummary が nil のインスタンスで save しても既存要約が消えないこと
        session.endedAt = Date(timeIntervalSince1970: 320)
        session.endReason = .userDisconnected
        session.acquisitionLoadSummary = nil
        try repository.save(session)

        let loadedPreserved = try XCTUnwrap(repository.sessions(for: "account").first)
        XCTAssertEqual(loadedPreserved.endReason, .userDisconnected)
        XCTAssertEqual(loadedPreserved.acquisitionLoadSummary, initialSummary)

        // 非 nil の新要約を渡した場合は更新されること
        let updatedSummary = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 300.0,
            completedBatchCount: 150,
            averageRoundDurationSeconds: 1.2,
            effectiveStandardHighRateHz: 1.5,
            hasExtendedHeaderPID: false,
            activePIDCount: 12,
            highFrequencyPIDCount: 4,
            isRateDegradedOrHighLoad: false
        )
        session.acquisitionLoadSummary = updatedSummary
        try repository.save(session)

        let loadedUpdated = try XCTUnwrap(repository.sessions(for: "account").first)
        XCTAssertEqual(loadedUpdated.acquisitionLoadSummary, updatedSummary)
    }

    /// 負値や非有限数を含む `acquisitionLoadSummary` を保存しても SQLite CHECK 制約で失敗せず非負正規化されることを検証します。
    ///
    /// 責務: `GRDBConnectionSessionRepository.save(_:)` 経由でも書込前正規化により DB 障害を起こさないことを確認します。
    func testSaveNormalizesNegativeAndNonFiniteLoadSummaryWithoutSQLiteFailure() throws {
        let repository = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        var session = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            acquisitionLoadSummary: ConnectionSessionAcquisitionLoadSummary(
                validElapsedSeconds: 200.0,
                completedBatchCount: 50,
                averageRoundDurationSeconds: -1.5,
                effectiveStandardHighRateHz: .nan,
                hasExtendedHeaderPID: false,
                activePIDCount: 10,
                highFrequencyPIDCount: 3,
                isRateDegradedOrHighLoad: false
            )
        )
        try repository.save(session)

        let loadedPartial = try XCTUnwrap(repository.sessions(for: "account").first?.acquisitionLoadSummary)
        XCTAssertNil(loadedPartial.averageRoundDurationSeconds)
        XCTAssertNil(loadedPartial.effectiveStandardHighRateHz)
        XCTAssertEqual(loadedPartial.validElapsedSeconds, 200.0)

        // 必須列が負値の場合は DB 保存成功しつつ復号は nil になること
        var secondSession = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 200),
            acquisitionLoadSummary: ConnectionSessionAcquisitionLoadSummary(
                validElapsedSeconds: -5.0,
                completedBatchCount: -1,
                averageRoundDurationSeconds: .infinity,
                effectiveStandardHighRateHz: -0.2,
                hasExtendedHeaderPID: true,
                activePIDCount: -3,
                highFrequencyPIDCount: -1,
                isRateDegradedOrHighLoad: true
            )
        )
        secondSession.endedAt = Date(timeIntervalSince1970: 300)
        secondSession.endReason = .userDisconnected
        try repository.save(secondSession)

        let loadedInvalid = try XCTUnwrap(repository.sessions(for: "account").first { $0.id == secondSession.id })
        XCTAssertNil(loadedInvalid.acquisitionLoadSummary)
    }
}
