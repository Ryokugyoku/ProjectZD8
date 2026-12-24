import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 実 `v1` スキーマ DB から `release_v2_extended_pid_and_public_master` への非破壊移行と不変トリガ維持を検証します。
@MainActor
final class ExtendedPIDDatabaseMigrationTests: XCTestCase {
    /// 実 `v1` スキーマ（標準・旧ZD8定義・Capability・Raw・封印済みAcquisition証拠）からの移行が全件保全しトリガも守ることを検証します。
    ///
    /// 責務: 移行前データの完全保全、`definitionKey` のDomain一致、`ZD8OBDPIDSeed` 上書き廃止、`PRAGMA foreign_key_check` 0件、不変トリガ維持を確認します。
    func testMigratesRealV1SchemaPreservingDataTriggersAndDeprecatingLegacyZD8() throws {
        let queue = try DatabaseQueue()
        let migrator = ProjectZD8DatabaseMigrator.migrator
        try migrator.migrate(queue, upTo: "release_v1_add_connection_session_driving_kpi")

        let sessionID = ConnectionSessionID()
        let vehicleID = VehicleID()
        try seedV1Database(queue, sessionID: sessionID, vehicleID: vehicleID)

        try migrator.migrate(queue)

        try verifyMigratedV1Data(queue, sessionID: sessionID, vehicleID: vehicleID)
        try verifyLegacyZD8DeprecationWithoutDuplicates(queue)
        try verifySealedAcquisitionTriggersRemainActive(queue, sessionID: sessionID)
        try verifyRawCascadeDeletesRequestEvidence(queue, sessionID: sessionID)
    }

