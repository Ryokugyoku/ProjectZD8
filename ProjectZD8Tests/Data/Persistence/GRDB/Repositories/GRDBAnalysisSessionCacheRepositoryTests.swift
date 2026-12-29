import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `GRDBAnalysisSessionCacheRepository`・`AnalysisSessionCacheCodec`・`UnavailableAnalysisSessionCacheRepository` を検証します。
@MainActor
final class GRDBAnalysisSessionCacheRepositoryTests: XCTestCase {
    /// テスト用サブ秒日時と非有限値検証に用いる `Codable` サンプルです。
    private struct TimedPayload: Codable, Equatable {
        let timestamp: Date
        let value: Double
    }

    /// 全体解析ハブキャッシュの保存・取得・上書き更新・アカウント分離・親セッション検証を確認します。
    ///
    /// 責務: 正常往復に加え、親不在（`.invalidState`）および別アカウント所有（`.integrityConflict`）拒否を検証します。
    func testWorkspaceUpsertAndLoadPreservesDataAndIsolatesAccounts() async throws {
        var currentSeconds: TimeInterval = 1_700_000_000
        let env = try makeEnvironment(now: { Date(timeIntervalSince1970: currentSeconds) })
        let sessionA = try seedSessions(count: 1, account: "account-a", in: env.queue)[0]
        let sessionB = try seedSessions(count: 1, account: "account-b", in: env.queue)[0]
        let missingSession = ConnectionSessionID()

        let initial = AnalysisWorkspaceCachePayload(
            sessionID: sessionA,
            fingerprintJSON: "{\"v\":1}",
            payloadData: Data("initial-payload".utf8)
        )
        try await env.repository.upsertWorkspaceSessions([initial], accountIdentifier: "account-a", schemaVersion: 1)

        let updated = AnalysisWorkspaceCachePayload(
            sessionID: sessionA,
            fingerprintJSON: "{\"v\":2}",
            payloadData: Data("updated-payload".utf8)
        )
        try await env.repository.upsertWorkspaceSessions([updated], accountIdentifier: "account-a", schemaVersion: 1)
        let initialAccessed = try await env.queue.read { database in
            try Int64.fetchOne(
                database,
                sql: "SELECT lastAccessedAtMicroseconds FROM analysis_workspace_session_caches WHERE sessionID = ?",
                arguments: [sessionA.rawValue.uuidString.lowercased()]
            )
        }

        currentSeconds += 90
        let loadedA = try await env.repository.loadWorkspaceSessions(
            for: [sessionA, sessionB],
            accountIdentifier: "account-a",
            schemaVersion: 1
        )
        XCTAssertEqual(loadedA, [sessionA: updated])
        let updatedAccessed = try await env.queue.read { database in
            try Int64.fetchOne(
                database,
                sql: "SELECT lastAccessedAtMicroseconds FROM analysis_workspace_session_caches WHERE sessionID = ?",
                arguments: [sessionA.rawValue.uuidString.lowercased()]
            )
        }
        XCTAssertEqual(updatedAccessed, try XCTUnwrap(initialAccessed) + 90_000_000)

        let loadedB = try await env.repository.loadWorkspaceSessions(
            for: [sessionA],
            accountIdentifier: "account-b",
            schemaVersion: 1
        )
        XCTAssertTrue(loadedB.isEmpty)

        await assertThrowsRepositoryError(.invalidState) {
            try await env.repository.upsertWorkspaceSessions(
                [AnalysisWorkspaceCachePayload(sessionID: missingSession, fingerprintJSON: "{}", payloadData: Data([1]))],
                accountIdentifier: "account-a",
                schemaVersion: 1
            )
        }
        await assertThrowsRepositoryError(.integrityConflict) {
            try await env.repository.upsertWorkspaceSessions(
                [AnalysisWorkspaceCachePayload(sessionID: sessionB, fingerprintJSON: "{}", payloadData: Data([1]))],
                accountIdentifier: "account-a",
                schemaVersion: 1
            )
        }
    }

