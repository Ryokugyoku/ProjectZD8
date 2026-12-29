import Foundation
import ZD8Domain

/// `LoadAnalysisWorkspaceDataUseCase` における全体解析ハブの SQLite 永続キャッシュ読込・保存処理を提供します。
extension LoadAnalysisWorkspaceDataUseCase {
    /// メモリキャッシュに未保持の終了済みセッションについて永続キャッシュから中間データを復元し、マージ辞書を返します。
    ///
    /// 責務: DB 読込や JSON 復号の失敗で解析処理全体を止めず、破損・不一致エントリを無視して通常デコードへ安全にフォールバックさせます。
    func loadPersistentCachedSessions(
        for sessions: [ConnectionSession],
        existingMemoryCache: [ConnectionSessionID: AnalysisCachedSession],
        accountIdentifier: String
    ) async throws -> [ConnectionSessionID: AnalysisCachedSession] {
        guard let sessionCachePort, !accountIdentifier.isEmpty else {
            return existingMemoryCache
        }
        let missingSessionIDs = sessions
            .filter { $0.endedAt != nil && existingMemoryCache[$0.id] == nil }
            .map(\.id)
        guard !missingSessionIDs.isEmpty else {
            return existingMemoryCache
        }

        let payloads: [ConnectionSessionID: AnalysisWorkspaceCachePayload]
        do {
            payloads = try await sessionCachePort.loadWorkspaceSessions(
                for: missingSessionIDs,
                accountIdentifier: accountIdentifier,
                schemaVersion: AnalysisCacheReusePolicy.currentSchemaVersion
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return existingMemoryCache
        }
        guard !payloads.isEmpty else {
            return existingMemoryCache
        }

        let decodedByID = try await Self.decodePersistentPayloadsOffMainActor(payloads)
        var merged = existingMemoryCache
        for (sessionID, decoded) in decodedByID where merged[sessionID] == nil {
            merged[sessionID] = decoded
        }
        return merged
    }

    /// 新規に Raw ログから構築された終了済み `.available` セッションの中間データを永続キャッシュへ保存します。
    ///
    /// 責務: 未追跡 `Task` を作らず呼び出しフロー内で安全に `await` し、保存失敗時でも解析結果の返却と表示を阻害しません。
    func persistUpdatedWorkspaceSessions(
        reusedSessionIDs: Set<ConnectionSessionID>,
        updatedSessions: [ConnectionSessionID: AnalysisCachedSession],
        accountIdentifier: String
    ) async throws {
        guard let sessionCachePort, !accountIdentifier.isEmpty else { return }
        let candidates = updatedSessions.values.filter { cached in
            !reusedSessionIDs.contains(cached.session.id)
                && AnalysisCacheReusePolicy.canPersistWorkspaceCache(session: cached.session)
        }
        guard !candidates.isEmpty else { return }

        let payloads = try await Self.encodePersistentPayloadsOffMainActor(candidates)
        guard !payloads.isEmpty else { return }
        try Task.checkCancellation()

        do {
            try await sessionCachePort.upsertWorkspaceSessions(
                payloads,
                accountIdentifier: accountIdentifier,
                schemaVersion: AnalysisCacheReusePolicy.currentSchemaVersion
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // 派生キャッシュ保存失敗時は解析結果の表示・返却を継続する
        }
    }

    /// 永続キャッシュペイロード辞書をバックグラウンドで復号し、整合性の取れた中間セッションのみ返します。
    ///
    /// 責務: `.deferredToDate` 規約で指紋 JSON と中間データ JSON を復号し、破損・不整合ペイロードを除外します。
    private static func decodePersistentPayloadsOffMainActor(
        _ payloads: [ConnectionSessionID: AnalysisWorkspaceCachePayload]
    ) async throws -> [ConnectionSessionID: AnalysisCachedSession] {
        let task = Task.detached(priority: .userInitiated) { () throws -> [ConnectionSessionID: AnalysisCachedSession] in
            var decoded: [ConnectionSessionID: AnalysisCachedSession] = [:]
            for (sessionID, payload) in payloads {
                try Task.checkCancellation()
                if let cached = decodeValidatedCachedSession(payload, expectedSessionID: sessionID) {
                    decoded[sessionID] = cached
                }
            }
            return decoded
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// 再計算済みの中間セッション配列をバックグラウンドで `AnalysisWorkspaceCachePayload` へ符号化します。
    ///
    /// 責務: `.deferredToDate` 規約で指紋 JSON と非圧縮中間データ JSON を生成し、符号化不能エントリはスキップします。
    private static func encodePersistentPayloadsOffMainActor(
        _ sessions: [AnalysisCachedSession]
    ) async throws -> [AnalysisWorkspaceCachePayload] {
        let task = Task.detached(priority: .userInitiated) { () throws -> [AnalysisWorkspaceCachePayload] in
            var payloads: [AnalysisWorkspaceCachePayload] = []
            payloads.reserveCapacity(sessions.count)
            for cached in sessions {
                try Task.checkCancellation()
                if let payload = encodeValidatedPayload(from: cached) {
                    payloads.append(payload)
                }
            }
            return payloads
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// 1 件の永続キャッシュペイロードを復号し、指紋・セッション ID・構築済み状態の整合性を検証します。
    ///
    /// 責務: 不正な JSON・指紋不一致・未記録キャッシュの混入を防ぎます。
    nonisolated private static func decodeValidatedCachedSession(
        _ payload: AnalysisWorkspaceCachePayload,
        expectedSessionID: ConnectionSessionID
    ) -> AnalysisCachedSession? {
        guard payload.sessionID == expectedSessionID,
              let fingerprintData = payload.fingerprintJSON.data(using: .utf8),
              let fingerprint = try? AnalysisSessionCacheCodec.decodeJSON(
                  AnalysisSessionFingerprint.self,
                  from: fingerprintData
              ),
              let cached = try? AnalysisSessionCacheCodec.decodeJSON(
                  AnalysisCachedSession.self,
                  from: payload.payloadData
              ) else {
            return nil
        }
        guard cached.session.id == expectedSessionID,
              cached.fingerprint == fingerprint,
              fingerprint.endedAt != nil,
              fingerprint.rawLocalState != .empty else {
            return nil
        }
        return cached
    }

    /// 1 件の `AnalysisCachedSession` を `AnalysisWorkspaceCachePayload` へ符号化します。
    ///
    /// 責務: `.deferredToDate` を用いて指紋 JSON 文字列および非圧縮中間データ JSON を生成します。
    nonisolated private static func encodeValidatedPayload(
        from cached: AnalysisCachedSession
    ) -> AnalysisWorkspaceCachePayload? {
        guard let fingerprintData = try? AnalysisSessionCacheCodec.encodeJSON(cached.fingerprint),
              let fingerprintJSON = String(data: fingerprintData, encoding: .utf8),
              !fingerprintJSON.isEmpty,
              let payloadData = try? AnalysisSessionCacheCodec.encodeJSON(cached) else {
            return nil
        }
        return AnalysisWorkspaceCachePayload(
            sessionID: cached.session.id,
            fingerprintJSON: fingerprintJSON,
            payloadData: payloadData
        )
    }
}
