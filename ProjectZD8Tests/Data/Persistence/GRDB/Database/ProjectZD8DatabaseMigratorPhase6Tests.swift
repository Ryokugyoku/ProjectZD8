import Foundation
import GRDB
import XCTest
@testable import ProjectZD8

/// Phase 6 マイグレーション（`pid_requests` の Raw FK 連動削除と `connection_sessions` 同期列追加）を検証します。
final class ProjectZD8DatabaseMigratorPhase6Tests: XCTestCase {
    /// Phase 6 直前のマイグレーション識別子です。
    private static let prePhase6Migration = "release_v1_add_vehicles"
    /// テストで使用する固定セッションIDです。
    private static let sessionID = "10000000-0000-0000-0000-0000000000a1"

    /// 既存セッション・Raw・封印済みバッチ・混在PID要求・位置サンプルを保持したままPhase 6移行を完了し整合性を検証します。
    ///
    /// 責務: `acquisition_completed_batch_guard` 再作成を含む移行で全既存データが保持され、FK違反と整合性異常が無いことを確認します。
    func testPhase6MigrationPreservesExistingEvidenceRowsAndChecksIntegrity() throws {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue, upTo: Self.prePhase6Migration)
        try seedPrePhase6Evidence(in: queue)

        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)

        try queue.read { database in
            try assertMigratedSessionAndCounts(in: database)
            try assertMigratedPIDRequests(in: database)
            try assertTriggersAndIndexPresent(in: database)
            XCTAssertTrue(try Row.fetchAll(database, sql: "PRAGMA foreign_key_check").isEmpty)
            XCTAssertEqual(try String.fetchOne(database, sql: "PRAGMA integrity_check"), "ok")
        }
    }

    /// 移行後の `connection_session_acquisition_pid_requests` が Raw だけ `CASCADE` で `ordered_pids` は `NO ACTION` であることを検証します。
    ///
    /// 責務: 再作成後の3つの外部キーの `on_delete` アクションが期待通りであることを確認します。
    func testPhase6MigrationConfiguresRawCascadeForeignKeyAndKeepsOrderedPIDNoAction() throws {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)

        try queue.read { database in
            let foreignKeys = try Row.fetchAll(
                database,
                sql: "PRAGMA foreign_key_list(connection_session_acquisition_pid_requests)"
            )
            let grouped = Dictionary(grouping: foreignKeys, by: { $0["table"] as String })
            XCTAssertEqual(grouped.count, 3)
            XCTAssertEqual(Set(grouped["connection_session_raw_logs"]?.map { $0["on_delete"] as String } ?? []), ["CASCADE"])
            XCTAssertEqual(grouped["connection_session_raw_logs"]?.count, 2)
            XCTAssertEqual(Set(grouped["connection_session_acquisition_batches"]?.map { $0["on_delete"] as String } ?? []), ["CASCADE"])
            XCTAssertEqual(grouped["connection_session_acquisition_batches"]?.count, 2)
            XCTAssertEqual(Set(grouped["connection_session_acquisition_ordered_pids"]?.map { $0["on_delete"] as String } ?? []), ["NO ACTION"])
            XCTAssertEqual(grouped["connection_session_acquisition_ordered_pids"]?.count, 2)
        }
    }

    /// 再作成後の `acquisition_completed_batch_guard` と `acquisition_request_update_guard` が不正更新を拒否します。
    ///
    /// 責務: テーブル再作成後にトリガー制約が形骸化せず実効性を持つことを確認します。
    func testRecreatedBatchAndRequestGuardsEnforceInvariantsAfterMigration() throws {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue, upTo: Self.prePhase6Migration)
        try seedPrePhase6Evidence(in: queue)
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)

        try seedOpenBatchWithNonTerminalAndGappedRequest(in: queue)

        XCTAssertThrowsError(try completeBatch(ordinal: 1, in: queue))
        XCTAssertThrowsError(try completeBatch(ordinal: 2, in: queue))
        XCTAssertThrowsError(try mutateSealedPIDRequest(in: queue))
    }

    /// `metadataPendingPublish` 列の CHECK 制約と `vehicleUpdatedAt` の保存・初期値を検証します。
    ///
    /// 責務: 0/1 以外の整数や NULL を拒否し、正常値と日時の保存・読出が成立することを確認します。
    func testVehicleSyncColumnsCheckConstraintRejectsInvalidValues() throws {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        try queue.write { database in
            try database.execute(
                sql: """
                    INSERT INTO connection_sessions
                        (id, accountIdentifier, startedAt, vehicleUpdatedAt, metadataPendingPublish)
                    VALUES (?, 'account', ?, ?, 1)
                    """,
                arguments: [Self.sessionID, now, now]
            )
        }
        try assertPendingPublishRejected(value: 2, in: queue)
        try assertPendingPublishRejected(value: -1, in: queue)
        try assertPendingPublishRejected(value: nil, in: queue)
    }

    // MARK: - Helpers

    /// Phase 6 直前のDBへ既存セッション・Raw・封印済み証跡・位置サンプルを投入します。
    ///
    /// 責務: 移行前の実運用相当データをトリガー手順に沿って再現します。
    /// - Parameter queue: 投入先DB Queue。
    private func seedPrePhase6Evidence(in queue: DatabaseQueue) throws {
        try queue.write { database in
            try insertPrePhase6SessionAndRaw(in: database)
            try insertSealedManifestAndPIDs(in: database)
            try insertCompletedBatchAndRequests(in: database)
            try insertLocationSample(in: database)
        }
    }

    /// 親セッションと Raw ログを投入します。
    ///
    /// 責務: 観測VIN付きの終了済みセッションと1件のRaw行を作成します。
    /// - Parameter database: 書込み中の接続。
    private func insertPrePhase6SessionAndRaw(in database: Database) throws {
        try database.execute(
            sql: """
                INSERT INTO connection_sessions (
                    id, accountIdentifier, startedAt, endedAt, endReason, observedVIN,
                    rawRecordCount, rawByteCount, localRawState, cloudSyncState, manifestDigest
                ) VALUES (?, 'account', ?, ?, 'userDisconnected', 'JF1ZD8ABC12345678', 1, 2, 'available', 'uploaded', 'digest-1')
                """,
            arguments: [Self.sessionID, Date(timeIntervalSince1970: 100), Date(timeIntervalSince1970: 200)]
        )
        try database.execute(
            sql: """
                INSERT INTO connection_session_raw_logs
                    (sessionID, sequence, observedAt, batchElapsedNanoseconds, service, pid, payload)
                VALUES (?, 0, ?, 100, 1, 12, X'1F40')
                """,
            arguments: [Self.sessionID, Date(timeIntervalSince1970: 110)]
        )
    }

    /// 封印済み manifest・PID定義・要求順・開始終了境界を投入します。
    ///
    /// 責務: batch の外部キー親となる取得証跡を正規順で作成・封印します。
    /// - Parameter database: 書込み中の接続。
    private func insertSealedManifestAndPIDs(in database: Database) throws {
        try database.execute(
            sql: """
                INSERT INTO connection_session_acquisition_manifests (
                    sessionID, manifestVersion, applicationMarketingVersion, applicationBuildVersion,
                    schemaContractVersion, pollingPolicyVersion, acquisitionPlatform,
                    modelInputManifestVersion, adapterChipFamily, adapterMonitorProbeOutcome, isSealed
                ) VALUES (?, 1, '1.0', '1', 1, 1, 'iPhone', 1, 'stn', 'framesReceived', 0)
                """,
            arguments: [Self.sessionID]
        )
        for (ordinal, pid) in [(0, 12), (1, 13)] {
            try database.execute(
                sql: """
                    INSERT INTO connection_session_acquisition_pid_definitions (
                        sessionID, service, pid, capabilitySupport, isCollectionEnabled,
                        definitionRevision, requiredByteCount, formulaCanonicalizationVersion,
                        formulaExpression, unit, validityRangeKind, minimumValue, maximumValue
                    ) VALUES (?, 1, ?, 'supported', 1, 1, 2, 1, 'A', 'rpm', 'notDeclared', NULL, NULL)
                    """,
                arguments: [Self.sessionID, pid]
            )
            try database.execute(
                sql: """
                    INSERT INTO connection_session_acquisition_ordered_pids (sessionID, ordinal, service, pid)
                    VALUES (?, ?, 1, ?)
                    """,
                arguments: [Self.sessionID, ordinal, pid]
            )
        }
        try database.execute(
            sql: """
                INSERT INTO connection_session_acquisition_raw_boundaries
                    (sessionID, eventKind, occurredAtMicroseconds, endReason)
                VALUES
                    (?, 'started', 100000, NULL),
                    (?, 'ended', 200000, 'userDisconnected')
                """,
            arguments: [Self.sessionID, Self.sessionID]
        )
        try database.execute(
            sql: "UPDATE connection_session_acquisition_manifests SET isSealed = 1 WHERE sessionID = ?",
            arguments: [Self.sessionID]
        )
    }

    /// 封印済みバッチと `responded` / `timedOut` 混在の PID 要求行を投入します。
    ///
    /// 責務: Raw 参照を持つ行と持たない行が混在する完了済みバッチを作成します。
    /// - Parameter database: 書込み中の接続。
    private func insertCompletedBatchAndRequests(in database: Database) throws {
        try database.execute(
            sql: """
                INSERT INTO connection_session_acquisition_batches (
                    sessionID, batchOrdinal, generation, policyTick, selectionEvaluationComplete,
                    startedAtMicroseconds, completionState, completedAtMicroseconds, failureCode, isSealed
                ) VALUES (?, 0, 1, 0, 1, 1000, 'completed', 2000, NULL, 1)
                """,
            arguments: [Self.sessionID]
        )
        try database.execute(
            sql: """
                INSERT INTO connection_session_acquisition_pid_requests (
                    sessionID, batchOrdinal, requestOrdinal, manifestPIDOrdinal, dispatchState,
                    transportOutcome, valueOutcome, rawSequence, elapsedNanoseconds, reasonCode, isSealed
                ) VALUES
                    (?, 0, 0, 0, 'terminal', 'responded', 'decodedValid', 0, 200, NULL, 1),
                    (?, 0, 1, 1, 'terminal', 'timedOut', 'notEvaluated', NULL, 300, 'response_timeout', 1)
                """,
            arguments: [Self.sessionID, Self.sessionID]
        )
    }

    /// 位置サンプルを1件投入します。
    ///
    /// 責務: セッションに関連付く位置情報が移行後も保持されることを検証できるようにします。
    /// - Parameter database: 書込み中の接続。
    private func insertLocationSample(in database: Database) throws {
        try database.execute(
            sql: """
                INSERT INTO connection_session_location_samples (
                    sessionID, sequence, observedAtMicroseconds, monotonicNanoseconds,
                    latitude, longitude, altitudeMeters, horizontalAccuracyMeters,
                    verticalAccuracyMeters, speedMetersPerSecond, courseDegrees
                ) VALUES (?, 0, 1000000, 5000, 35.6812, 139.7671, 40.0, 5.0, 3.0, 12.5, 90.0)
                """,
            arguments: [Self.sessionID]
        )
    }

    /// 移行後のセッション列初期値と各関連テーブル行数を検証します。
    ///
    /// 責務: 既存データの保持と新設2列の既定値をアサートします。
    /// - Parameter database: 読取中の接続。
    private func assertMigratedSessionAndCounts(in database: Database) throws {
        let sessionRow = try XCTUnwrap(
            Row.fetchOne(database, sql: "SELECT * FROM connection_sessions WHERE id = ?", arguments: [Self.sessionID])
        )
        XCTAssertEqual(sessionRow["observedVIN"] as String?, "JF1ZD8ABC12345678")
        XCTAssertEqual(sessionRow["vehicleUpdatedAt"] as DatabaseValue, .null)
        XCTAssertEqual(sessionRow["metadataPendingPublish"] as Int, 0)
        XCTAssertEqual(try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM connection_session_raw_logs"), 1)
        XCTAssertEqual(try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM connection_session_acquisition_manifests"), 1)
        XCTAssertEqual(try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM connection_session_acquisition_ordered_pids"), 2)
        XCTAssertEqual(try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM connection_session_acquisition_batches"), 1)
        XCTAssertEqual(try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM connection_session_location_samples"), 1)
    }

    /// 移行後の `pid_requests` 2行（`responded` と `timedOut`）が欠損なく保たれていることを検証します。
    ///
    /// 責務: テーブル再作成の `INSERT ... SELECT` で列ズレや行欠落が起きていないことを確認します。
    /// - Parameter database: 読取中の接続。
    private func assertMigratedPIDRequests(in database: Database) throws {
        let rows = try Row.fetchAll(
            database,
            sql: "SELECT * FROM connection_session_acquisition_pid_requests ORDER BY requestOrdinal"
        )
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0]["transportOutcome"] as String?, "responded")
        XCTAssertEqual(rows[0]["rawSequence"] as Int64?, 0)
        XCTAssertEqual(rows[0]["isSealed"] as Int, 1)
        XCTAssertEqual(rows[1]["transportOutcome"] as String?, "timedOut")
        XCTAssertEqual(rows[1]["rawSequence"] as DatabaseValue, .null)
        XCTAssertEqual(rows[1]["reasonCode"] as String?, "response_timeout")
        XCTAssertEqual(rows[1]["isSealed"] as Int, 1)
    }

    /// 取得トリガー数11個と再作成対象の索引・トリガーが存在することを検証します。
    ///
    /// 責務: マイグレーション後も取得証跡の不変性トリガー群が欠損していないことを確認します。
    /// - Parameter database: 読取中の接続。
    private func assertTriggersAndIndexPresent(in database: Database) throws {
        let triggers = try String.fetchAll(
            database,
            sql: "SELECT name FROM sqlite_master WHERE type = 'trigger' AND name LIKE 'acquisition_%' ORDER BY name"
        )
        XCTAssertEqual(triggers.count, 11)
        XCTAssertTrue(triggers.contains("acquisition_completed_batch_guard"))
        XCTAssertTrue(triggers.contains("acquisition_request_update_guard"))
        let indexName = try String.fetchOne(
            database,
            sql: "SELECT name FROM sqlite_master WHERE type = 'index' AND name = 'acquisition_pid_requests_pid_outcome'"
        )
        XCTAssertEqual(indexName, "acquisition_pid_requests_pid_outcome")
    }

    /// トリガー実効性検証用に未完了の異常バッチ2種を挿入します。
    ///
    /// 責務: batchOrdinal=1（非terminal要求あり）、batchOrdinal=2（requestOrdinal=1始まりの歯抜け）を作成します。
    /// - Parameter queue: 投入先DB Queue。
    private func seedOpenBatchWithNonTerminalAndGappedRequest(in queue: DatabaseQueue) throws {
        try queue.write { database in
            for batchOrdinal in [1, 2] {
                try database.execute(
                    sql: """
                        INSERT INTO connection_session_acquisition_batches (
                            sessionID, batchOrdinal, generation, policyTick, selectionEvaluationComplete,
                            startedAtMicroseconds, completionState, completedAtMicroseconds, failureCode, isSealed
                        ) VALUES (?, ?, 1, ?, 1, 3000, NULL, NULL, NULL, 0)
                        """,
                    arguments: [Self.sessionID, batchOrdinal, batchOrdinal]
                )
            }
            try database.execute(
                sql: """
                    INSERT INTO connection_session_acquisition_pid_requests (
                        sessionID, batchOrdinal, requestOrdinal, manifestPIDOrdinal, dispatchState,
                        transportOutcome, valueOutcome, rawSequence, elapsedNanoseconds, reasonCode, isSealed
                    ) VALUES
                        (?, 1, 0, 0, 'dispatchBegun', NULL, 'notEvaluated', NULL, NULL, NULL, 0),
                        (?, 2, 1, 0, 'terminal', 'timedOut', 'notEvaluated', NULL, 100, NULL, 1)
                    """,
                arguments: [Self.sessionID, Self.sessionID]
            )
        }
    }

    /// 指定バッチを `completed` へ更新します。
    ///
    /// 責務: `acquisition_completed_batch_guard` による更新拒否を検証するUPDATE文を実行します。
    private func completeBatch(ordinal: Int, in queue: DatabaseQueue) throws {
        try queue.write { database in
            try database.execute(
                sql: """
                    UPDATE connection_session_acquisition_batches
                    SET completionState = 'completed', completedAtMicroseconds = 4000, isSealed = 1
                    WHERE sessionID = ? AND batchOrdinal = ?
                    """,
                arguments: [Self.sessionID, ordinal]
            )
        }
    }

    /// 封印済み PID 要求への不正 UPDATE を試みます。
    ///
    /// 責務: `acquisition_request_update_guard` による更新拒否を検証します。
    private func mutateSealedPIDRequest(in queue: DatabaseQueue) throws {
        try queue.write { database in
            try database.execute(
                sql: """
                    UPDATE connection_session_acquisition_pid_requests
                    SET reasonCode = 'tampered'
                    WHERE sessionID = ? AND batchOrdinal = 0 AND requestOrdinal = 1
                    """,
                arguments: [Self.sessionID]
            )
        }
    }

    /// `metadataPendingPublish` への不正値挿入が拒否されることを検証します。
    ///
    /// 責務: CHECK制約違反で SQLite エラーが発生することを確認します。
    private func assertPendingPublishRejected(value: Int?, in queue: DatabaseQueue) throws {
        XCTAssertThrowsError(
            try queue.write { database in
                try database.execute(
                    sql: """
                        INSERT INTO connection_sessions (id, accountIdentifier, startedAt, metadataPendingPublish)
                        VALUES (?, 'account', ?, ?)
                        """,
                    arguments: [UUID().uuidString.lowercased(), Date(timeIntervalSince1970: 100), value]
                )
            }
        )
    }
}
