import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `GRDBDrivingEnvironmentSnapshotRepository` と永続化レコードの保存・検索・削除・整合性検証をテストします。
@MainActor
final class GRDBDrivingEnvironmentSnapshotRepositoryTests: XCTestCase {
    /// Snapshot と Samples（全フィールド・風向投影あり/なし）の原子的保存と復元、アカウント分離を検証します。
    ///
    /// 責務: `sequence` 昇順・風向投影の有無・未保存および別アカウント参照の `nil` 返却を確認します。
    func testSaveAndFetchRestoresFullFieldsAndIsolatesAccounts() throws {
        let env = try makeEnvironment()
        let sessionID = try seedSession(account: "account-a", ended: true, in: env)
        let otherSessionID = try seedSession(account: "account-a", ended: true, in: env)
        let withWind = makeSample(sequence: 0, latitude: 35.6812, longitude: 139.7671, includeOptionals: true)
        let withoutWind = makeSample(sequence: 1, latitude: 35.7000, longitude: 139.8000, includeOptionals: false)
        let snapshot = try makeSnapshot(
            sessionID: sessionID,
            account: "account-a",
            strategy: .tenEqualDivisions,
            distance: 62_500,
            samples: [withWind, withoutWind]
        )

        try env.snapshots.save(snapshot, isPendingRemoteUpload: true)

        XCTAssertEqual(try env.snapshots.snapshot(for: sessionID, accountIdentifier: "account-a"), snapshot)
        XCTAssertNil(try env.snapshots.snapshot(for: sessionID, accountIdentifier: "account-b"))
        XCTAssertNil(try env.snapshots.snapshot(for: otherSessionID, accountIdentifier: "account-a"))
    }

    /// 親セッション不在時と別アカウント所有時に保存が拒否されることを検証します。
    ///
    /// 責務: 不存在セッションは `.invalidSession`、別アカウントは `.integrityConflict` を返し、行を書き込まないことを確認します。
    func testSaveRejectsMissingSessionAndForeignAccountSession() throws {
        let env = try makeEnvironment()
        let missingID = ConnectionSessionID()
        let foreignID = try seedSession(account: "account-b", ended: true, in: env)

        let missingSnapshot = try makeSnapshot(sessionID: missingID, account: "account-a", samples: [makeSample(sequence: 0)])
        assertDrivingError(.invalidSession) {
            try env.snapshots.save(missingSnapshot, isPendingRemoteUpload: true)
        }

        let foreignSnapshot = try makeSnapshot(sessionID: foreignID, account: "account-a", samples: [makeSample(sequence: 0)])
        assertDrivingError(.integrityConflict) {
            try env.snapshots.save(foreignSnapshot, isPendingRemoteUpload: true)
        }
        XCTAssertNil(try env.snapshots.snapshot(for: foreignID, accountIdentifier: "account-b"))
    }

    /// 同一セッションへの上書き保存でスナップショットとサンプル集合が置換されることを検証します。
    ///
    /// 責務: サンプル数が減る再保存時に古いサンプルが残らず、新しい戦略・サンプル・アップロード状態へ更新されることを確認します。
    func testSaveOverwritesExistingSnapshotAndReplacesSamples() throws {
        let env = try makeEnvironment()
        let sessionID = try seedSession(account: "account-a", ended: true, in: env)
        let first = try makeSnapshot(
            sessionID: sessionID,
            account: "account-a",
            strategy: .everyFiveKilometers,
            distance: 5_000,
            samples: [makeSample(sequence: 0), makeSample(sequence: 1)]
        )
        try env.snapshots.save(first, isPendingRemoteUpload: true)

        let updated = try makeSnapshot(
            sessionID: sessionID,
            account: "account-a",
            fetchedAt: Date(timeIntervalSince1970: 1_700_005_000),
            strategy: .tenEqualDivisions,
            distance: 55_000,
            samples: [makeSample(sequence: 0, latitude: 36.0, longitude: 140.0, includeOptionals: false)]
        )
        try env.snapshots.save(updated, isPendingRemoteUpload: false)

        XCTAssertEqual(try env.snapshots.snapshot(for: sessionID, accountIdentifier: "account-a"), updated)
        XCTAssertEqual(try env.snapshots.pendingRemoteUploadSessionIDs(for: "account-a"), [])
        let sampleCount = try env.queue.read {
            try Int.fetchOne(
                $0,
                sql: "SELECT COUNT(*) FROM driving_environment_samples WHERE sessionID = ?",
                arguments: [sessionID.rawValue.uuidString.lowercased()]
            )
        }
        XCTAssertEqual(sampleCount, 1)
    }

