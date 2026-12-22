import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// DB 準備不可時の走行環境スナップショット Repository が、すべての操作を `.persistenceUnavailable` として失敗させることを検証します。
final class UnavailableDrivingEnvironmentSnapshotRepositoryTests: XCTestCase {
    /// 一括読取を含むすべての操作が `DrivingEnvironmentError.persistenceUnavailable` を送出することを検証します。
    ///
    /// 責務: 読取・一括読取（空配列含む）・保存・削除・一覧取得・完了記録のいずれの操作も、成功や `nil`・空配列・空辞書へ潰されないことを確認します。
    func testAllOperationsThrowPersistenceUnavailable() throws {
        let repository = UnavailableDrivingEnvironmentSnapshotRepository()
        let sessionID = ConnectionSessionID()
        let coordinate = try XCTUnwrap(GeoCoordinate(latitude: 35.6812, longitude: 139.7671))
        let sample = DrivingEnvironmentSample(
            sequence: 0,
            coordinate: coordinate,
            observedAt: Date(timeIntervalSince1970: 1_700_000_000),
            distanceFromStartMeters: 0
        )
        let snapshot = try XCTUnwrap(
            DrivingEnvironmentSnapshot(
                sessionID: sessionID,
                accountIdentifier: "account-a",
                fetchedAt: Date(timeIntervalSince1970: 1_700_000_010),
                samplingStrategy: .everyFiveKilometers,
                totalDistanceMeters: 0,
                samples: [sample]
            )
        )

        assertPersistenceUnavailable { _ = try repository.snapshot(for: sessionID, accountIdentifier: "account-a") }
        assertPersistenceUnavailable { _ = try repository.snapshots(for: [sessionID], accountIdentifier: "account-a") }
        assertPersistenceUnavailable { _ = try repository.snapshots(for: [], accountIdentifier: "account-a") }
        assertPersistenceUnavailable { try repository.save(snapshot, isPendingRemoteUpload: true) }
        assertPersistenceUnavailable { try repository.delete(sessionID: sessionID, accountIdentifier: "account-a") }
        assertPersistenceUnavailable { try repository.deleteAll(for: "account-a") }
        assertPersistenceUnavailable { _ = try repository.pendingFetchSessionIDs(for: "account-a") }
        assertPersistenceUnavailable { _ = try repository.pendingRemoteUploadSessionIDs(for: "account-a") }
        assertPersistenceUnavailable { try repository.markRemoteUploaded(sessionID: sessionID, accountIdentifier: "account-a") }
        assertPersistenceUnavailable { _ = try repository.endedSessionIDsWithoutSnapshot(for: "account-a") }
    }

    /// 処理が `DrivingEnvironmentError.persistenceUnavailable` で失敗することを検証します。
    ///
    /// 責務: 送出されたエラーが `.persistenceUnavailable` であることを確認します。
    /// - Parameters:
    ///   - file: 失敗を報告するファイル。
    ///   - line: 失敗を報告する行。
    ///   - operation: 検証する処理。
    private func assertPersistenceUnavailable(
        file: StaticString = #filePath,
        line: UInt = #line,
        _ operation: () throws -> Void
    ) {
        XCTAssertThrowsError(try operation(), file: file, line: line) { error in
            XCTAssertEqual(error as? DrivingEnvironmentError, .persistenceUnavailable, file: file, line: line)
        }
    }
}
