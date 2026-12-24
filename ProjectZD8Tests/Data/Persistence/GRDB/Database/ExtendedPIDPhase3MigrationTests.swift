import Foundation
import GRDB
import XCTest
@testable import ProjectZD8

/// `release_v3_extended_pid_phase3` の移行保全、新設テーブル、追加列およびCHECK制約を検証します。
@MainActor
final class ExtendedPIDPhase3MigrationTests: XCTestCase {
    /// 移行直前のMigration識別子です。
    private static let previousMigration = "release_v2_extended_pid_and_public_master"
    /// 検証対象のPhase 3 Migration識別子です。
    private static let phase3Migration = "release_v3_extended_pid_phase3"

    /// `release_v2` 適用済みDBから既存データを保持したまま Phase 3 スキーマへ非破壊移行できることを検証します。
    ///
    /// 責務: 既存定義・既存セッション行が保全され、新テーブル `vehicle_pid_metric_preferences` と新設列群が作成されることを確認します。
    func testMigratesFromV2PreservingExistingRowsAndAddingPhase3Objects() throws {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue, upTo: Self.previousMigration)
        try queue.write { database in
            try database.execute(
                sql: """
                    INSERT INTO obd_pid_definitions
                        (definitionKey, service, pid, nameKey, requiredByteCount, formula, unit,
                         minimumValue, maximumValue, sourceURI, revision, summaryKey, highValueKey,
                         lowValueKey, correlationKey)
                    VALUES ('v2-rpm', 1, 12, 'obd.pid.01.0C.name', 2, '(A*256+B)/4', 'rpm',
                            0, 16383.75, 'https://example.com/obd', 3, 's', 'h', 'l', 'c')
                    """
            )
            try database.execute(
                sql: "INSERT INTO connection_sessions (id, accountIdentifier, startedAt) VALUES ('s1', 'acc', ?)",
                arguments: [Date(timeIntervalSince1970: 100)]
            )
        }

        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)

        try queue.read { database in
            XCTAssertTrue(try database.tableExists("vehicle_pid_metric_preferences"))
            let prefColumns = Set(try database.columns(in: "vehicle_pid_metric_preferences").map(\.name))
            XCTAssertEqual(
                prefColumns,
                ["vehicleID", "canonicalMetricKey", "preferredService", "preferredPID", "preferredHeader", "updatedAt"]
            )
            XCTAssertEqual(try database.primaryKey("vehicle_pid_metric_preferences").columns, ["vehicleID", "canonicalMetricKey"])

            let defColumns = Set(try database.columns(in: "obd_pid_definitions").map(\.name))
            XCTAssertTrue(defColumns.contains("category"))
            let categoryValue = try String.fetchOne(database, sql: "SELECT category FROM obd_pid_definitions WHERE definitionKey = 'v2-rpm'")
            XCTAssertNil(categoryValue)

            let sessionRow = try XCTUnwrap(try Row.fetchOne(database, sql: "SELECT * FROM connection_sessions WHERE id = 's1'"))
            XCTAssertEqual(sessionRow["acquisitionLoadValidElapsedSeconds"] as DatabaseValue, .null)
            XCTAssertEqual(sessionRow["acquisitionLoadIsRateDegradedOrHighLoad"] as DatabaseValue, .null)
        }
    }

    /// `vehicle_pid_metric_preferences` のCHECK制約が不正入力を拒否することを検証します。
    ///
    /// 責務: 空キー・Service/PID/Header範囲外が直接SQLでも拒否されることを確認します。
    func testVehiclePIDMetricPreferenceCheckConstraintsRejectInvalidRows() throws {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)
        let now = Date(timeIntervalSince1970: 200)

        try queue.write { database in
            try database.execute(
                sql: """
                    INSERT INTO vehicle_pid_metric_preferences
                        (vehicleID, canonicalMetricKey, preferredService, preferredPID, preferredHeader, updatedAt)
                    VALUES ('v1', 'odometer', 34, 4325, 1954, ?)
                    """,
                arguments: [now]
            )
            XCTAssertThrowsError(try insertPreference(database, key: "   ", service: 1, pid: 12, header: nil, at: now))
            XCTAssertThrowsError(try insertPreference(database, key: "k1", service: 256, pid: 12, header: nil, at: now))
            XCTAssertThrowsError(try insertPreference(database, key: "k2", service: 1, pid: 70_000, header: nil, at: now))
            XCTAssertThrowsError(try insertPreference(database, key: "k3", service: 34, pid: 12, header: 0x800, at: now))
        }
    }

    /// `connection_sessions` の負荷要約CHECK制約が負値や範囲外フラグを拒否することを検証します。
    ///
    /// 責務: 負の経過時間や2以上のBoolean整数値がSQLite CHECKで拒否されることを確認します。
    func testConnectionSessionLoadSummaryCheckConstraintsRejectInvalidValues() throws {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)

        try queue.write { database in
            XCTAssertThrowsError(
                try database.execute(
                    sql: """
                        INSERT INTO connection_sessions (id, accountIdentifier, startedAt, acquisitionLoadValidElapsedSeconds)
                        VALUES ('bad1', 'acc', ?, -0.1)
                        """,
                    arguments: [Date(timeIntervalSince1970: 100)]
                )
            )
            XCTAssertThrowsError(
                try database.execute(
                    sql: """
                        INSERT INTO connection_sessions (id, accountIdentifier, startedAt, acquisitionLoadIsRateDegradedOrHighLoad)
                        VALUES ('bad2', 'acc', ?, 2)
                        """,
                    arguments: [Date(timeIntervalSince1970: 100)]
                )
            )
        }
    }

    /// 制約検証用に `vehicle_pid_metric_preferences` へ1行挿入します。
    ///
    /// 責務: 各CHECK制約の境界値・異常値を直接SQLで投入します。
    private func insertPreference(
        _ database: Database,
        key: String,
        service: Int,
        pid: Int,
        header: Int?,
        at date: Date
    ) throws {
        try database.execute(
            sql: """
                INSERT INTO vehicle_pid_metric_preferences
                    (vehicleID, canonicalMetricKey, preferredService, preferredPID, preferredHeader, updatedAt)
                VALUES ('v-invalid', ?, ?, ?, ?, ?)
                """,
            arguments: [key, service, pid, header, date]
        )
    }
}