    /// `pendingFetchSessionIDs` が終了済み・位置サンプルあり・未取得・同一アカウントのセッションだけを返すことを検証します。
    ///
    /// 責務: 未終了・位置なし・既取得・他アカウントの各除外条件と `endedAt DESC` 順を確認します。
    func testPendingFetchSessionIDsFiltersAndOrdersCorrectly() throws {
        let env = try makeEnvironment()
        let olderEligible = try seedSession(account: "account-a", startedAt: 100, ended: true, withLocation: true, in: env)
        let newerEligible = try seedSession(account: "account-a", startedAt: 200, ended: true, withLocation: true, in: env)
        _ = try seedSession(account: "account-a", startedAt: 300, ended: false, withLocation: true, in: env)
        _ = try seedSession(account: "account-a", startedAt: 400, ended: true, withLocation: false, in: env)
        _ = try seedSession(account: "account-b", startedAt: 500, ended: true, withLocation: true, in: env)

        let alreadyFetched = try seedSession(account: "account-a", startedAt: 600, ended: true, withLocation: true, in: env)
        try env.snapshots.save(
            try makeSnapshot(sessionID: alreadyFetched, account: "account-a", samples: [makeSample(sequence: 0)]),
            isPendingRemoteUpload: false
        )

        let pending = try env.snapshots.pendingFetchSessionIDs(for: "account-a")
        XCTAssertEqual(pending, [newerEligible, olderEligible])
    }

    /// `pendingRemoteUploadSessionIDs` と `markRemoteUploaded` の動作および不正対象拒否を検証します。
    ///
    /// 責務: 保留フラグ管理、取得時刻降順列挙、完了後の除外、不在/別アカウント時の `.invalidSession` 送出を確認します。
    func testPendingRemoteUploadAndMarkRemoteUploaded() throws {
        let env = try makeEnvironment()
        let s1 = try seedSession(account: "account-a", ended: true, in: env)
        let s2 = try seedSession(account: "account-a", ended: true, in: env)
        let sUploaded = try seedSession(account: "account-a", ended: true, in: env)
        let sOther = try seedSession(account: "account-b", ended: true, in: env)

        try env.snapshots.save(
            try makeSnapshot(sessionID: s1, account: "account-a", fetchedAt: Date(timeIntervalSince1970: 1_000), samples: [makeSample(sequence: 0)]),
            isPendingRemoteUpload: true
        )
        try env.snapshots.save(
            try makeSnapshot(sessionID: s2, account: "account-a", fetchedAt: Date(timeIntervalSince1970: 2_000), samples: [makeSample(sequence: 0)]),
            isPendingRemoteUpload: true
        )
        try env.snapshots.save(
            try makeSnapshot(sessionID: sUploaded, account: "account-a", fetchedAt: Date(timeIntervalSince1970: 3_000), samples: [makeSample(sequence: 0)]),
            isPendingRemoteUpload: false
        )
        try env.snapshots.save(
            try makeSnapshot(sessionID: sOther, account: "account-b", fetchedAt: Date(timeIntervalSince1970: 4_000), samples: [makeSample(sequence: 0)]),
            isPendingRemoteUpload: true
        )

        XCTAssertEqual(try env.snapshots.pendingRemoteUploadSessionIDs(for: "account-a"), [s2, s1])

        try env.snapshots.markRemoteUploaded(sessionID: s2, accountIdentifier: "account-a")
        XCTAssertEqual(try env.snapshots.pendingRemoteUploadSessionIDs(for: "account-a"), [s1])

        assertDrivingError(.invalidSession) {
            try env.snapshots.markRemoteUploaded(sessionID: s2, accountIdentifier: "account-b")
        }
        assertDrivingError(.invalidSession) {
            try env.snapshots.markRemoteUploaded(sessionID: ConnectionSessionID(), accountIdentifier: "account-a")
        }
    }