    /// 400件チャンク境界を超える850件の全体解析ハブキャッシュを一括保存・読込・削除できることを確認します。
    ///
    /// 責務: SQLite バインド変数上限を回避するチャンク分割が400件超でも全件一致することを検証します。
    func testWorkspaceLoadAndDeleteHandleMoreThan400SessionsInChunks() async throws {
        let env = try makeEnvironment()
        let sessionIDs = try seedSessions(count: 850, account: "account-a", in: env.queue)
        let entries = sessionIDs.enumerated().map { index, sessionID in
            AnalysisWorkspaceCachePayload(
                sessionID: sessionID,
                fingerprintJSON: "{\"index\":\(index)}",
                payloadData: Data("payload-\(index)".utf8)
            )
        }
        try await env.repository.upsertWorkspaceSessions(entries, accountIdentifier: "account-a", schemaVersion: 1)

        let loaded = try await env.repository.loadWorkspaceSessions(
            for: sessionIDs,
            accountIdentifier: "account-a",
            schemaVersion: 1
        )
        XCTAssertEqual(loaded.count, 850)
        for entry in entries {
            XCTAssertEqual(loaded[entry.sessionID], entry)
        }

        try await env.repository.deleteCaches(for: sessionIDs, accountIdentifier: "account-a")
        let afterDelete = try await env.repository.loadWorkspaceSessions(
            for: sessionIDs,
            accountIdentifier: "account-a",
            schemaVersion: 1
        )
        XCTAssertTrue(afterDelete.isEmpty)
    }

    /// 破損BLOBおよび `schemaVersion` 不一致行が読取時に2段階削除され有効行のみ返ることを確認します。
    ///
    /// 責務: 例外を送出せず破損・旧版キャッシュ行を破棄して通常デコードへフォールバックできることを検証します。
    func testWorkspaceLoadDiscardsCorruptedAndMismatchedSchemaRows() async throws {
        let env = try makeEnvironment()
        let ids = try seedSessions(count: 3, account: "account-a", in: env.queue)
        let validID = ids[0]
        let corruptID = ids[1]
        let oldSchemaID = ids[2]

        let validEntry = AnalysisWorkspaceCachePayload(
            sessionID: validID,
            fingerprintJSON: "{\"ok\":true}",
            payloadData: Data("valid-data".utf8)
        )
        try await env.repository.upsertWorkspaceSessions(
            [
                validEntry,
                AnalysisWorkspaceCachePayload(sessionID: corruptID, fingerprintJSON: "{\"bad\":true}", payloadData: Data("x".utf8)),
                AnalysisWorkspaceCachePayload(sessionID: oldSchemaID, fingerprintJSON: "{\"old\":true}", payloadData: Data("y".utf8))
            ],
            accountIdentifier: "account-a",
            schemaVersion: 2
        )
        try await env.queue.write { database in
            try database.execute(
                sql: "UPDATE analysis_workspace_session_caches SET payloadBLOB = ? WHERE sessionID = ?",
                arguments: [Data([0xFF, 0x00, 0x12]), corruptID.rawValue.uuidString.lowercased()]
            )
            try database.execute(
                sql: "UPDATE analysis_workspace_session_caches SET schemaVersion = 1 WHERE sessionID = ?",
                arguments: [oldSchemaID.rawValue.uuidString.lowercased()]
            )
        }

        let loaded = try await env.repository.loadWorkspaceSessions(for: ids, accountIdentifier: "account-a", schemaVersion: 2)
        XCTAssertEqual(loaded, [validID: validEntry])

        let remainingKeys = try await env.queue.read { database in
            try String.fetchAll(database, sql: "SELECT sessionID FROM analysis_workspace_session_caches")
        }
        XCTAssertEqual(remainingKeys, [validID.rawValue.uuidString.lowercased()])
    }

