import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `GRDBDrivingEnvironmentSnapshotRepository.snapshots(for:accountIdentifier:)` の一括横断クエリを検証します。
@MainActor
final class GRDBDrivingEnvironmentSnapshotRepositoryBatchQueryTests: XCTestCase {
    /// 空配列、重複 `sessionID` 排除、未保存除外、他アカウント隔離を検証します。
    ///
    /// 責務: `snapshots(for:accountIdentifier:)` が空配列に空辞書を返し、対象アカウントの一致スナップショットだけを返すことを確認します。
    func testSnapshotsForSessionIDsEmptyDeduplicatedAndAccountIsolated() throws {
        let env = try makeEnvironment()
        XCTAssertEqual(try env.snapshots.snapshots(for: [], accountIdentifier: "account-a"), [:])

        let sessionA1 = try seedEndedSession(account: "account-a", in: env)
        let sessionA2 = try seedEndedSession(account: "account-a", in: env)
        let unsavedA = try seedEndedSession(account: "account-a", in: env)
        let foreignB = try seedEndedSession(account: "account-b", in: env)
        let missingID = ConnectionSessionID()

        let snapA1 = try makeSnapshot(sessionID: sessionA1, account: "account-a", samples: [makeSample(sequence: 0)])
        let snapA2 = try makeSnapshot(sessionID: sessionA2, account: "account-a", samples: [makeSample(sequence: 0)])
        let snapB = try makeSnapshot(sessionID: foreignB, account: "account-b", samples: [makeSample(sequence: 0)])

        try env.snapshots.save(snapA1, isPendingRemoteUpload: true)
        try env.snapshots.save(snapA2, isPendingRemoteUpload: false)
        try env.snapshots.save(snapB, isPendingRemoteUpload: true)

        let result = try env.snapshots.snapshots(
            for: [sessionA1, sessionA2, sessionA1, unsavedA, foreignB, missingID],
            accountIdentifier: "account-a"
        )

        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result[sessionA1], snapA1)
        XCTAssertEqual(result[sessionA2], snapA2)
        XCTAssertNil(result[unsavedA])
        XCTAssertNil(result[foreignB])
        XCTAssertNil(result[missingID])
    }

    /// 複数セッションの一括取得で配下サンプルが `sequence` 昇順かつ全項目一致で復元されることを検証します。
    ///
    /// 責務: 複数セッションにまたがるサンプル行が混線せず、`sequence` 昇順で復元されることを確認します。
    func testSnapshotsForSessionIDsRestoresSamplesInSequenceOrder() throws {
        let env = try makeEnvironment()
        let firstID = try seedEndedSession(account: "account-a", in: env)
        let secondID = try seedEndedSession(account: "account-a", in: env)

        let firstSamples = [
            makeSample(sequence: 0, latitude: 35.1, includeOptionals: true),
            makeSample(sequence: 1, latitude: 35.2, includeOptionals: false),
            makeSample(sequence: 2, latitude: 35.3, includeOptionals: true)
        ]
        let secondSamples = [
            makeSample(sequence: 0, latitude: 36.1, includeOptionals: false),
            makeSample(sequence: 1, latitude: 36.2, includeOptionals: true)
        ]
        let firstSnapshot = try makeSnapshot(sessionID: firstID, account: "account-a", samples: firstSamples)
        let secondSnapshot = try makeSnapshot(sessionID: secondID, account: "account-a", samples: secondSamples)

        try env.snapshots.save(firstSnapshot, isPendingRemoteUpload: false)
        try env.snapshots.save(secondSnapshot, isPendingRemoteUpload: true)

        // sequence 降順で挿入し直しても、一括取得は sequence 昇順で復元する
        try env.queue.write { database in
            try DrivingEnvironmentSampleRecord.deleteAll(database)
            for sample in firstSamples.reversed() {
                try DrivingEnvironmentSampleRecord(sample: sample, sessionID: firstID).insert(database)
            }
            for sample in secondSamples.reversed() {
                try DrivingEnvironmentSampleRecord(sample: sample, sessionID: secondID).insert(database)
            }
        }

        let loaded = try env.snapshots.snapshots(for: [secondID, firstID], accountIdentifier: "account-a")
        XCTAssertEqual(loaded[firstID], firstSnapshot)
        XCTAssertEqual(loaded[secondID], secondSnapshot)
        XCTAssertEqual(loaded[firstID]?.samples.map(\.sequence), [0, 1, 2])
        XCTAssertEqual(loaded[secondID]?.samples.map(\.sequence), [0, 1])
    }

    /// 400 件超（450 セッション）に対してチャンク分割 `IN (...)` クエリで全件正常取得できることを検証します。
    ///
    /// 責務: `sessionQueryChunkSize = 400` を跨ぐセッション群で 450 件すべてが欠落・順序崩れなく復元されることを確認します。
    func testSnapshotsFor450SessionsAcrossChunks() throws {
        let env = try makeEnvironment()
        let sessionIDs = (0..<450).map { _ in ConnectionSessionID() }
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

        try env.queue.write { database in
            for (index, id) in sessionIDs.enumerated() {
                var session = ConnectionSession(id: id, accountIdentifier: "account-a", startedAt: baseDate)
                session.endedAt = baseDate.addingTimeInterval(60)
                session.endReason = .userDisconnected
                try ConnectionSessionRecord(session: session).insert(database)

                let s0 = makeSample(sequence: 0, latitude: 35.0 + Double(index % 10) * 0.01, includeOptionals: false)
                let s1 = makeSample(sequence: 1, latitude: 35.5 + Double(index % 10) * 0.01, includeOptionals: true)
                let snap = try makeSnapshot(sessionID: id, account: "account-a", samples: [s0, s1])
                try DrivingEnvironmentSnapshotRecord(snapshot: snap, isPendingRemoteUpload: false).insert(database)
                try DrivingEnvironmentSampleRecord(sample: s0, sessionID: id).insert(database)
                try DrivingEnvironmentSampleRecord(sample: s1, sessionID: id).insert(database)
            }
        }

        let loaded = try env.snapshots.snapshots(for: sessionIDs, accountIdentifier: "account-a")
        XCTAssertEqual(loaded.count, 450)
        for (index, id) in sessionIDs.enumerated() {
            let snap = try XCTUnwrap(loaded[id])
            XCTAssertEqual(snap.samples.map(\.sequence), [0, 1])
            XCTAssertEqual(snap.samples[0].coordinate.latitude, 35.0 + Double(index % 10) * 0.01, accuracy: 0.0001)
            XCTAssertEqual(snap.samples[1].coordinate.latitude, 35.5 + Double(index % 10) * 0.01, accuracy: 0.0001)
        }
    }

    /// 先頭 400 件の 1 チャンク目が空ヒットであっても、2 チャンク目（後半 50 件）が漏れなく返ることを検証します。
    ///
    /// 責務: `fetchSnapshotChunk` の早期リターンが後続チャンクの取得を打ち切らないことを確認します。
    func testSnapshotsFor450SessionIDsWithEmptyFirstChunkReturnsSecondChunk50() throws {
        let env = try makeEnvironment()
        let sessionIDs = (0..<450).map { _ in ConnectionSessionID() }
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

        try env.queue.write { database in
            for (index, id) in sessionIDs.enumerated() where index >= 400 {
                var session = ConnectionSession(id: id, accountIdentifier: "account-a", startedAt: baseDate)
                session.endedAt = baseDate.addingTimeInterval(60)
                session.endReason = .userDisconnected
                try ConnectionSessionRecord(session: session).insert(database)

                let sample = makeSample(sequence: 0, latitude: 36.0 + Double(index - 400) * 0.01, includeOptionals: true)
                let snap = try makeSnapshot(sessionID: id, account: "account-a", samples: [sample])
                try DrivingEnvironmentSnapshotRecord(snapshot: snap, isPendingRemoteUpload: false).insert(database)
                try DrivingEnvironmentSampleRecord(sample: sample, sessionID: id).insert(database)
            }
        }

        let loaded = try env.snapshots.snapshots(for: sessionIDs, accountIdentifier: "account-a")
        XCTAssertEqual(loaded.count, 50)
        for index in 0..<400 {
            XCTAssertNil(loaded[sessionIDs[index]])
        }
        for index in 400..<450 {
            let snap = try XCTUnwrap(loaded[sessionIDs[index]])
            XCTAssertEqual(snap.samples.count, 1)
            XCTAssertEqual(snap.samples[0].coordinate.latitude, 36.0 + Double(index - 400) * 0.01, accuracy: 0.0001)
        }
    }

    /// 一括取得時に不正座標・負距離・不正連番・未知戦略を含む破損行を `.integrityConflict` として拒否することを検証します。
    ///
    /// 責務: 破損レコードが黙ってスキップされたり不正な Domain 値として復元されたりしないことを確認します。
    func testSnapshotsForSessionIDsRejectsCorruptedSnapshotAndSampleRows() throws {
        let corruptedCases: [(String, (Database, String) throws -> Void)] = [
            ("不正座標", { db, key in
                try db.execute(
                    sql: "UPDATE driving_environment_samples SET latitude = 95.0 WHERE sessionID = ?",
                    arguments: [key]
                )
            }),
            ("負距離", { db, key in
                try db.execute(
                    sql: "UPDATE driving_environment_samples SET distanceFromStartMeters = -10.0 WHERE sessionID = ?",
                    arguments: [key]
                )
            }),
            ("不正連番", { db, key in
                try db.execute(sql: "PRAGMA ignore_check_constraints = ON")
                try db.execute(
                    sql: "UPDATE driving_environment_samples SET sequence = -1 WHERE sessionID = ?",
                    arguments: [key]
                )
                try db.execute(sql: "PRAGMA ignore_check_constraints = OFF")
            }),
            ("未知サンプリング戦略", { db, key in
                try db.execute(
                    sql: "UPDATE driving_environment_snapshots SET samplingStrategy = 'unknown' WHERE sessionID = ?",
                    arguments: [key]
                )
            })
        ]

        for (label, corrupt) in corruptedCases {
            let env = try makeEnvironment()
            let sessionID = try seedEndedSession(account: "account-a", in: env)
            let snap = try makeSnapshot(sessionID: sessionID, account: "account-a", samples: [makeSample(sequence: 0)])
            try env.snapshots.save(snap, isPendingRemoteUpload: false)

            let key = sessionID.rawValue.uuidString.lowercased()
            try env.queue.write { db in
                try corrupt(db, key)
            }

            XCTAssertThrowsError(
                try env.snapshots.snapshots(for: [sessionID], accountIdentifier: "account-a"),
                "\(label) でエラーになるべき"
            ) { error in
                XCTAssertEqual(error as? DrivingEnvironmentError, .integrityConflict, "\(label)")
            }
        }
    }

    // MARK: - Helpers

    /// インメモリ DB 上にセッション・環境スナップショット Repository を構築します。
    ///
    /// 責務: 同一インメモリ SQLite 接続へテスト対象 Repository 群を接続します。
    private func makeEnvironment() throws -> (
        queue: DatabaseQueue,
        sessions: GRDBConnectionSessionRepository,
        snapshots: GRDBDrivingEnvironmentSnapshotRepository
    ) {
        let queue = try DatabaseQueue()
        let sessions = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let snapshots = try GRDBDrivingEnvironmentSnapshotRepository(databaseQueue: queue)
        return (queue, sessions, snapshots)
    }

    /// 終了済み親セッションを 1 件投入して識別子を返します。
    ///
    /// 責務: 外部キー親となる終了済み接続セッションを作成します。
    private func seedEndedSession(
        account: String,
        in env: (
            queue: DatabaseQueue,
            sessions: GRDBConnectionSessionRepository,
            snapshots: GRDBDrivingEnvironmentSnapshotRepository
        )
    ) throws -> ConnectionSessionID {
        let id = ConnectionSessionID()
        let start = Date(timeIntervalSince1970: 100)
        var ended = ConnectionSession(id: id, accountIdentifier: account, startedAt: start)
        ended.endedAt = start.addingTimeInterval(30)
        ended.endReason = .userDisconnected
        try env.sessions.save(ended)
        return id
    }

    /// テスト用観測サンプルを生成します。
    ///
    /// 責務: 任意項目の有無を切り替えた決定論的 `DrivingEnvironmentSample` を返します。
    private func makeSample(
        sequence: Int,
        latitude: Double = 35.6812,
        includeOptionals: Bool = true
    ) -> DrivingEnvironmentSample {
        let coordinate = GeoCoordinate(latitude: latitude, longitude: 139.7671)!
        let observedAt = Date(timeIntervalSince1970: 1_700_000_000.5 + Double(sequence))
        let distance = Double(sequence * 5_000)
        guard includeOptionals else {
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
            headingDegrees: 90,
            temperatureCelsius: 19.5,
            humidityRatio: 0.6,
            pressureHectopascals: 1012.5,
            precipitationIntensityMillimetersPerHour: 0.0,
            windSpeedMetersPerSecond: 3.5,
            windDirectionDegrees: 180,
            conditionCode: "clear",
            symbolName: "sun.max.fill",
            windProjection: DrivingEnvironmentWindProjection(
                headwindMetersPerSecond: 1.0,
                crosswindMetersPerSecond: -2.0,
                relativeAngleDegrees: 60.0
            )
        )
    }

    /// テスト用スナップショットを生成します。
    ///
    /// 責務: 不変条件を満たす `DrivingEnvironmentSnapshot` を返します。
    private func makeSnapshot(
        sessionID: ConnectionSessionID,
        account: String,
        samples: [DrivingEnvironmentSample]
    ) throws -> DrivingEnvironmentSnapshot {
        try XCTUnwrap(
            DrivingEnvironmentSnapshot(
                sessionID: sessionID,
                accountIdentifier: account,
                fetchedAt: Date(timeIntervalSince1970: 1_700_001_000.25),
                samplingStrategy: .everyFiveKilometers,
                totalDistanceMeters: 5_000,
                samples: samples
            )
        )
    }
}
