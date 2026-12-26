import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `release_v5_extended_pid_phase2_5` の非破壊移行、CHECK制約、複合PK分離、およびNS-3不変条件を検証します。
@MainActor
final class ExtendedPIDPhase25MigrationTests: XCTestCase {
    /// 移行直前のMigration識別子です。
    private static let previousMigration = "release_v4_acquisition_load_source"

    /// `release_v4` 適用済みDBから既存定義行を `.officialAdmin` として保全し、4新規テーブルと索引を作成することを検証します。
    ///
    /// 責務: `obd_pid_definitions.originKind` の既定値付与、CHECK制約、および4表と索引群の作成を確認します。
    func testMigratesFromV4PreservingExistingDefinitionsAndCreatingPhase25Tables() throws {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue, upTo: Self.previousMigration)
        try queue.write { database in
            try database.execute(
                sql: """
                    INSERT INTO obd_pid_definitions
                        (definitionKey, service, pid, nameKey, requiredByteCount, formula, unit,
                         minimumValue, maximumValue, masterSource, sourceURI, revision,
                         summaryKey, highValueKey, lowValueKey, correlationKey)
                    VALUES ('s1-p12-h-1-m-tANY-yf-1-yt-1-v', 1, 12, 'obd.pid.01.0C.name', 2,
                            '(A*256+B)/4', 'rpm', 0, 16383.75, 'bundled', 'https://example.com/obd',
                            1, 's', 'h', 'l', 'c')
                    """
            )
        }

        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)

        try queue.read { database in
            let defColumns = Set(try database.columns(in: "obd_pid_definitions").map(\.name))
            XCTAssertTrue(defColumns.contains("originKind"))

            let record = try XCTUnwrap(
                OBDPIDDefinitionRecord.fetchOne(database, key: "s1-p12-h-1-m-tANY-yf-1-yt-1-v")
            )
            XCTAssertEqual(record.originKind, OBDPIDOriginKind.officialAdmin.rawValue)
            XCTAssertEqual(record.makeDomainDefinition()?.originKind, .officialAdmin)

            XCTAssertTrue(try database.tableExists("custom_obd_pid_definitions"))
            XCTAssertTrue(try database.tableExists("pid_discovery_snapshots"))
            XCTAssertTrue(try database.tableExists("community_pid_submission_outbox"))
            XCTAssertTrue(try database.tableExists("pid_reliability_cache"))

            let customIndexes = Set(try database.indexes(on: "custom_obd_pid_definitions").map(\.name))
            XCTAssertTrue(customIndexes.contains("custom_obd_pid_definitions_account_vehicle_deleted"))
            XCTAssertTrue(customIndexes.contains("custom_obd_pid_definitions_account_definition_key"))

            let outboxIndexes = Set(try database.indexes(on: "community_pid_submission_outbox").map(\.name))
            XCTAssertTrue(outboxIndexes.contains("community_pid_submission_outbox_account_custom_status"))
            XCTAssertTrue(outboxIndexes.contains("community_pid_submission_outbox_account_status_updated"))

            let cacheIndexes = Set(try database.indexes(on: "pid_reliability_cache").map(\.name))
            XCTAssertTrue(cacheIndexes.contains("pid_reliability_cache_account_model_expires"))
            XCTAssertTrue(cacheIndexes.contains("pid_reliability_cache_account_definition"))
        }
    }

    /// `obd_pid_definitions.originKind` のSQL CHECKと `OBDPIDDefinitionRecord` のNS-3組合せ強制を検証します。
    ///
    /// 責務: DB上で許可値以外を弾き、Swift復号境界で不正 `masterSource` × `originKind` 組合せを拒否することを確認します。
    func testOriginKindCheckAndNS3MasterSourceOriginValidation() throws {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)

        try queue.write { database in
            try insertMasterRow(database, key: "k-comm", masterSource: "cloudkitPublic", originKind: "communityApproved")
            XCTAssertThrowsError(
                try insertMasterRow(database, key: "k-local", masterSource: "bundled", originKind: "localCustom")
            )
            XCTAssertThrowsError(
                try insertMasterRow(database, key: "k-bad", masterSource: "bundled", originKind: "unknown")
            )
        }

        let validBundled = makeMasterRecord(masterSource: .bundled, originKind: "officialAdmin")
        let validCloudOfficial = makeMasterRecord(masterSource: .cloudkitPublic, originKind: "officialAdmin")
        let validCloudCommunity = makeMasterRecord(masterSource: .cloudkitPublic, originKind: "communityApproved")
        XCTAssertEqual(validBundled.makeDomainDefinition()?.originKind, .officialAdmin)
        XCTAssertEqual(validCloudOfficial.makeDomainDefinition()?.originKind, .officialAdmin)
        XCTAssertEqual(validCloudCommunity.makeDomainDefinition()?.originKind, .communityApproved)

        let invalidCombinations = [
            makeMasterRecord(masterSource: .bundled, originKind: "communityApproved"),
            makeMasterRecord(masterSource: .bundled, originKind: "localCustom"),
            makeMasterRecord(masterSource: .cloudkitPublic, originKind: "localCustom"),
            makeMasterRecord(masterSource: .cloudkitPublic, originKind: "unexpected")
        ]
        for (index, record) in invalidCombinations.enumerated() {
            XCTAssertNil(record.makeDomainDefinition(), "NS-3 index \(index) must be rejected")
        }
    }

    /// `custom_obd_pid_definitions` のC-4 PID範囲、`header`/`vehicleModelCode` 対整合、および値域CHECKを検証します。
    ///
    /// 責務: 許可される境界値の登録成功と、各CHECK制約違反のSQL拒否を確認します。
    func testCustomOBDPIDDefinitionsCheckConstraints() throws {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)
        let now = Date(timeIntervalSince1970: 1_000)

        try queue.write { database in
            try insertCustomRow(database, id: "ok-s1", service: 1, pid: 255, at: now)
            try insertCustomRow(database, id: "ok-s21", service: 33, pid: 255, header: 0x7A2, modelCode: "ZD8", at: now)
            try insertCustomRow(
                database,
                id: "ok-s22",
                service: 34,
                pid: 65_535,
                header: 0x7FF,
                modelCode: "ZD8",
                minVal: 10,
                maxVal: 10,
                at: now
            )

            XCTAssertThrowsError(try insertCustomRow(database, id: "bad-s1", service: 1, pid: 256, at: now))
            XCTAssertThrowsError(try insertCustomRow(database, id: "bad-s21", service: 33, pid: 256, at: now))
            XCTAssertThrowsError(try insertCustomRow(database, id: "bad-s22", service: 34, pid: 65_536, at: now))
            XCTAssertThrowsError(try insertCustomRow(database, id: "bad-svc", service: 9, pid: 1, at: now))
            XCTAssertThrowsError(try insertCustomRow(database, id: "bad-hdr-only", header: 0x7A2, modelCode: nil, at: now))
            XCTAssertThrowsError(try insertCustomRow(database, id: "bad-mdl-only", header: nil, modelCode: "ZD8", at: now))
            XCTAssertThrowsError(try insertCustomRow(database, id: "bad-hdr-max", header: 2048, modelCode: "ZD8", at: now))
            XCTAssertThrowsError(
                try insertCustomRow(database, id: "bad-hdr-key", header: 0x7A2, headerKey: -1, modelCode: "ZD8", at: now)
            )
            XCTAssertThrowsError(try insertCustomRow(database, id: "bad-min-only", minVal: 0, maxVal: nil, at: now))
            XCTAssertThrowsError(try insertCustomRow(database, id: "bad-minmax", minVal: 100, maxVal: 50, at: now))
            XCTAssertThrowsError(try insertCustomRow(database, id: "bad-origin", originKind: "officialAdmin", at: now))
        }
    }

    /// `custom_obd_pid_definitions` の数式対整合、年式順序、文字数上限CHECKを検証します。
    ///
    /// 責務: `requiredByteCount`/`formula`、年式上下限、表示名・メモ・単位の長さ制約違反が拒否されることを確認します。
    func testCustomOBDPIDDefinitionsFormulaYearAndLengthCheckConstraints() throws {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)
        let now = Date(timeIntervalSince1970: 1_100)

        try queue.write { database in
            try insertCustomRow(database, id: "ok-no-formula", byteCount: nil, formula: nil, at: now)
            XCTAssertThrowsError(try insertCustomRow(database, id: "bad-bytes-only", byteCount: 2, formula: nil, at: now))
            XCTAssertThrowsError(try insertCustomRow(database, id: "bad-formula-only", byteCount: nil, formula: "A", at: now))
            XCTAssertThrowsError(try insertCustomRow(database, id: "bad-empty-formula", byteCount: 1, formula: "", at: now))
            XCTAssertThrowsError(try insertCustomRow(database, id: "bad-bytes-0", byteCount: 0, formula: "A", at: now))
            XCTAssertThrowsError(try insertCustomRow(database, id: "bad-bytes-9", byteCount: 9, formula: "A", at: now))
            XCTAssertThrowsError(try insertCustomRow(database, id: "bad-year", yearFrom: 2025, yearTo: 2024, at: now))
            XCTAssertThrowsError(try insertCustomRow(database, id: "bad-name-empty", displayName: "", at: now))
            XCTAssertThrowsError(
                try insertCustomRow(database, id: "bad-name-long", displayName: String(repeating: "a", count: 65), at: now)
            )
            XCTAssertThrowsError(
                try insertCustomRow(database, id: "bad-notes-long", notes: String(repeating: "n", count: 281), at: now)
            )
            XCTAssertThrowsError(
                try insertCustomRow(database, id: "bad-unit-long", unit: String(repeating: "u", count: 33), at: now)
            )
        }
    }

    /// `pid_discovery_snapshots` の `accountIdentifier` 含む複合主キー分離とC-4 CHECK制約を検証します。
    ///
    /// 責務: 同一車両・PIDでもアカウント別行が衝突せず、同一アカウント重複および範囲外PIDが拒否されることを確認します。
    func testPIDDiscoverySnapshotsAccountPKIsolationAndCheckConstraints() throws {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)
        let now = Date(timeIntervalSince1970: 2_000)

        try queue.write { database in
            let pkColumns = try database.primaryKey("pid_discovery_snapshots").columns
            XCTAssertEqual(pkColumns, ["accountIdentifier", "vehicleID", "service", "pid", "headerKey", "responseHeaderKey"])

            try insertSnapshotRow(database, account: "acc-a", service: 1, pid: 255, at: now)
            try insertSnapshotRow(database, account: "acc-b", service: 1, pid: 255, at: now)
            try insertSnapshotRow(database, account: "acc-a", service: 33, pid: 255, header: 0x7A2, at: now)
            try insertSnapshotRow(database, account: "acc-a", service: 34, pid: 65_535, header: 0x7B0, at: now)

            XCTAssertThrowsError(try insertSnapshotRow(database, account: "acc-a", service: 1, pid: 255, at: now))
            XCTAssertThrowsError(try insertSnapshotRow(database, account: "acc-a", service: 1, pid: 256, at: now))
            XCTAssertThrowsError(try insertSnapshotRow(database, account: "acc-a", service: 33, pid: 256, at: now))
            XCTAssertThrowsError(try insertSnapshotRow(database, account: "acc-a", service: 34, pid: 65_536, at: now))
            XCTAssertThrowsError(try insertSnapshotRow(database, account: "acc-a", service: 1, pid: 12, header: 2048, at: now))
            XCTAssertThrowsError(try insertSnapshotRow(database, account: "acc-a", service: 1, pid: 12, distinctCount: -1, at: now))
        }
    }

    /// `community_pid_submission_outbox` と `pid_reliability_cache` のCHECK制約を検証します。
    ///
    /// 責務: `submission` 時 `customPIDID` 必須、`report` 時 `NULL` 許容、および両表の列挙・数値CHECKを確認します。
    func testOutboxAndReliabilityCacheCheckConstraints() throws {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)
        let now = Date(timeIntervalSince1970: 3_000)

        try queue.write { database in
            try insertOutboxRow(database, id: "out-sub", kind: "submission", customPIDID: "pid-1", status: "queued", retry: 0, at: now)
            try insertOutboxRow(database, id: "out-rep", kind: "report", customPIDID: nil, status: "sent", retry: 1, at: now)

            XCTAssertThrowsError(
                try insertOutboxRow(database, id: "bad-sub-null", kind: "submission", customPIDID: nil, status: "queued", retry: 0, at: now)
            )
            XCTAssertThrowsError(
                try insertOutboxRow(database, id: "bad-sub-empty", kind: "submission", customPIDID: "", status: "queued", retry: 0, at: now)
            )
            XCTAssertThrowsError(
                try insertOutboxRow(database, id: "bad-kind", kind: "other", customPIDID: "pid-1", status: "queued", retry: 0, at: now)
            )
            XCTAssertThrowsError(
                try insertOutboxRow(database, id: "bad-status", kind: "report", customPIDID: nil, status: "done", retry: 0, at: now)
            )
            XCTAssertThrowsError(
                try insertOutboxRow(database, id: "bad-retry", kind: "report", customPIDID: nil, status: "queued", retry: -1, at: now)
            )

            try insertCacheRow(database, recordName: "csub-1", account: "acc-a", kind: "submission", at: now)
            try insertCacheRow(database, recordName: "prep-1", account: "acc-a", kind: "report", at: now)
            XCTAssertThrowsError(try insertCacheRow(database, recordName: "", account: "acc-a", kind: "report", at: now))
            XCTAssertThrowsError(try insertCacheRow(database, recordName: "prep-2", account: "", kind: "report", at: now))
            XCTAssertThrowsError(try insertCacheRow(database, recordName: "prep-3", account: "acc-a", kind: "other", at: now))
        }
    }

    /// `obd_pid_definitions` へ制約検証用の1行を直接挿入します。
    ///
    /// 責務: `masterSource` と `originKind` のDB CHECKを検証するテスト行を挿入します。
    private func insertMasterRow(
        _ database: Database,
        key: String,
        masterSource: String,
        originKind: String
    ) throws {
        try database.execute(
            sql: """
                INSERT INTO obd_pid_definitions
                    (definitionKey, service, pid, nameKey, requiredByteCount, formula, unit,
                     minimumValue, maximumValue, masterSource, originKind, sourceURI, revision,
                     summaryKey, highValueKey, lowValueKey, correlationKey)
                VALUES (?, 1, 13, 'obd.pid.01.0D.name', 1, 'A', 'km/h',
                        0, 255, ?, ?, 'https://example.com/obd', 1, 's', 'h', 'l', 'c')
                """,
            arguments: [key, masterSource, originKind]
        )
    }

    /// NS-3組合せ検証用の `OBDPIDDefinitionRecord` を生成します。
    ///
    /// 責務: `masterSource` と `originKind` だけを変えた検証用レコードを返します。
    private func makeMasterRecord(
        masterSource: OBDPIDMasterSource,
        originKind: String
    ) -> OBDPIDDefinitionRecord {
        OBDPIDDefinitionRecord(
            service: 0x22,
            pid: 0x1029,
            header: 0x7B0,
            vehicleModelCode: "ZD8",
            nameKey: "obd.pid.zd8.22.1029.name",
            requiredByteCount: 2,
            formula: "s16(A, B)",
            unit: "°",
            minimumValue: -720,
            maximumValue: 720,
            masterSource: masterSource.rawValue,
            sourceURI: "https://example.com/zd8",
            revision: 1,
            originKind: originKind
        )
    }

    /// `custom_obd_pid_definitions` へ境界・異常値検証用の1行を直接挿入します。
    ///
    /// 責務: CHECK制約検証のために任意列を差し替えた行を挿入します。
    private func insertCustomRow(
        _ database: Database,
        id: String,
        service: Int = 1,
        pid: Int = 12,
        header: Int? = nil,
        headerKey: Int? = nil,
        modelCode: String? = nil,
        displayName: String = "Oil Temp",
        notes: String = "",
        byteCount: Int? = 1,
        formula: String? = "A",
        unit: String = "C",
        minVal: Double? = 0,
        maxVal: Double? = 100,
        yearFrom: Int? = 2022,
        yearTo: Int? = 2024,
        originKind: String = "localCustom",
        at date: Date
    ) throws {
        let resolvedHeaderKey = headerKey ?? (header ?? -1)
        try database.execute(
            sql: """
                INSERT INTO custom_obd_pid_definitions (
                    id, accountIdentifier, definitionKey, service, pid, header, headerKey,
                    vehicleModelCode, modelYearFrom, modelYearTo, displayName, notes,
                    requiredByteCount, formula, unit, minimumValue, maximumValue,
                    originKind, sampleHexPayload, updatedAt
                ) VALUES (?, 'acc-a', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
            arguments: [
                id, "k-\(id)", service, pid, header, resolvedHeaderKey, modelCode,
                yearFrom, yearTo, displayName, notes, byteCount, formula, unit,
                minVal, maxVal, originKind, Data([0x41, 0x0C]), date
            ]
        )
    }

    /// `pid_discovery_snapshots` へPK分離・CHECK検証用の1行を直接挿入します。
    ///
    /// 責務: アカウントやPID・ヘッダー境界を変えたスナップショット行を挿入します。
    private func insertSnapshotRow(
        _ database: Database,
        account: String,
        service: Int,
        pid: Int,
        header: Int? = nil,
        distinctCount: Int = 3,
        at date: Date
    ) throws {
        let headerKey = header ?? -1
        try database.execute(
            sql: """
                INSERT INTO pid_discovery_snapshots (
                    accountIdentifier, vehicleID, service, pid, header, headerKey,
                    distinctValueCount, changeCount, sampleCount, latestHexPayload, lastObservedAt
                ) VALUES (?, 'veh-1', ?, ?, ?, ?, ?, 2, 5, ?, ?)
                """,
            arguments: [account, service, pid, header, headerKey, distinctCount, Data([0x01]), date]
        )
    }

    /// `community_pid_submission_outbox` へCHECK検証用の1行を直接挿入します。
    ///
    /// 責務: 種別・状態・`customPIDID` 契約の検証用アウトボックス行を挿入します。
    private func insertOutboxRow(
        _ database: Database,
        id: String,
        kind: String,
        customPIDID: String?,
        status: String,
        retry: Int,
        at date: Date
    ) throws {
        try database.execute(
            sql: """
                INSERT INTO community_pid_submission_outbox (
                    id, accountIdentifier, customPIDID, kind, submissionDigest, recordName,
                    payloadData, status, retryCount, createdAt, updatedAt
                ) VALUES (?, 'acc-a', ?, ?, 'digest-1', ?, ?, ?, ?, ?, ?)
                """,
            arguments: [id, customPIDID, kind, "rec-\(id)", Data([0x01]), status, retry, date, date]
        )
    }

    /// `pid_reliability_cache` へCHECK検証用の1行を直接挿入します。
    ///
    /// 責務: キャッシュ表の種別・必須列CHECKの検証行を挿入します。
    private func insertCacheRow(
        _ database: Database,
        recordName: String,
        account: String,
        kind: String,
        at date: Date
    ) throws {
        try database.execute(
            sql: """
                INSERT INTO pid_reliability_cache (
                    recordName, accountIdentifier, recordKind, vehicleModelCode,
                    definitionKey, payloadData, fetchedAt, expiresAt
                ) VALUES (?, ?, ?, 'ZD8', 'def-1', ?, ?, ?)
                """,
            arguments: [recordName, account, kind, Data([0x7B, 0x7D]), date, date.addingTimeInterval(3600)]
        )
    }
}