    /// 単一セッションキャッシュの保存・LZFSE圧縮サイズ一致・アクセス時刻更新を確認します。
    ///
    /// 責務: `byteSize == payloadBLOB.count` および読込時の `lastAccessedAtMicroseconds` 更新を検証します。
    func testSingleSessionSaveAndLoadUpdateAccessTime() async throws {
        var currentSeconds: TimeInterval = 1_700_000_000
        let env = try makeEnvironment(now: { Date(timeIntervalSince1970: currentSeconds) })
        let sessionA = try seedSessions(count: 1, account: "account-a", in: env.queue)[0]
        let rawPayload = Data(repeating: 0x41, count: 4096)

        try await env.repository.saveSingleSessionAnalysis(
            rawPayload, sessionID: sessionA, accountIdentifier: "account-a",
            schemaVersion: 1, cacheKeyDigest: "digest-1"
        )
        let storedMeta = try await env.queue.read { database in
            try Row.fetchOne(
                database,
                sql: """
                    SELECT payloadBLOB, byteSize, lastAccessedAtMicroseconds
                    FROM session_log_analysis_caches WHERE sessionID = ?
                    """,
                arguments: [sessionA.rawValue.uuidString.lowercased()]
            )
        }
        let blob: Data = try XCTUnwrap(storedMeta?["payloadBLOB"])
        let byteSize: Int = try XCTUnwrap(storedMeta?["byteSize"])
        let initialAccessed: Int64 = try XCTUnwrap(storedMeta?["lastAccessedAtMicroseconds"])
        XCTAssertEqual(byteSize, blob.count)
        XCTAssertLessThan(blob.count, rawPayload.count)

        currentSeconds += 120
        let loaded = try await env.repository.loadSingleSessionAnalysis(
            sessionID: sessionA, accountIdentifier: "account-a",
            schemaVersion: 1, expectedCacheKeyDigest: "digest-1"
        )
        XCTAssertEqual(loaded, rawPayload)
        let updatedAccessed: Int64? = try await env.queue.read { database in
            try Int64.fetchOne(
                database,
                sql: "SELECT lastAccessedAtMicroseconds FROM session_log_analysis_caches WHERE sessionID = ?",
                arguments: [sessionA.rawValue.uuidString.lowercased()]
            )
        }
        XCTAssertEqual(updatedAccessed, initialAccessed + 120_000_000)
    }

    /// 単一セッションキャッシュのダイジェスト不一致・破損BLOB破棄と別アカウント拒否を確認します。
    ///
    /// 責務: 不一致・破損時に2段階削除で `nil` を返し、別アカウント親への書込みを拒否することを検証します。
    func testSingleSessionDiscardsInvalidsAndRejectsForeignParent() async throws {
        let env = try makeEnvironment()
        let sessionA = try seedSessions(count: 1, account: "account-a", in: env.queue)[0]
        let sessionB = try seedSessions(count: 1, account: "account-b", in: env.queue)[0]
        let rawPayload = Data("single-session-payload".utf8)

        try await env.repository.saveSingleSessionAnalysis(
            rawPayload, sessionID: sessionA, accountIdentifier: "account-a",
            schemaVersion: 1, cacheKeyDigest: "digest-1"
        )
        let mismatched = try await env.repository.loadSingleSessionAnalysis(
            sessionID: sessionA, accountIdentifier: "account-a",
            schemaVersion: 1, expectedCacheKeyDigest: "digest-2"
        )
        XCTAssertNil(mismatched)
        let countAfterMismatch = try await env.queue.read {
            try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM session_log_analysis_caches")
        }
        XCTAssertEqual(countAfterMismatch, 0)

        try await env.repository.saveSingleSessionAnalysis(
            rawPayload, sessionID: sessionA, accountIdentifier: "account-a",
            schemaVersion: 1, cacheKeyDigest: "digest-3"
        )
        try await env.queue.write { database in
            try database.execute(
                sql: "UPDATE session_log_analysis_caches SET payloadBLOB = ? WHERE sessionID = ?",
                arguments: [Data([0x01, 0x02]), sessionA.rawValue.uuidString.lowercased()]
            )
        }
        let corruptSingle = try await env.repository.loadSingleSessionAnalysis(
            sessionID: sessionA, accountIdentifier: "account-a",
            schemaVersion: 1, expectedCacheKeyDigest: "digest-3"
        )
        XCTAssertNil(corruptSingle)
        let countAfterCorrupt = try await env.queue.read {
            try Int.fetchOne(
                $0,
                sql: "SELECT COUNT(*) FROM session_log_analysis_caches WHERE sessionID = ?",
                arguments: [sessionA.rawValue.uuidString.lowercased()]
            )
        }
        XCTAssertEqual(countAfterCorrupt, 0)
        await assertThrowsRepositoryError(.integrityConflict) {
            try await env.repository.saveSingleSessionAnalysis(
                rawPayload, sessionID: sessionB, accountIdentifier: "account-a",
                schemaVersion: 1, cacheKeyDigest: "digest-foreign"
            )
        }
    }