    /// `delete` と `deleteAll` がアカウント境界を守りつつ親表とサンプル表を消去することを検証します。
    ///
    /// 責務: 単一削除・アカウント全削除で他アカウントデータが保持され、配下サンプルも CASCADE 消去されることを確認します。
    func testDeleteAndDeleteAllRespectAccountBoundaries() throws {
        let env = try makeEnvironment()
        let a1 = try seedSession(account: "account-a", ended: true, in: env)
        let a2 = try seedSession(account: "account-a", ended: true, in: env)
        let b1 = try seedSession(account: "account-b", ended: true, in: env)

        try env.snapshots.save(try makeSnapshot(sessionID: a1, account: "account-a", samples: [makeSample(sequence: 0)]), isPendingRemoteUpload: true)
        try env.snapshots.save(try makeSnapshot(sessionID: a2, account: "account-a", samples: [makeSample(sequence: 0)]), isPendingRemoteUpload: true)
        try env.snapshots.save(try makeSnapshot(sessionID: b1, account: "account-b", samples: [makeSample(sequence: 0)]), isPendingRemoteUpload: true)

        XCTAssertEqual(try sampleRowCount(for: a1, in: env.queue), 1)
        XCTAssertEqual(try sampleRowCount(for: a2, in: env.queue), 1)
        XCTAssertEqual(try sampleRowCount(for: b1, in: env.queue), 1)

        try env.snapshots.delete(sessionID: a1, accountIdentifier: "account-b")
        XCTAssertNotNil(try env.snapshots.snapshot(for: a1, accountIdentifier: "account-a"))
        XCTAssertEqual(try sampleRowCount(for: a1, in: env.queue), 1)

        try env.snapshots.delete(sessionID: a1, accountIdentifier: "account-a")
        XCTAssertNil(try env.snapshots.snapshot(for: a1, accountIdentifier: "account-a"))
        XCTAssertEqual(try sampleRowCount(for: a1, in: env.queue), 0)
        XCTAssertNotNil(try env.snapshots.snapshot(for: a2, accountIdentifier: "account-a"))
        XCTAssertEqual(try sampleRowCount(for: a2, in: env.queue), 1)

        try env.snapshots.deleteAll(for: "account-a")
        XCTAssertNil(try env.snapshots.snapshot(for: a2, accountIdentifier: "account-a"))
        XCTAssertEqual(try sampleRowCount(for: a2, in: env.queue), 0)
        XCTAssertNotNil(try env.snapshots.snapshot(for: b1, accountIdentifier: "account-b"))
        XCTAssertEqual(try sampleRowCount(for: b1, in: env.queue), 1)
    }

