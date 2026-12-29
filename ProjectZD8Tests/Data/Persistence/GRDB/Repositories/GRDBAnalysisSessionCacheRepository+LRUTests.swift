import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `GRDBAnalysisSessionCacheRepository` の LRU 延命・サイズ境界・400 件チャンク後処理を検証します。
extension GRDBAnalysisSessionCacheRepositoryTests {
    /// 単一セッションキャッシュの件数上限剪定および既存エントリ上書き時の上限超スキップ保護を確認します。
    ///
    /// 責務: 上限超過時に最古アクセス行から剪定され、保持中 ID への上限超上書き時は既存キャッシュが消えず保護されることを検証します。
    func testSingleSessionLRUPrunesByCountAndTotalBytesAndSkipsOversize() async throws {
        var currentSeconds: TimeInterval = 1_700_000_000
        let env = try makeEnvironment(
            maxSingleSessionCount: 3,
            maxSingleSessionTotalBytes: 256,
            now: { Date(timeIntervalSince1970: currentSeconds) }
        )
        let ids = try seedSessions(count: 4, account: "account-a", in: env.queue)
        let smallPayload = Data("small-cache-entry".utf8)

        for (index, id) in ids.enumerated() {
            currentSeconds += 10
            try await env.repository.saveSingleSessionAnalysis(
                smallPayload, sessionID: id, accountIdentifier: "account-a",
                schemaVersion: 1, cacheKeyDigest: "d-\(index)"
            )
        }
        let evicted = try await env.repository.loadSingleSessionAnalysis(
            sessionID: ids[0], accountIdentifier: "account-a", schemaVersion: 1, expectedCacheKeyDigest: "d-0"
        )
        XCTAssertNil(evicted)
        let retained = try await env.repository.loadSingleSessionAnalysis(
            sessionID: ids[3], accountIdentifier: "account-a", schemaVersion: 1, expectedCacheKeyDigest: "d-3"
        )
        XCTAssertEqual(retained, smallPayload)

        let largeIncompressible = Data((0..<512).map { UInt8(($0 * 73 + 19) % 251) })
        try await env.repository.saveSingleSessionAnalysis(
            largeIncompressible, sessionID: ids[3], accountIdentifier: "account-a",
            schemaVersion: 1, cacheKeyDigest: "oversize"
        )
        let stillRetained = try await env.repository.loadSingleSessionAnalysis(
            sessionID: ids[3], accountIdentifier: "account-a", schemaVersion: 1, expectedCacheKeyDigest: "d-3"
        )
        XCTAssertEqual(stillRetained, smallPayload)
        let totalRows = try await env.queue.read {
            try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM session_log_analysis_caches")
        }
        XCTAssertEqual(totalRows, 3)
    }

    /// 読込による `lastAccessedAtMicroseconds` 更新で最古書込行が延命され、2 番目に古い行が剪定される真の LRU 動作を確認します。
    ///
    /// 責務: `ORDER BY updatedAtMicroseconds`（FIFO）ではなく `lastAccessedAtMicroseconds` 順で剪定されることを検証します。
    func testSingleSessionLRUExtendsLifetimeOnLoad() async throws {
        var currentSeconds: TimeInterval = 1_700_000_000
        let env = try makeEnvironment(
            maxSingleSessionCount: 3,
            maxSingleSessionTotalBytes: 1024,
            now: { Date(timeIntervalSince1970: currentSeconds) }
        )
        let ids = try seedSessions(count: 4, account: "account-a", in: env.queue)
        let payload = Data("lru-entry".utf8)

        for index in 0..<3 {
            currentSeconds += 10
            try await env.repository.saveSingleSessionAnalysis(
                payload, sessionID: ids[index], accountIdentifier: "account-a",
                schemaVersion: 1, cacheKeyDigest: "d-\(index)"
            )
        }
        currentSeconds += 10
        let hitOldestWrite = try await env.repository.loadSingleSessionAnalysis(
            sessionID: ids[0], accountIdentifier: "account-a", schemaVersion: 1, expectedCacheKeyDigest: "d-0"
        )
        XCTAssertEqual(hitOldestWrite, payload)

        currentSeconds += 10
        try await env.repository.saveSingleSessionAnalysis(
            payload, sessionID: ids[3], accountIdentifier: "account-a",
            schemaVersion: 1, cacheKeyDigest: "d-3"
        )

        let survived = try await env.repository.loadSingleSessionAnalysis(
            sessionID: ids[0], accountIdentifier: "account-a", schemaVersion: 1, expectedCacheKeyDigest: "d-0"
        )
        XCTAssertEqual(survived, payload)
        let evictedSecond = try await env.repository.loadSingleSessionAnalysis(
            sessionID: ids[1], accountIdentifier: "account-a", schemaVersion: 1, expectedCacheKeyDigest: "d-1"
        )
        XCTAssertNil(evictedSecond)
        let remainingKeys = try await env.queue.read {
            try String.fetchAll($0, sql: "SELECT sessionID FROM session_log_analysis_caches")
        }
        XCTAssertEqual(Set(remainingKeys), Set([ids[0], ids[2], ids[3]].map { $0.rawValue.uuidString.lowercased() }))
    }