    /// `deleteAllCaches` のアカウント分離と親 `connection_sessions` 削除時の `ON DELETE CASCADE` を確認します。
    ///
    /// 責務: 他アカウントのキャッシュを消さずに指定アカウントだけ消去でき、親削除で自動消去されることを検証します。
    func testDeleteAllCachesIsolatesAccountsAndParentCascadeRemovesRows() async throws {
        let env = try makeEnvironment()
        let sessionA = try seedSessions(count: 1, account: "account-a", in: env.queue)[0]
        let sessionB = try seedSessions(count: 1, account: "account-b", in: env.queue)[0]

        try await env.repository.upsertWorkspaceSessions(
            [AnalysisWorkspaceCachePayload(sessionID: sessionA, fingerprintJSON: "{}", payloadData: Data("a".utf8))],
            accountIdentifier: "account-a",
            schemaVersion: 1
        )
        try await env.repository.upsertWorkspaceSessions(
            [AnalysisWorkspaceCachePayload(sessionID: sessionB, fingerprintJSON: "{}", payloadData: Data("b".utf8))],
            accountIdentifier: "account-b",
            schemaVersion: 1
        )
        try await env.repository.saveSingleSessionAnalysis(
            Data("a".utf8), sessionID: sessionA, accountIdentifier: "account-a", schemaVersion: 1, cacheKeyDigest: "da"
        )
        try await env.repository.saveSingleSessionAnalysis(
            Data("b".utf8), sessionID: sessionB, accountIdentifier: "account-b", schemaVersion: 1, cacheKeyDigest: "db"
        )

        try await env.repository.deleteAllCaches(for: "account-a")
        let remainingWorkspaceA = try await env.repository.loadWorkspaceSessions(for: [sessionA], accountIdentifier: "account-a", schemaVersion: 1)
        XCTAssertTrue(remainingWorkspaceA.isEmpty)
        let remainingSingleA = try await env.repository.loadSingleSessionAnalysis(
            sessionID: sessionA, accountIdentifier: "account-a", schemaVersion: 1, expectedCacheKeyDigest: "da"
        )
        XCTAssertNil(remainingSingleA)
        let remainingWorkspaceB = try await env.repository.loadWorkspaceSessions(for: [sessionB], accountIdentifier: "account-b", schemaVersion: 1)
        XCTAssertEqual(remainingWorkspaceB.count, 1)
        let remainingSingleB = try await env.repository.loadSingleSessionAnalysis(
            sessionID: sessionB, accountIdentifier: "account-b", schemaVersion: 1, expectedCacheKeyDigest: "db"
        )
        XCTAssertNotNil(remainingSingleB)

        try await env.queue.write { database in
            try database.execute(sql: "DELETE FROM connection_sessions WHERE id = ?", arguments: [sessionB.rawValue.uuidString.lowercased()])
        }
        let cascadedWorkspaceB = try await env.repository.loadWorkspaceSessions(for: [sessionB], accountIdentifier: "account-b", schemaVersion: 1)
        XCTAssertTrue(cascadedWorkspaceB.isEmpty)
        let cascadedSingleB = try await env.repository.loadSingleSessionAnalysis(
            sessionID: sessionB, accountIdentifier: "account-b", schemaVersion: 1, expectedCacheKeyDigest: "db"
        )
        XCTAssertNil(cascadedSingleB)
    }