    /// 破損した DB 行や不正なレコード値を検出した際に `.integrityConflict` を送出することを検証します。
    ///
    /// 責務: 未知戦略・不完全風向投影・範囲外座標・負値および範囲外日時が整合性エラーになることを確認します。
    func testCorruptedRecordsAndInvalidValuesThrowIntegrityConflict() throws {
        let env = try makeEnvironment()
        let s1 = try seedSession(account: "account-a", ended: true, in: env)
        try env.snapshots.save(try makeSnapshot(sessionID: s1, account: "account-a", samples: [makeSample(sequence: 0)]), isPendingRemoteUpload: false)

        try env.queue.write { db in
            try db.execute(
                sql: "UPDATE driving_environment_samples SET headwindMetersPerSecond = NULL WHERE sessionID = ?",
                arguments: [s1.rawValue.uuidString.lowercased()]
            )
        }
        assertDrivingError(.integrityConflict) {
            _ = try env.snapshots.snapshot(for: s1, accountIdentifier: "account-a")
        }

        try env.queue.write { db in
            try db.execute(
                sql: """
                    UPDATE driving_environment_samples
                    SET headwindMetersPerSecond = NULL, crosswindMetersPerSecond = NULL, relativeAngleDegrees = NULL,
                        latitude = 95.0
                    WHERE sessionID = ?
                    """,
                arguments: [s1.rawValue.uuidString.lowercased()]
            )
        }
        assertDrivingError(.integrityConflict) {
            _ = try env.snapshots.snapshot(for: s1, accountIdentifier: "account-a")
        }

        try env.snapshots.delete(sessionID: s1, accountIdentifier: "account-a")
        try env.snapshots.save(try makeSnapshot(sessionID: s1, account: "account-a", samples: [makeSample(sequence: 0)]), isPendingRemoteUpload: false)
        try env.queue.write { db in
            try db.execute(
                sql: "UPDATE driving_environment_snapshots SET samplingStrategy = 'unknown' WHERE sessionID = ?",
                arguments: [s1.rawValue.uuidString.lowercased()]
            )
        }
        assertDrivingError(.integrityConflict) {
            _ = try env.snapshots.snapshot(for: s1, accountIdentifier: "account-a")
        }

        assertDrivingError(.integrityConflict) {
            _ = try DrivingEnvironmentSampleRecord(
                sample: makeSample(sequence: -1),
                sessionID: s1
            )
        }
        assertDrivingError(.integrityConflict) {
            _ = try DrivingEnvironmentSnapshotRecord.microseconds(for: Date(timeIntervalSince1970: 1e20))
        }
    }

    // MARK: - Helpers

    /// テスト用同一 DB Queue 上の Repository 群を生成します。
    ///
    /// 責務: セッション・位置・走行環境の 3 Repository を 1 つのインメモリ DB へ接続します。
    private func makeEnvironment() throws -> (
        queue: DatabaseQueue,
        sessions: GRDBConnectionSessionRepository,
        locations: GRDBConnectionSessionLocationRepository,
        snapshots: GRDBDrivingEnvironmentSnapshotRepository
    ) {
        let queue = try DatabaseQueue()
        let sessions = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let locations = try GRDBConnectionSessionLocationRepository(databaseQueue: queue)
        let snapshots = try GRDBDrivingEnvironmentSnapshotRepository(databaseQueue: queue)
        return (queue, sessions, locations, snapshots)
    }

    /// 親セッション（および任意で位置サンプル）を投入して ID を返します。
    ///
    /// 責務: 取得待ち条件や外部キー親となる接続セッションを準備します。
    private func seedSession(
        account: String,
        startedAt: TimeInterval = 100,
        ended: Bool,
        withLocation: Bool = false,
        in env: (
            queue: DatabaseQueue,
            sessions: GRDBConnectionSessionRepository,
            locations: GRDBConnectionSessionLocationRepository,
            snapshots: GRDBDrivingEnvironmentSnapshotRepository
        )
    ) throws -> ConnectionSessionID {
        let id = ConnectionSessionID()
        let startDate = Date(timeIntervalSince1970: startedAt)
        try env.sessions.save(ConnectionSession(id: id, accountIdentifier: account, startedAt: startDate))
        if withLocation {
            let fix = try XCTUnwrap(
                LocationFix(
                    latitude: 35.6812,
                    longitude: 139.7671,
                    altitudeMeters: 10,
                    horizontalAccuracyMeters: 5,
                    verticalAccuracyMeters: 3,
                    speedMetersPerSecond: 10,
                    courseDegrees: 90,
                    observedAt: startDate.addingTimeInterval(1),
                    monotonicNanoseconds: 1_000
                )
            )
            try env.locations.appendSample(fix, for: id)
        }
        if ended {
            var endedSession = ConnectionSession(id: id, accountIdentifier: account, startedAt: startDate)
            endedSession.endedAt = startDate.addingTimeInterval(10)
            endedSession.endReason = .userDisconnected
            try env.sessions.save(endedSession)
        }
        return id
    }