    /// 移行後のDBで16bit DIDと送信ヘッダーを持つ拡張PIDのRawおよび取得証拠を保存・復元できることを検証します。
    ///
    /// 責務: 同一DID・異ヘッダー（`7A2` vs `7A3`）が `acquisition_pid_definitions` と `ordered_pids` で衝突せず保存されることを確認します。
    func testExtendedPIDAndHeaderPersistenceInMigratedAcquisitionAndRawTables() throws {
        let queue = try DatabaseQueue()
        let sessions = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let acquisition = try GRDBConnectionSessionAcquisitionRepository(databaseQueue: queue)
        let session = ConnectionSession(accountIdentifier: "acc", startedAt: Date(timeIntervalSince1970: 100))
        try sessions.save(session)

        let reqA = OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7A2)
        let reqB = OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7A3)
        let manifest = try makeManifest(sessionID: session.id, requests: [reqA, reqB])
        try acquisition.saveStartOnce(manifest: manifest, startedAt: Date(timeIntervalSince1970: 101), for: session.id)

        let restored = try acquisition.manifest(for: session.id)
        XCTAssertEqual(restored.orderedRequestedPIDs?.requests, [reqA, reqB])
        XCTAssertEqual(restored.pidDefinitions.map(\.request), [reqA, reqB])

        let appender = GRDBConnectionSessionRawLogAppender()
        try queue.write { db in
            _ = try appender.appendNextSequence(
                OBDRawResponseObservation(
                    observedAt: Date(timeIntervalSince1970: 102),
                    batchElapsedNanoseconds: 10,
                    request: reqA,
                    payload: [0x01, 0x02]
                ),
                to: session.id,
                in: db
            )
        }
        let persistedSession = try XCTUnwrap(sessions.sessions(for: "acc").first)
        XCTAssertTrue(persistedSession.requiresExtendedPIDFormat)
        let entries = try sessions.entries(for: session.id)
        XCTAssertEqual(entries.first?.request, reqA)
    }

    private func seedV1Database(_ queue: DatabaseQueue, sessionID: ConnectionSessionID, vehicleID: VehicleID) throws {
        let sessionKey = sessionID.rawValue.uuidString.lowercased()
        let vehicleKey = vehicleID.rawValue.uuidString.lowercased()
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO obd_pid_definitions (
                        service, pid, nameKey, requiredByteCount, formula, unit,
                        minimumValue, maximumValue, sourceURI, revision,
                        summaryKey, highValueKey, lowValueKey, correlationKey, header, vehicleModelCode
                    ) VALUES
                        (1, 12, 'obd.pid.01.0C.name', 2, '(A*256+B)/4', 'rpm', 0, 16383.75, 's', 1, 's', 'h', 'l', 'c', NULL, NULL),
                        (33, 2, 'obd.pid.zd8.21.02.name', 4, '(A*16777216+B*65536+C*256+D)/10', 'km', 0, 429496729.5, 's', 1, 's', 'h', 'l', 'c', 2016, 'ZD8'),
                        (33, 23, 'obd.pid.zd8.21.17.name', 1, 'A-58', '°C', -58, 197, 's', 1, 's', 'h', 'l', 'c', 2017, 'ZD8')
                    """
            )
            try db.execute(
                sql: """
                    INSERT INTO vehicle_pid_capabilities (vehicleID, service, pid, isCollectionEnabled, discoveredAt)
                    VALUES (?, 1, 12, 1, ?)
                    """,
                arguments: [vehicleKey, Date(timeIntervalSince1970: 50)]
            )
            try db.execute(
                sql: """
                    INSERT INTO connection_sessions (id, accountIdentifier, startedAt)
                    VALUES (?, 'acc', ?)
                    """,
                arguments: [sessionKey, Date(timeIntervalSince1970: 100)]
            )
            try db.execute(
                sql: """
                    INSERT INTO connection_session_raw_logs (
                        sessionID, sequence, observedAt, batchElapsedNanoseconds, service, pid, payload
                    ) VALUES (?, 0, ?, 100, 1, 12, X'1AF8')
                    """,
                arguments: [sessionKey, Date(timeIntervalSince1970: 101)]
            )
            try seedV1SealedAcquisition(db, sessionKey: sessionKey)
        }
    }

    private func seedV1SealedAcquisition(_ db: Database, sessionKey: String) throws {
        try db.execute(
            sql: """
                INSERT INTO connection_session_acquisition_manifests (
                    sessionID, manifestVersion, applicationMarketingVersion, applicationBuildVersion,
                    schemaContractVersion, pollingPolicyVersion, acquisitionPlatform,
                    modelInputManifestVersion, isSealed
                ) VALUES (?, 1, '1.0', '1', 1, 2, 'macOS', 1, 0)
                """,
            arguments: [sessionKey]
        )
        try db.execute(
            sql: """
                INSERT INTO connection_session_acquisition_pid_definitions (
                    sessionID, service, pid, capabilitySupport, isCollectionEnabled,
                    definitionRevision, requiredByteCount, formulaCanonicalizationVersion,
                    formulaExpression, unit, validityRangeKind, minimumValue, maximumValue
                ) VALUES (?, 1, 12, 'supported', 1, 1, 2, 1, 'A', 'rpm', 'notDeclared', NULL, NULL)
                """,
            arguments: [sessionKey]
        )
        try db.execute(
            sql: """
                INSERT INTO connection_session_acquisition_ordered_pids (sessionID, ordinal, service, pid)
                VALUES (?, 0, 1, 12)
                """,
            arguments: [sessionKey]
        )
        try db.execute(
            sql: """
                INSERT INTO connection_session_acquisition_raw_boundaries (
                    sessionID, eventKind, occurredAtMicroseconds, endReason
                ) VALUES (?, 'started', 100, NULL)
                """,
            arguments: [sessionKey]
        )
        try db.execute(
            sql: """
                UPDATE connection_session_acquisition_manifests SET isSealed = 1 WHERE sessionID = ?
                """,
            arguments: [sessionKey]
        )
        try db.execute(
            sql: """
                INSERT INTO connection_session_acquisition_batches (
                    sessionID, batchOrdinal, generation, policyTick, selectionEvaluationComplete,
                    startedAtMicroseconds, completionState, completedAtMicroseconds, failureCode, isSealed
                ) VALUES (?, 0, 1, 0, 1, 100, 'completed', 200, NULL, 1)
                """,
            arguments: [sessionKey]
        )
        try db.execute(
            sql: """
                INSERT INTO connection_session_acquisition_pid_requests (
                    sessionID, batchOrdinal, requestOrdinal, manifestPIDOrdinal,
                    dispatchState, transportOutcome, valueOutcome, rawSequence,
                    elapsedNanoseconds, reasonCode, isSealed
                ) VALUES (?, 0, 0, 0, 'terminal', 'responded', 'decodedValid', 0, 50, NULL, 1)
                """,
            arguments: [sessionKey]
        )
    }

    private func verifyMigratedV1Data(
        _ queue: DatabaseQueue,
        sessionID: ConnectionSessionID,
        vehicleID: VehicleID
    ) throws {
        try queue.read { db in
            XCTAssertTrue(try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
            XCTAssertEqual(try String.fetchOne(db, sql: "PRAGMA integrity_check"), "ok")
        }
        let defRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
        let migratedLegacy = try XCTUnwrap(defRepo.definition(service: 0x21, pid: 0x02, header: 0x7E0))
        XCTAssertEqual(migratedLegacy.definitionKey, "s33-p2-h2016-mZD8-tANY-yf-1-yt-1-v")
        XCTAssertFalse(migratedLegacy.isDeprecated)

        let capRepo = try GRDBVehiclePIDCapabilityRepository(databaseQueue: queue)
        let caps = try capRepo.capabilities(for: vehicleID)
        XCTAssertEqual(caps.map(\.id.request), [OBDPIDRequest(service: 0x01, pid: 0x0C)])

        let sessRepo = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let session = try XCTUnwrap(sessRepo.sessions(for: "acc").first { $0.id == sessionID })
        XCTAssertFalse(session.requiresExtendedPIDFormat)
        XCTAssertEqual(try sessRepo.entries(for: sessionID).count, 1)
    }

    private func verifyLegacyZD8DeprecationWithoutDuplicates(_ queue: DatabaseQueue) throws {
        let defRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
        try ZD8OBDPIDSeed.install(into: defRepo)
        for (pid, header) in [(UInt16(0x02), UInt16(0x7E0)), (UInt16(0x17), UInt16(0x7E1))] {
            let matching = try defRepo.definitions().filter {
                $0.service == 0x21 && $0.pid == pid && $0.header == header
            }
            XCTAssertEqual(matching.count, 1)
            XCTAssertTrue(matching[0].isDeprecated)
            XCTAssertEqual(matching[0].revision, 2)
        }
    }

    private func verifySealedAcquisitionTriggersRemainActive(
        _ queue: DatabaseQueue,
        sessionID: ConnectionSessionID
    ) throws {
        let key = sessionID.rawValue.uuidString.lowercased()
        try queue.write { db in
            XCTAssertThrowsError(
                try db.execute(
                    sql: "UPDATE connection_session_acquisition_manifests SET pollingPolicyVersion = 3 WHERE sessionID = ?",
                    arguments: [key]
                )
            )
            XCTAssertThrowsError(
                try db.execute(
                    sql: "UPDATE connection_session_acquisition_pid_definitions SET unit = 'deg' WHERE sessionID = ?",
                    arguments: [key]
                )
            )
            XCTAssertThrowsError(
                try db.execute(
                    sql: "UPDATE connection_session_acquisition_ordered_pids SET ordinal = 1 WHERE sessionID = ?",
                    arguments: [key]
                )
            )
            XCTAssertThrowsError(
                try db.execute(
                    sql: "UPDATE connection_session_acquisition_batches SET completedAtMicroseconds = 999 WHERE sessionID = ?",
                    arguments: [key]
                )
            )
            XCTAssertThrowsError(
                try db.execute(
                    sql: "UPDATE connection_session_acquisition_pid_requests SET elapsedNanoseconds = 99 WHERE sessionID = ?",
                    arguments: [key]
                )
            )
        }
    }

    private func verifyRawCascadeDeletesRequestEvidence(_ queue: DatabaseQueue, sessionID: ConnectionSessionID) throws {
        let key = sessionID.rawValue.uuidString.lowercased()
        try queue.write { db in
            try db.execute(sql: "DELETE FROM connection_session_raw_logs WHERE sessionID = ?", arguments: [key])
            let requestCount = try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM connection_session_acquisition_pid_requests WHERE sessionID = ?",
                arguments: [key]
            )
            XCTAssertEqual(requestCount, 0)
        }
    }

    private func makeManifest(
        sessionID: ConnectionSessionID,
        requests: [OBDPIDRequest]
    ) throws -> ConnectionSessionAcquisitionManifest {
        let definitions = try requests.map { req in
            try AcquisitionPIDDefinitionSnapshot(
                request: req,
                capabilitySupport: .supported,
                isCollectionEnabled: true,
                definitionRevision: 2,
                requiredByteCount: 2,
                definitionIdentity: AcquisitionPIDDefinitionIdentity(canonicalizationVersion: 1, expression: "s16(A, B)"),
                unit: "deg",
                validityRange: .notDeclared
            )
        }
        return try ConnectionSessionAcquisitionManifest(
            manifestVersion: 1,
            applicationVersion: AcquisitionApplicationVersion(marketingVersion: "1.0", buildVersion: "1"),
            schemaContractVersion: 1,
            pollingPolicyVersion: 3,
            orderedRequestedPIDs: try OrderedAcquisitionPIDSet(requests: requests),
            pidDefinitions: definitions,
            acquisitionPlatform: .macOS,
            modelInputManifestVersion: 1
        )
    }
}