    /// `AnalysisSessionCacheCodec` のサブ秒 `Date` 保持・非有限値拒否・LZFSE異常系と `Unavailable` 実装を確認します。
    ///
    /// 責務: `.deferredToDate` による完全往復、非有限値のエラー送出、no-opフォールバックを検証します。
    func testCodecSubsecondRoundTripAndUnavailableRepositoryNoOp() async throws {
        let preciseDate = Date(timeIntervalSince1970: 1_700_000_123.456789)
        let original = TimedPayload(timestamp: preciseDate, value: 42.5)
        let compressed = try AnalysisSessionCacheCodec.encodeCompressed(original)
        let restored = try AnalysisSessionCacheCodec.decodeCompressed(TimedPayload.self, from: compressed)
        XCTAssertEqual(restored.timestamp.timeIntervalSince1970, preciseDate.timeIntervalSince1970, accuracy: 1e-6)
        XCTAssertEqual(restored, original)

        XCTAssertThrowsError(try AnalysisSessionCacheCodec.encodeJSON(TimedPayload(timestamp: preciseDate, value: .nan)))
        XCTAssertThrowsError(try AnalysisSessionCacheCodec.decompress(Data()))
        XCTAssertThrowsError(try AnalysisSessionCacheCodec.decompress(Data([0xAA, 0xBB])))

        let unavailable = UnavailableAnalysisSessionCacheRepository()
        let id = ConnectionSessionID()
        try await unavailable.upsertWorkspaceSessions(
            [AnalysisWorkspaceCachePayload(sessionID: id, fingerprintJSON: "{}", payloadData: Data([1]))],
            accountIdentifier: "account-a", schemaVersion: 1
        )
        let unavailableWorkspace = try await unavailable.loadWorkspaceSessions(for: [id], accountIdentifier: "account-a", schemaVersion: 1)
        XCTAssertTrue(unavailableWorkspace.isEmpty)
        try await unavailable.saveSingleSessionAnalysis(
            Data([1]), sessionID: id, accountIdentifier: "account-a", schemaVersion: 1, cacheKeyDigest: "k"
        )
        let unavailableSingle = try await unavailable.loadSingleSessionAnalysis(
            sessionID: id, accountIdentifier: "account-a", schemaVersion: 1, expectedCacheKeyDigest: "k"
        )
        XCTAssertNil(unavailableSingle)
        try await unavailable.deleteCaches(for: [id], accountIdentifier: "account-a")
        try await unavailable.deleteAllCaches(for: "account-a")
    }

    /// 既定30件LRU剪定・単一セッション版不一致破棄・空引数ガード・個別削除両テーブル消去を確認します。
    func testDefault30CountLRUAndGuardClausesAndSingleSessionSchemaMismatch() async throws {
        var nowSec: TimeInterval = 1_700_000_000
        let env = try makeEnvironment(now: { Date(timeIntervalSince1970: nowSec) })
        let ids = try seedSessions(count: 31, account: "account-a", in: env.queue)
        let payload = Data("entry".utf8)
        for (i, id) in ids.enumerated() {
            nowSec += 1
            try await env.repository.saveSingleSessionAnalysis(
                payload, sessionID: id, accountIdentifier: "account-a", schemaVersion: 1, cacheKeyDigest: "d-\(i)"
            )
        }
        let evicted = try await env.repository.loadSingleSessionAnalysis(
            sessionID: ids[0], accountIdentifier: "account-a", schemaVersion: 1, expectedCacheKeyDigest: "d-0"
        )
        XCTAssertNil(evicted)
        let kept = try await env.repository.loadSingleSessionAnalysis(
            sessionID: ids[30], accountIdentifier: "account-a", schemaVersion: 1, expectedCacheKeyDigest: "d-30"
        )
        XCTAssertEqual(kept, payload)
        let mismatch = try await env.repository.loadSingleSessionAnalysis(
            sessionID: ids[1], accountIdentifier: "account-a", schemaVersion: 2, expectedCacheKeyDigest: "d-1"
        )
        XCTAssertNil(mismatch)
        let mismatchRowCount = try await env.queue.read {
            try Int.fetchOne(
                $0,
                sql: "SELECT COUNT(*) FROM session_log_analysis_caches WHERE sessionID = ?",
                arguments: [ids[1].rawValue.uuidString.lowercased()]
            )
        }
        XCTAssertEqual(mismatchRowCount, 0)
        try await env.repository.deleteCaches(for: [ids[30]], accountIdentifier: "account-a")
        let afterDelete = try await env.repository.loadSingleSessionAnalysis(
            sessionID: ids[30], accountIdentifier: "account-a", schemaVersion: 1, expectedCacheKeyDigest: "d-30"
        )
        XCTAssertNil(afterDelete)
        let emptyWS = try await env.repository.loadWorkspaceSessions(for: [], accountIdentifier: "account-a", schemaVersion: 1)
        let invalidAccWS = try await env.repository.loadWorkspaceSessions(for: [ids[0]], accountIdentifier: "", schemaVersion: 1)
        XCTAssertTrue(emptyWS.isEmpty && invalidAccWS.isEmpty)
        try await env.repository.upsertWorkspaceSessions([], accountIdentifier: "account-a", schemaVersion: 1)
        try await env.repository.deleteCaches(for: [], accountIdentifier: "account-a")
        try await env.repository.deleteAllCaches(for: "")
        await assertThrowsRepositoryError(.invalidState) {
            try await env.repository.upsertWorkspaceSessions(
                [AnalysisWorkspaceCachePayload(sessionID: ids[0], fingerprintJSON: "", payloadData: payload)],
                accountIdentifier: "account-a", schemaVersion: 1
            )
        }
        await assertThrowsRepositoryError(.invalidState) {
            try await env.repository.saveSingleSessionAnalysis(
                payload, sessionID: ids[0], accountIdentifier: "account-a", schemaVersion: 0, cacheKeyDigest: "d"
            )
        }
    }