    /// テスト用観測サンプルを生成します。
    ///
    /// 責務: 全任意項目・風向投影の有無を切り替えられるサンプルを構築します。
    private func makeSample(
        sequence: Int,
        latitude: Double = 35.6812,
        longitude: Double = 139.7671,
        includeOptionals: Bool = true
    ) -> DrivingEnvironmentSample {
        let coordinate = GeoCoordinate(latitude: latitude, longitude: longitude)!
        let observedAt = Date(timeIntervalSince1970: 1_700_000_000.5 + Double(sequence))
        let distance = Double(max(sequence, 0) * 5_000)
        if !includeOptionals {
            return DrivingEnvironmentSample(
                sequence: sequence,
                coordinate: coordinate,
                observedAt: observedAt,
                distanceFromStartMeters: distance
            )
        }
        return DrivingEnvironmentSample(
            sequence: sequence,
            coordinate: coordinate,
            observedAt: observedAt,
            distanceFromStartMeters: distance,
            headingDegrees: 90.0,
            temperatureCelsius: 18.5,
            humidityRatio: 0.62,
            pressureHectopascals: 1013.2,
            precipitationIntensityMillimetersPerHour: 0.2,
            windSpeedMetersPerSecond: 4.5,
            windDirectionDegrees: 180.0,
            conditionCode: "clear",
            symbolName: "sun.max.fill",
            windProjection: DrivingEnvironmentWindProjection(
                headwindMetersPerSecond: 1.5,
                crosswindMetersPerSecond: -4.2,
                relativeAngleDegrees: 70.0
            )
        )
    }

    /// テスト用スナップショットを生成します。
    ///
    /// 責務: 不変条件を満たす `DrivingEnvironmentSnapshot` をアンラップ済みで返します。
    private func makeSnapshot(
        sessionID: ConnectionSessionID,
        account: String,
        fetchedAt: Date = Date(timeIntervalSince1970: 1_700_001_000.25),
        strategy: DrivingEnvironmentSamplingStrategy = .everyFiveKilometers,
        distance: Double = 5_000,
        samples: [DrivingEnvironmentSample]
    ) throws -> DrivingEnvironmentSnapshot {
        try XCTUnwrap(
            DrivingEnvironmentSnapshot(
                sessionID: sessionID,
                accountIdentifier: account,
                fetchedAt: fetchedAt,
                samplingStrategy: strategy,
                totalDistanceMeters: distance,
                samples: samples
            )
        )
    }

    /// 指定セッションの `driving_environment_samples` 行数を SQL で直接取得します。
    ///
    /// 責務: CASCADE 削除・上書き時の子テーブル行数を直接検証します。
    private func sampleRowCount(for sessionID: ConnectionSessionID, in queue: DatabaseQueue) throws -> Int {
        try queue.read { db in
            try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM driving_environment_samples WHERE sessionID = ?",
                arguments: [sessionID.rawValue.uuidString.lowercased()]
            ) ?? -1
        }
    }

    /// 指定した `DrivingEnvironmentError` が送出されることを検証します。
    ///
    /// 責務: 送出されたエラーが期待値と一致することを確認します。
    private func assertDrivingError(
        _ expected: DrivingEnvironmentError,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ body: () throws -> Void
    ) {
        XCTAssertThrowsError(try body(), file: file, line: line) { error in
            XCTAssertEqual(error as? DrivingEnvironmentError, expected, file: file, line: line)
        }
    }
}
