import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `GRDBConnectionSessionRepository` の停止確認原子的保存と 3 引数 CAS クリアを検証します。
@MainActor
final class GRDBConnectionSessionStopReviewTests: XCTestCase {
    private static let vehicleA = ConnectionSessionVehicle(
        id: VehicleID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!),
        name: "BRZ",
        displayIdentifier: "ZD8-A"
    )

    /// `saveUserInitiatedStopReview` が最新車両を保ったまま `.userInitiated` と `metadataPendingPublish = true` を設定します。
    ///
    /// 責務: 呼び出し元スナップショットの車両が古くても DB 最新行の車両を上書きせず、停止確認と再公開フラグを原子的に更新することを確認します。
    func testSaveUserInitiatedStopReviewSetsPendingPublishAndPreservesLatestVehicle() throws {
        let fixture = try GRDBConnectionSessionRepositoryPhase6Fixture()
        let vehicleUpdatedAt = Date(timeIntervalSince1970: 5_000)
        var initial = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100)
        )
        initial.endedAt = Date(timeIntervalSince1970: 200)
        initial.endReason = .vehicleNoResponse
        try fixture.repository.save(initial)

        var withVehicle = initial
        withVehicle.vehicle = Self.vehicleA
        withVehicle.vehicleUpdatedAt = vehicleUpdatedAt
        try fixture.repository.save(withVehicle)

        // 呼び出し元の `initial` には車両 `nil` のまま渡す
        let saved = try fixture.repository.saveUserInitiatedStopReview(initial)

        XCTAssertEqual(saved.stopReviewDecision, .userInitiated)
        XCTAssertEqual(saved.vehicle, Self.vehicleA)
        XCTAssertEqual(saved.vehicleUpdatedAt, vehicleUpdatedAt)
        let record = try fixture.storedRecord(initial.id)
        XCTAssertEqual(record.stopReviewDecision, ConnectionSessionStopReviewDecision.userInitiated.rawValue)
        XCTAssertTrue(record.metadataPendingPublish)
        XCTAssertEqual(record.vehicleID, Self.vehicleA.id.rawValue.uuidString.lowercased())
    }

    /// 未終了・要確認でない・別アカウント・不在セッションでは `saveUserInitiatedStopReview` が `.invalidState` で失敗します。
    ///
    /// 責務: 不正な状態や所有境界外で `metadataPendingPublish` や `stopReviewDecision` が変更されないことを確認します。
    func testSaveUserInitiatedStopReviewRejectsInvalidStatesAndForeignAccount() throws {
        let fixture = try GRDBConnectionSessionRepositoryPhase6Fixture()

        let open = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 100))
        try fixture.repository.save(open)
        assertInvalidState { _ = try fixture.repository.saveUserInitiatedStopReview(open) }

        var userDisconnected = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 110)
        )
        userDisconnected.endedAt = Date(timeIntervalSince1970: 120)
        userDisconnected.endReason = .userDisconnected
        try fixture.repository.save(userDisconnected)
        assertInvalidState { _ = try fixture.repository.saveUserInitiatedStopReview(userDisconnected) }

        var foreign = ConnectionSession(
            accountIdentifier: "account-other",
            startedAt: Date(timeIntervalSince1970: 130)
        )
        foreign.endedAt = Date(timeIntervalSince1970: 140)
        foreign.endReason = .connectionLost
        try fixture.repository.save(foreign)
        var spoofed = ConnectionSession(
            id: foreign.id,
            accountIdentifier: "account",
            startedAt: foreign.startedAt
        )
        spoofed.endedAt = foreign.endedAt
        spoofed.endReason = .connectionLost
        assertInvalidState { _ = try fixture.repository.saveUserInitiatedStopReview(spoofed) }
        XCTAssertFalse(try fixture.storedRecord(foreign.id).metadataPendingPublish)
        XCTAssertNil(try fixture.storedRecord(foreign.id).stopReviewDecision)

        var missing = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 150))
        missing.endedAt = Date(timeIntervalSince1970: 160)
        missing.endReason = .connectionLost
        assertInvalidState { _ = try fixture.repository.saveUserInitiatedStopReview(missing) }
    }

    /// 3 引数 `clearMetadataPendingPublish` は両方一致時のみ解除し、2 引数ブリッジは `.userInitiated` を保護します。
    ///
    /// 責務: `vehicleUpdatedAt` と `stopReviewDecision` の両方が一致したときのみ解除され、不一致や 2 引数ブリッジではフラグが維持されることを確認します。
    func testClearMetadataPendingPublishThreeArgumentCASAndTwoArgumentSafeBridge() throws {
        let fixture = try GRDBConnectionSessionRepositoryPhase6Fixture()
        let updatedAt = Date(timeIntervalSince1970: 4_000)
        var session = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            vehicle: Self.vehicleA,
            vehicleUpdatedAt: updatedAt
        )
        session.endedAt = Date(timeIntervalSince1970: 200)
        session.endReason = .connectionLost
        try fixture.repository.save(session)
        _ = try fixture.repository.saveUserInitiatedStopReview(session)

        // stopReviewDecision 不一致（nil）では解除されない
        try fixture.repository.clearMetadataPendingPublish(
            sessionID: session.id,
            expectedVehicleUpdatedAt: updatedAt,
            expectedStopReviewDecision: nil
        )
        XCTAssertTrue(try fixture.storedRecord(session.id).metadataPendingPublish)

        // 旧 2 引数ブリッジは安全側（expectedStopReviewDecision: nil）のため .userInitiated を誤解除しない
        let rawRepo: any ConnectionSessionRawLogRepository = fixture.repository
        try rawRepo.clearMetadataPendingPublish(
            sessionID: session.id,
            expectedVehicleUpdatedAt: updatedAt
        )
        XCTAssertTrue(try fixture.storedRecord(session.id).metadataPendingPublish)

        // vehicleUpdatedAt 不一致では解除されない
        try fixture.repository.clearMetadataPendingPublish(
            sessionID: session.id,
            expectedVehicleUpdatedAt: updatedAt.addingTimeInterval(10),
            expectedStopReviewDecision: .userInitiated
        )
        XCTAssertTrue(try fixture.storedRecord(session.id).metadataPendingPublish)

        // 両方一致（1ms 以内誤差許容）で解除される
        try fixture.repository.clearMetadataPendingPublish(
            sessionID: session.id,
            expectedVehicleUpdatedAt: updatedAt.addingTimeInterval(0.000_5),
            expectedStopReviewDecision: .userInitiated
        )
        XCTAssertFalse(try fixture.storedRecord(session.id).metadataPendingPublish)
    }

    /// 処理が `ConnectionSessionRepositoryError.invalidState` で失敗することを検証します。
    ///
    /// 責務: 送出エラーが `.invalidState` であることを確認します。
    private func assertInvalidState(
        file: StaticString = #filePath,
        line: UInt = #line,
        _ body: () throws -> Void
    ) {
        XCTAssertThrowsError(try body(), file: file, line: line) { error in
            XCTAssertEqual(error as? ConnectionSessionRepositoryError, .invalidState, file: file, line: line)
        }
    }
}
