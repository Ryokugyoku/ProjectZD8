import Foundation
import GRDB
import XCTest
@testable import ProjectZD8

/// Phase 8 マイグレーション（`driving_environment_snapshots` / `driving_environment_samples` 追加）を検証します。
final class ProjectZD8DatabaseMigratorPhase8Tests: XCTestCase {
    /// Phase 8 直前のマイグレーション識別子です。
    private static let prePhase8Migration = "release_v1_add_connection_session_vehicle_sync_columns"
    /// Phase 8 のマイグレーション識別子です。
    private static let phase8Migration = "release_v1_add_driving_environment_snapshots"

    /// 新規 DB への適用で走行環境テーブル・インデックス・外部キー CASCADE 定義が作成されることを検証します。
    ///
    /// 責務: `driving_environment_snapshots`・`driving_environment_samples`・`idx_driving_environment_snapshots_account` の存在と FK 定義を確認します。
    func testPhase8MigrationCreatesTablesIndexAndCascadeForeignKeys() throws {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)

        try queue.read { database in
            XCTAssertTrue(try database.tableExists("driving_environment_snapshots"))
            XCTAssertTrue(try database.tableExists("driving_environment_samples"))
            let indexName = try String.fetchOne(
                database,
                sql: "SELECT name FROM sqlite_master WHERE type = 'index' AND name = 'idx_driving_environment_snapshots_account'"
            )
            XCTAssertEqual(indexName, "idx_driving_environment_snapshots_account")

            let snapshotFKs = try Row.fetchAll(database, sql: "PRAGMA foreign_key_list(driving_environment_snapshots)")
            XCTAssertEqual(snapshotFKs.count, 1)
            XCTAssertEqual(snapshotFKs[0]["table"] as String?, "connection_sessions")
            XCTAssertEqual(snapshotFKs[0]["on_delete"] as String?, "CASCADE")

            let sampleFKs = try Row.fetchAll(database, sql: "PRAGMA foreign_key_list(driving_environment_samples)")
            XCTAssertEqual(sampleFKs.count, 1)
            XCTAssertEqual(sampleFKs[0]["table"] as String?, "driving_environment_snapshots")
            XCTAssertEqual(sampleFKs[0]["on_delete"] as String?, "CASCADE")

            XCTAssertTrue(try Row.fetchAll(database, sql: "PRAGMA foreign_key_check").isEmpty)
            XCTAssertEqual(try String.fetchOne(database, sql: "PRAGMA integrity_check"), "ok")
        }
    }

    /// 既存セッション行を持つ Phase 8 直前 DB からの移行で既存データが保持されマイグレーションが記録されることを検証します。
    ///
    /// 責務: 既存データへの非破壊追加移行が成功し、`"release_v1_add_driving_environment_snapshots"` が適用済みになることを確認します。
    func testPhase8UpgradeFromPriorMigrationPreservesExistingSessions() throws {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue, upTo: Self.prePhase8Migration)
        let sessionID = UUID().uuidString.lowercased()
        try queue.write { database in
            try insertSession(id: sessionID, account: "account-a", in: database)
        }

        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)

        try queue.read { database in
            let applied = try ProjectZD8DatabaseMigrator.migrator.appliedMigrations(database)
            XCTAssertTrue(applied.contains(Self.phase8Migration))
            XCTAssertEqual(
                try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM connection_sessions WHERE id = ?", arguments: [sessionID]),
                1
            )
            XCTAssertTrue(try database.tableExists("driving_environment_snapshots"))
            XCTAssertTrue(try database.tableExists("driving_environment_samples"))
        }
    }

    /// `connection_sessions` 削除時の `ON DELETE CASCADE` で snapshot と samples が自動消去されることを検証します。
    ///
    /// 責務: 親セッション削除で対象セッションの snapshot と配下 samples のみが消え、他セッションが残ることを確認します。
    func testDeletingConnectionSessionCascadesToSnapshotsAndSamples() throws {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)
        let deletedSessionID = UUID().uuidString.lowercased()
        let keptSessionID = UUID().uuidString.lowercased()

        try queue.write { database in
            try insertSession(id: deletedSessionID, account: "account-a", in: database)
            try insertSession(id: keptSessionID, account: "account-a", in: database)
            try insertSnapshotAndSample(sessionID: deletedSessionID, account: "account-a", in: database)
            try insertSnapshotAndSample(sessionID: keptSessionID, account: "account-a", in: database)

            try database.execute(sql: "DELETE FROM connection_sessions WHERE id = ?", arguments: [deletedSessionID])
        }

        try queue.read { database in
            XCTAssertEqual(try snapshotCount(for: deletedSessionID, in: database), 0)
            XCTAssertEqual(try sampleCount(for: deletedSessionID, in: database), 0)
            XCTAssertEqual(try snapshotCount(for: keptSessionID, in: database), 1)
            XCTAssertEqual(try sampleCount(for: keptSessionID, in: database), 1)
        }

        try queue.write { database in
            try database.execute(sql: "DELETE FROM driving_environment_snapshots WHERE sessionID = ?", arguments: [keptSessionID])
        }
        try queue.read { database in
            XCTAssertEqual(try sampleCount(for: keptSessionID, in: database), 0)
            XCTAssertEqual(
                try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM connection_sessions WHERE id = ?", arguments: [keptSessionID]),
                1
            )
        }
    }

    /// スナップショット表とサンプル表の CHECK 制約・FK 制約が不正行を拒否することを検証します。
    ///
    /// 責務: 空アカウント・負距離・範囲外 `pendingRemoteUpload`・負 `sequence`・親不在を拒否することを確認します。
    func testPhase8CheckAndForeignKeyConstraintsRejectInvalidRows() throws {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)
        let validSessionID = UUID().uuidString.lowercased()
        try queue.write { database in
            try insertSession(id: validSessionID, account: "account-a", in: database)
        }

        try assertWriteThrows(in: queue) { db in
            try self.insertSnapshotRow(sessionID: UUID().uuidString.lowercased(), account: "account-a", distance: 0, pending: 1, in: db)
        }
        try assertWriteThrows(in: queue) { db in
            try self.insertSnapshotRow(sessionID: validSessionID, account: "", distance: 0, pending: 1, in: db)
        }
        try assertWriteThrows(in: queue) { db in
            try self.insertSnapshotRow(sessionID: validSessionID, account: "account-a", distance: -1, pending: 1, in: db)
        }
        try assertWriteThrows(in: queue) { db in
            try self.insertSnapshotRow(sessionID: validSessionID, account: "account-a", distance: 0, pending: 2, in: db)
        }

        try queue.write { database in
            try insertSnapshotRow(sessionID: validSessionID, account: "account-a", distance: 100, pending: 1, in: database)
        }
        try assertWriteThrows(in: queue) { db in
            try self.insertSampleRow(sessionID: validSessionID, sequence: -1, in: db)
        }
    }

    // MARK: - Helpers

    /// 親となる接続セッション行を挿入します。
    ///
    /// 責務: 外部キー参照先となる `connection_sessions` 行を1件作成します。
    private func insertSession(id: String, account: String, in database: Database) throws {
        try database.execute(
            sql: "INSERT INTO connection_sessions (id, accountIdentifier, startedAt) VALUES (?, ?, ?)",
            arguments: [id, account, Date(timeIntervalSince1970: 1_700_000_000)]
        )
    }

    /// テスト用のスナップショットとサンプル各 1 行を挿入します。
    ///
    /// 責務: 親子 CASCADE 削除確認用のレコード組を挿入します。
    private func insertSnapshotAndSample(sessionID: String, account: String, in database: Database) throws {
        try insertSnapshotRow(sessionID: sessionID, account: account, distance: 1_250, pending: 1, in: database)
        try insertSampleRow(sessionID: sessionID, sequence: 0, in: database)
    }

    /// `driving_environment_snapshots` へ 1 行挿入します。
    ///
    /// 責務: 任意の値で制約検証用のスナップショット行を挿入します。
    private func insertSnapshotRow(
        sessionID: String,
        account: String,
        distance: Double,
        pending: Int,
        in database: Database
    ) throws {
        try database.execute(
            sql: """
                INSERT INTO driving_environment_snapshots (
                    sessionID, accountIdentifier, fetchedAtMicroseconds,
                    samplingStrategy, totalDistanceMeters, pendingRemoteUpload
                ) VALUES (?, ?, 1700000000000000, 'everyFiveKilometers', ?, ?)
                """,
            arguments: [sessionID, account, distance, pending]
        )
    }

    /// `driving_environment_samples` へ 1 行挿入します。
    ///
    /// 責務: 指定連番の観測サンプル行を 1 件挿入します。
    private func insertSampleRow(sessionID: String, sequence: Int, in database: Database) throws {
        try database.execute(
            sql: """
                INSERT INTO driving_environment_samples (
                    sessionID, sequence, latitude, longitude, observedAtMicroseconds, distanceFromStartMeters
                ) VALUES (?, ?, 35.6812, 139.7671, 1700000000000000, 0)
                """,
            arguments: [sessionID, sequence]
        )
    }

    /// 指定セッションのスナップショット行数を返します。
    ///
    /// 責務: テスト検証用に親表の残存件数を返します。
    private func snapshotCount(for sessionID: String, in database: Database) throws -> Int {
        try Int.fetchOne(
            database,
            sql: "SELECT COUNT(*) FROM driving_environment_snapshots WHERE sessionID = ?",
            arguments: [sessionID]
        ) ?? -1
    }

    /// 指定セッションのサンプル行数を返します。
    ///
    /// 責務: テスト検証用に子表の残存件数を返します。
    private func sampleCount(for sessionID: String, in database: Database) throws -> Int {
        try Int.fetchOne(
            database,
            sql: "SELECT COUNT(*) FROM driving_environment_samples WHERE sessionID = ?",
            arguments: [sessionID]
        ) ?? -1
    }

    /// 書込み処理がエラーを送出することを検証します。
    ///
    /// 責務: 制約違反による SQLite エラー発生を確認します。
    private func assertWriteThrows(
        in queue: DatabaseQueue,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ body: @escaping (Database) throws -> Void
    ) throws {
        XCTAssertThrowsError(try queue.write(body), file: file, line: line)
    }
}