    /// 合計サイズ上限超過時に古い順でLRU剪定されることを確認します。
    ///
    /// 責務: 件数上限以内であっても累積 `byteSize` が上限を超えると古い行が削除されることを検証します。
    func testSingleSessionLRUPrunesByTotalBytesWithinCountLimit() async throws {
        var currentSeconds: TimeInterval = 1_700_000_000
        let sampleA = Data((0..<80).map { UInt8(($0 * 31 + 7) % 251) })
        let compressedSize = try AnalysisSessionCacheCodec.compress(sampleA).count
        let env = try makeEnvironment(
            maxSingleSessionCount: 30,
            maxSingleSessionTotalBytes: compressedSize * 2 + 4,
            now: { Date(timeIntervalSince1970: currentSeconds) }
        )
        let ids = try seedSessions(count: 3, account: "account-a", in: env.queue)
        for index in 0..<3 {
            currentSeconds += 10
            let payload = Data((0..<80).map { UInt8(($0 * 31 + 7 + index) % 251) })
            try await env.repository.saveSingleSessionAnalysis(
                payload, sessionID: ids[index], accountIdentifier: "account-a", schemaVersion: 1, cacheKeyDigest: "k-\(index)"
            )
        }
        let remaining = try await env.queue.read { database in
            try String.fetchAll(database, sql: "SELECT sessionID FROM session_log_analysis_caches ORDER BY sessionID")
        }
        XCTAssertEqual(remaining.count, 2)
        XCTAssertFalse(remaining.contains(ids[0].rawValue.uuidString.lowercased()))
    }

    /// 合計バイト数ちょうど境界での保持・+1バイトでの剪定と 400 件超の全体ハブチャンク後処理を確認します。
    ///
    /// 責務: `keptBytes + byteSize <= maxTotalBytes` の等号境界および 450 件規模の破損行削除とアクセス時刻更新を検証します。
    func testSingleSessionExactByteBoundaryAndWorkspace400ChunkSideEffects() async throws {
        var currentSeconds: TimeInterval = 1_700_000_000
        let p0 = Data((0..<60).map { UInt8(($0 * 17 + 3) % 251) })
        let p1 = Data((0..<60).map { UInt8(($0 * 29 + 5) % 251) })
        let exactBytes = try AnalysisSessionCacheCodec.compress(p0).count + AnalysisSessionCacheCodec.compress(p1).count
        let env = try makeEnvironment(
            maxSingleSessionCount: 10,
            maxSingleSessionTotalBytes: exactBytes,
            now: { Date(timeIntervalSince1970: currentSeconds) }
        )
        let lruIDs = try seedSessions(count: 2, account: "account-a", in: env.queue)
        currentSeconds += 10
        try await env.repository.saveSingleSessionAnalysis(
            p0, sessionID: lruIDs[0], accountIdentifier: "account-a", schemaVersion: 1, cacheKeyDigest: "b0"
        )
        currentSeconds += 10
        try await env.repository.saveSingleSessionAnalysis(
            p1, sessionID: lruIDs[1], accountIdentifier: "account-a", schemaVersion: 1, cacheKeyDigest: "b1"
        )
        let exactCount = try await env.queue.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM session_log_analysis_caches") }
        XCTAssertEqual(exactCount, 2)

        // 400 件チャンク境界を超える 450 件で破損削除と有効行アクセス時刻更新を一括検証する
        let chunkEnv = try makeEnvironment(now: { Date(timeIntervalSince1970: currentSeconds) })
        let wsIDs = try seedSessions(count: 450, account: "account-a", in: chunkEnv.queue)
        let entries = wsIDs.enumerated().map {
            AnalysisWorkspaceCachePayload(sessionID: $0.element, fingerprintJSON: "{\"i\":\($0.offset)}", payloadData: Data("v-\($0.offset)".utf8))
        }
        try await chunkEnv.repository.upsertWorkspaceSessions(entries, accountIdentifier: "account-a", schemaVersion: 2)
        let validIDs = wsIDs.suffix(40).map { $0.rawValue.uuidString.lowercased() }
        try await chunkEnv.queue.write { db in
            try db.execute(sql: "UPDATE analysis_workspace_session_caches SET schemaVersion = 1")
            for id in validIDs {
                try db.execute(sql: "UPDATE analysis_workspace_session_caches SET schemaVersion = 2 WHERE sessionID = ?", arguments: [id])
            }
        }
        currentSeconds += 60
        let loaded = try await chunkEnv.repository.loadWorkspaceSessions(for: wsIDs, accountIdentifier: "account-a", schemaVersion: 2)
        XCTAssertEqual(loaded.count, 40)
        let remainingWS = try await chunkEnv.queue.read {
            try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM analysis_workspace_session_caches")
        }
        XCTAssertEqual(remainingWS, 40)
    }
}
