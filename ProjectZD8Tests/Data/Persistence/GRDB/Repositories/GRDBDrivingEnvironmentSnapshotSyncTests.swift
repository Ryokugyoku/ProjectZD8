import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `GRDBDrivingEnvironmentSnapshotRepository.endedSessionIDsWithoutSnapshot` の抽出条件・アカウント分離・並び順を検証します。
@MainActor
final class GRDBDrivingEnvironmentSnapshotSyncTests: XCTestCase {
    /// 位置軌跡なしの終了済みセッションを対象にし、未終了・既取得・別アカウントを除外します。
    ///
    /// 責務: 軌跡なし終了セッションの抽出、アカウント一致結合、および `endedAt DESC, id ASC` の並び順を確認します。
    func testEndedSessionIDsWithoutSnapshotFiltersAndOrdersCorrectly() throws {
        let queue = try DatabaseQueue()
        let sessions = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let locations = try GRDBConnectionSessionLocationRepository(databaseQueue: queue)
        let snapshots = try GRDBDrivingEnvironmentSnapshotRepository(databaseQueue: queue)

        let olderNoTrack = try seedSession(account: "account-a", startedAt: 100, endedAt: 120, in: sessions)
        let newerWithTrack = try seedSession(account: "account-a", startedAt: 200, endedAt: 220, in: sessions)
        try appendLocation(for: newerWithTrack, observedAt: 205, in: locations)

        // 同一 endedAt のタイブレーク（id ASC）確認用
        let tieLowerID = ConnectionSessionID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!)
        let tieHigherID = ConnectionSessionID(rawValue: UUID(uuidString: "ffffffff-0000-0000-0000-000000000002")!)
        _ = try seedSession(id: tieHigherID, account: "account-a", startedAt: 300, endedAt: 320, in: sessions)
        _ = try seedSession(id: tieLowerID, account: "account-a", startedAt: 300, endedAt: 320, in: sessions)

        // 除外対象: 未終了 / 既取得 / 別アカウント
        _ = try seedSession(account: "account-a", startedAt: 400, endedAt: nil, in: sessions)
        let alreadySaved = try seedSession(account: "account-a", startedAt: 500, endedAt: 520, in: sessions)
        try snapshots.save(try makeSnapshot(sessionID: alreadySaved, account: "account-a"), isPendingRemoteUpload: false)
        _ = try seedSession(account: "account-b", startedAt: 600, endedAt: 620, in: sessions)

        let result = try snapshots.endedSessionIDsWithoutSnapshot(for: "account-a")
        XCTAssertEqual(result, [tieLowerID, tieHigherID, newerWithTrack, olderNoTrack])
        XCTAssertEqual(try snapshots.pendingFetchSessionIDs(for: "account-a"), [newerWithTrack])
    }

    /// DB 内の `connection_sessions.id` に不正 UUID が含まれる場合に `.integrityConflict` を返します。
    ///
    /// 責務: 不正 UUID 文字列がサイレントに無視されず整合性エラーへ変換されることを確認します。
    func testEndedSessionIDsWithoutSnapshotThrowsIntegrityConflictOnInvalidUUID() throws {
        let queue = try DatabaseQueue()
        let snapshots = try GRDBDrivingEnvironmentSnapshotRepository(databaseQueue: queue)
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO connection_sessions (id, accountIdentifier, startedAt, endedAt, endReason)
                    VALUES ('not-a-uuid', 'account-a', 100, 200, 'userDisconnected')
                    """
            )
        }

        XCTAssertThrowsError(try snapshots.endedSessionIDsWithoutSnapshot(for: "account-a")) { error in
            XCTAssertEqual(error as? DrivingEnvironmentError, .integrityConflict)
        }
    }

    /// 親セッションを投入します。
    ///
    /// 責務: 終了日時の有無を切り替えて `connection_sessions` 行を作成します。
    private func seedSession(
        id: ConnectionSessionID = ConnectionSessionID(),
        account: String,
        startedAt: TimeInterval,
        endedAt: TimeInterval?,
        in repository: GRDBConnectionSessionRepository
    ) throws -> ConnectionSessionID {
        var session = ConnectionSession(
            id: id,
            accountIdentifier: account,
            startedAt: Date(timeIntervalSince1970: startedAt)
        )
        if let endedAt {
            session.endedAt = Date(timeIntervalSince1970: endedAt)
            session.endReason = .userDisconnected
        }
        try repository.save(session)
        return id
    }

    /// 位置サンプル 1 件を追加します。
    ///
    /// 責務: 位置ありセッションの対照条件を作成します。
    private func appendLocation(
        for sessionID: ConnectionSessionID,
        observedAt: TimeInterval,
        in repository: GRDBConnectionSessionLocationRepository
    ) throws {
        let fix = try XCTUnwrap(
            LocationFix(
                latitude: 35.6812,
                longitude: 139.7671,
                altitudeMeters: 10,
                horizontalAccuracyMeters: 5,
                verticalAccuracyMeters: 3,
                speedMetersPerSecond: 10,
                courseDegrees: 90,
                observedAt: Date(timeIntervalSince1970: observedAt),
                monotonicNanoseconds: 1_000
            )
        )
        try repository.appendSample(fix, for: sessionID)
    }

    /// テスト用スナップショットを構築します。
    ///
    /// 責務: 最小限の有効スナップショットを返します。
    private func makeSnapshot(
        sessionID: ConnectionSessionID,
        account: String
    ) throws -> DrivingEnvironmentSnapshot {
        let sample = DrivingEnvironmentSample(
            sequence: 0,
            coordinate: try XCTUnwrap(GeoCoordinate(latitude: 35.6812, longitude: 139.7671)),
            observedAt: Date(timeIntervalSince1970: 1_700_000_000),
            distanceFromStartMeters: 0
        )
        return try XCTUnwrap(
            DrivingEnvironmentSnapshot(
                sessionID: sessionID,
                accountIdentifier: account,
                fetchedAt: Date(timeIntervalSince1970: 1_700_000_010),
                samplingStrategy: .everyFiveKilometers,
                totalDistanceMeters: 0,
                samples: [sample]
            )
        )
    }
}