    // MARK: - Helpers

    /// インメモリ SQLite 上にテスト用 Repository 環境を構築します。
    ///
    /// 責務: Migration 適用済みの DB Queue と設定可能な `GRDBAnalysisSessionCacheRepository` を返します。
    func makeEnvironment(
        maxSingleSessionCount: Int = GRDBAnalysisSessionCacheRepository.defaultMaxSingleSessionCount,
        maxSingleSessionTotalBytes: Int = GRDBAnalysisSessionCacheRepository.defaultMaxSingleSessionTotalBytes,
        now: @escaping @Sendable () -> Date = Date.init
    ) throws -> (queue: DatabaseQueue, repository: GRDBAnalysisSessionCacheRepository) {
        let queue = try DatabaseQueue()
        let repository = try GRDBAnalysisSessionCacheRepository(
            databaseQueue: queue,
            maxSingleSessionCount: maxSingleSessionCount,
            maxSingleSessionTotalBytes: maxSingleSessionTotalBytes,
            now: now
        )
        return (queue, repository)
    }

    /// 親となる終了済み `connection_sessions` 行を指定件数投入します。
    ///
    /// 責務: 外部キーと所有アカウント制約のテスト前提となる親セッション群を一括作成します。
    func seedSessions(count: Int, account: String, in queue: DatabaseQueue) throws -> [ConnectionSessionID] {
        let ids = (0..<count).map { _ in ConnectionSessionID() }
        try queue.write { database in
            for (index, id) in ids.enumerated() {
                let start = Date(timeIntervalSince1970: 1_700_000_000 + Double(index))
                try database.execute(
                    sql: """
                        INSERT INTO connection_sessions (id, accountIdentifier, startedAt, endedAt, endReason)
                        VALUES (?, ?, ?, ?, 'userDisconnected')
                        """,
                    arguments: [id.rawValue.uuidString.lowercased(), account, start, start.addingTimeInterval(60)]
                )
            }
        }
        return ids
    }

    /// 非同期処理が期待通りの `ConnectionSessionRepositoryError` を送出することを検証します。
    ///
    /// 責務: エラー種別の一致を検証し、未送出時はテストを失敗させます。
    func assertThrowsRepositoryError(
        _ expected: ConnectionSessionRepositoryError,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ operation: () async throws -> Void
    ) async {
        do {
            try await operation()
            XCTFail("Expected ConnectionSessionRepositoryError.\(expected)", file: file, line: line)
        } catch let error as ConnectionSessionRepositoryError {
            XCTAssertEqual(error, expected, file: file, line: line)
        } catch {
            XCTFail("Unexpected error: \(error)", file: file, line: line)
        }
    }
}
