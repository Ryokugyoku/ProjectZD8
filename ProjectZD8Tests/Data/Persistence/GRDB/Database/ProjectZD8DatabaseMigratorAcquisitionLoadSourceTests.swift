import Foundation
import GRDB
import XCTest
@testable import ProjectZD8

/// `release_v4_acquisition_load_source` の列追加・既存行保全・CHECK制約を検証します。
@MainActor
final class ProjectZD8DatabaseMigratorAcquisitionLoadSourceTests: XCTestCase {
    private static let previousMigration = "release_v3_extended_pid_phase3"
    private static let v4Migration = "release_v4_acquisition_load_source"

    /// `release_v3` 適用済みDBから既存セッションと負荷要約列を保持したまま `release_v4` へ移行できることを検証します。
    ///
    /// 責務: 既存行の全列が保全され、新設列 `acquisitionLoadIsEstimatedFromRawLogs` が `NULL` 既定で追加されることを確認します。
    func testUpgradeFromV3PreservesExistingSessionRowsAndDefaultsNewColumnToNull() throws {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue, upTo: Self.previousMigration)
        try queue.write { database in
            try database.execute(
                sql: """
                    INSERT INTO connection_sessions (
                        id, accountIdentifier, startedAt, endedAt, endReason,
                        acquisitionLoadValidElapsedSeconds, acquisitionLoadCompletedBatchCount,
                        acquisitionLoadHasExtendedHeaderPID, acquisitionLoadActivePIDCount,
                        acquisitionLoadHighFrequencyPIDCount, acquisitionLoadIsRateDegradedOrHighLoad
                    ) VALUES ('s-v3', 'acc', ?, ?, 'userDisconnected', 190.0, 40, 1, 26, 8, 1)
                    """,
                arguments: [Date(timeIntervalSince1970: 100), Date(timeIntervalSince1970: 300)]
            )
        }
        let before = try queue.read { try XCTUnwrap(try Row.fetchOne($0, sql: "SELECT * FROM connection_sessions WHERE id = 's-v3'")) }
        XCTAssertFalse(before.hasColumn("acquisitionLoadIsEstimatedFromRawLogs"))

        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)

        try queue.read { database in
            let applied = try String.fetchAll(database, sql: "SELECT identifier FROM grdb_migrations ORDER BY rowid")
            let previousIndex = try XCTUnwrap(applied.firstIndex(of: Self.previousMigration))
            XCTAssertEqual(applied.dropFirst(previousIndex + 1).first, Self.v4Migration)

            let after = try XCTUnwrap(try Row.fetchOne(database, sql: "SELECT * FROM connection_sessions WHERE id = 's-v3'"))
            XCTAssertTrue(after.hasColumn("acquisitionLoadIsEstimatedFromRawLogs"))
            XCTAssertEqual(after["acquisitionLoadIsEstimatedFromRawLogs"] as DatabaseValue, .null)
            for column in before.columnNames {
                XCTAssertEqual(after[column] as DatabaseValue, before[column] as DatabaseValue, "column: \(column)")
            }
            XCTAssertEqual(
                Set(after.columnNames),
                Set(before.columnNames).union(["acquisitionLoadIsEstimatedFromRawLogs"])
            )
        }
    }

    /// `acquisitionLoadIsEstimatedFromRawLogs` のCHECK制約が `NULL`・`0`・`1` を許可し、それ以外を拒否することを検証します。
    ///
    /// 責務: `IN (0, 1)` 制約により `2`・`-1`・文字列値が SQLite レベルで拒否されることを確認します。
    func testAcquisitionLoadSourceCheckConstraintAcceptsNullZeroOneAndRejectsOthers() throws {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)
        let startedAt = Date(timeIntervalSince1970: 100)

        try queue.write { database in
            try insertSession(database, id: "ok-null", startedAt: startedAt, estimatedFlag: nil)
            try insertSession(database, id: "ok-0", startedAt: startedAt, estimatedFlag: 0)
            try insertSession(database, id: "ok-1", startedAt: startedAt, estimatedFlag: 1)

            for (idx, invalidValue) in [2, -1].enumerated() {
                XCTAssertThrowsError(
                    try insertSession(database, id: "bad-\(idx)", startedAt: startedAt, estimatedFlag: invalidValue)
                ) { error in
                    XCTAssertEqual((error as? DatabaseError)?.extendedResultCode, .SQLITE_CONSTRAINT_CHECK)
                }
            }
            XCTAssertThrowsError(
                try database.execute(
                    sql: """
                        INSERT INTO connection_sessions
                            (id, accountIdentifier, startedAt, acquisitionLoadIsEstimatedFromRawLogs)
                        VALUES ('bad-str', 'acc', ?, 'true')
                        """,
                    arguments: [startedAt]
                )
            ) { error in
                XCTAssertEqual((error as? DatabaseError)?.extendedResultCode, .SQLITE_CONSTRAINT_CHECK)
            }
        }
    }

    /// 指定した推定フラグ値で接続セッション行を直接挿入します。
    ///
    /// 責務: `acquisitionLoadIsEstimatedFromRawLogs` のCHECK制約境界を検証するための固定SQL挿入を実行します。
    private func insertSession(
        _ database: Database,
        id: String,
        startedAt: Date,
        estimatedFlag: Int?
    ) throws {
        try database.execute(
            sql: """
                INSERT INTO connection_sessions
                    (id, accountIdentifier, startedAt, acquisitionLoadIsEstimatedFromRawLogs)
                VALUES (?, 'acc', ?, ?)
                """,
            arguments: [id, startedAt, estimatedFlag]
        )
    }
}
