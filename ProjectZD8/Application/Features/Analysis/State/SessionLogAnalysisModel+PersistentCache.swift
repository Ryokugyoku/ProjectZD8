import Foundation
import ZD8Domain

/// `SessionLogAnalysisModel` における単一セッション解析の SQLite 永続キャッシュ照合・保存処理を担当します。
extension SessionLogAnalysisModel {
    /// 永続キャッシュ照合・必要時のRaw取得・時系列デコード・可視化反映を順に実行します。
    ///
    /// 責務: キャッシュヒット時はデコードを省略し、ミス時は通常デコードからキャッシュ保存までを一貫実行します。
    func executeLoadingPipeline(
        session: ConnectionSession,
        downloadsRaw: Bool,
        expectedAccountGeneration: UInt,
        expectedLoadGeneration: UInt
    ) async throws {
        let sessionID = session.id
        if await tryRestoreFromPersistentCache(
            session: session,
            downloadsRaw: downloadsRaw,
            expectedAccountGeneration: expectedAccountGeneration,
            expectedLoadGeneration: expectedLoadGeneration
        ) {
            return
        }
        guard isCurrentSession(sessionID, accountGeneration: expectedAccountGeneration, loadGeneration: expectedLoadGeneration) else { return }
        try await prepareRawLogIfNeeded(
            session: session,
            downloadsRaw: downloadsRaw,
            expectedAccountGeneration: expectedAccountGeneration,
            expectedLoadGeneration: expectedLoadGeneration
        )
        guard isCurrentSession(sessionID, accountGeneration: expectedAccountGeneration, loadGeneration: expectedLoadGeneration) else { return }
        guard let decodingContext = try await decodeSessionTimeline(
            sessionID: sessionID,
            expectedAccountGeneration: expectedAccountGeneration,
            expectedLoadGeneration: expectedLoadGeneration
        ),
        isCurrentSession(sessionID, accountGeneration: expectedAccountGeneration, loadGeneration: expectedLoadGeneration) else { return }
        await applyVisualization(
            sessionID: sessionID,
            decodingContext: decodingContext,
            expectedAccountGeneration: expectedAccountGeneration,
            expectedLoadGeneration: expectedLoadGeneration
        )
    }

    /// 終了済みローカルセッションの単一セッション解析スナップショットを永続キャッシュから復元します。
    ///
    /// 責務: 適用定義全キーのダイジェストでキャッシュを照合し、ヒット時は即座に `.loaded` 反映と AI 要約起動を行い、
    /// `definitionMap` 失敗・ミス・破損時は通常デコード経路へフォールバックします。
    func tryRestoreFromPersistentCache(
        session: ConnectionSession,
        downloadsRaw: Bool,
        expectedAccountGeneration: UInt,
        expectedLoadGeneration: UInt
    ) async -> Bool {
        guard let target = persistentCacheLookupTarget(session: session, downloadsRaw: downloadsRaw) else {
            return false
        }
        guard let snapshot = await fetchValidatedCachedSnapshot(
            port: target.port,
            accountID: target.accountID,
            session: session,
            expectedAccountGeneration: expectedAccountGeneration,
            expectedLoadGeneration: expectedLoadGeneration
        ) else {
            return false
        }
        applyCachedSnapshot(snapshot)
        startNarrativeGenerationIfNeeded()
        return true
    }

    /// 通常デコード完了後の単一セッション解析スナップショットを同一タスク内で永続キャッシュへ保存します。
    ///
    /// 責務: 終了済みセッション・定義解決成功・世代一致を満たす場合のみ非同期保存を `await` し、
    /// 保存失敗時でも確定済みの `.loaded` 表示を阻害しません。
    func persistCachedSnapshotIfEligible(
        session: ConnectionSession?,
        decodingContext: SessionDecodingContext,
        definitions: [OBDPIDRequest: OBDPIDDefinition],
        environmentSnapshot: DrivingEnvironmentSnapshot?,
        expectedAccountGeneration: UInt,
        expectedLoadGeneration: UInt
    ) async {
        guard let sessionCachePort,
              let session,
              AnalysisCacheReusePolicy.canPersistSingleSessionAnalysis(session: session),
              let accountID = accountIdentifier,
              !accountID.isEmpty,
              isCurrentSession(session.id, accountGeneration: expectedAccountGeneration, loadGeneration: expectedLoadGeneration) else {
            return
        }
        let snapshot = makeCurrentCacheSnapshot()
        guard let payloadData = await Self.encodeCacheSnapshotOffMainActor(snapshot),
              isCurrentSession(session.id, accountGeneration: expectedAccountGeneration, loadGeneration: expectedLoadGeneration) else {
            return
        }
        let digest = Self.makeSingleSessionCacheKeyDigest(
            session: session,
            decodingContext: decodingContext,
            definitions: definitions,
            environmentSnapshot: environmentSnapshot
        )
        do {
            try await sessionCachePort.saveSingleSessionAnalysis(
                payloadData,
                sessionID: session.id,
                accountIdentifier: accountID,
                schemaVersion: AnalysisCacheReusePolicy.currentSchemaVersion,
                cacheKeyDigest: digest
            )
        } catch {
            // 派生キャッシュ保存失敗時は確定済みの解析表示を阻害しない
        }
    }

    /// 車両属性に適合する PID 定義マップをキャッシュ照合・保存向けに安全に取得します。
    ///
    /// 責務: 定義取得に失敗した場合は空辞書で誤照合・誤保存しないよう `nil` を返します。
    func resolveDefinitionsForCache(
        for vehicleContext: AnalysisWorkspaceDefinitionResolver.VehicleContext
    ) -> [OBDPIDRequest: OBDPIDDefinition]? {
        try? decodeTimeline.definitionMap(
            vehicleModelCode: vehicleContext.vehicleModelCode,
            modelYear: vehicleContext.modelYear,
            vinPrefix: vehicleContext.vinPrefix,
            transmissionType: vehicleContext.transmissionType
        )
    }

    /// 単一セッションキャッシュ照合の前提条件（ポート・アカウント・終了済み・ローカル保持・非ダウンロード）を検証します。
    ///
    /// 責務: 3 日退避後（`.removed`）や進行中（`endedAt == nil`）のセッションをキャッシュ照合対象から除外します。
    private func persistentCacheLookupTarget(
        session: ConnectionSession,
        downloadsRaw: Bool
    ) -> (port: any AnalysisSessionCachePort, accountID: String)? {
        guard let sessionCachePort,
              let accountID = accountIdentifier,
              !accountID.isEmpty,
              session.endedAt != nil,
              !downloadsRaw,
              session.rawLogSummary.localState == .available else {
            return nil
        }
        return (sessionCachePort, accountID)
    }

    /// キャッシュキー算出・永続読込・オフメイン復号を世代一致検証付きで実行します。
    ///
    /// 責務: 定義解決失敗・世代ずれ・破損 JSON 時は `nil` を返して通常デコード経路へ委譲します。
    private func fetchValidatedCachedSnapshot(
        port: any AnalysisSessionCachePort,
        accountID: String,
        session: ConnectionSession,
        expectedAccountGeneration: UInt,
        expectedLoadGeneration: UInt
    ) async -> SessionLogAnalysisCacheSnapshot? {
        let sessionID = session.id
        let decodingContext = await resolveSessionDecodingContext(for: session)
        guard isCurrentSession(sessionID, accountGeneration: expectedAccountGeneration, loadGeneration: expectedLoadGeneration),
              let definitions = resolveDefinitionsForCache(for: decodingContext.vehicleContext) else {
            return nil
        }
        let environmentSnapshot = await loadSavedEnvironmentSnapshot(sessionID: sessionID, accountIdentifier: accountID)
        guard isCurrentSession(sessionID, accountGeneration: expectedAccountGeneration, loadGeneration: expectedLoadGeneration) else {
            return nil
        }
        let digest = Self.makeSingleSessionCacheKeyDigest(
            session: session,
            decodingContext: decodingContext,
            definitions: definitions,
            environmentSnapshot: environmentSnapshot
        )
        guard let payloadData = await loadSingleSessionPayloadSafely(
            port: port,
            sessionID: sessionID,
            accountIdentifier: accountID,
            expectedCacheKeyDigest: digest
        ),
        isCurrentSession(sessionID, accountGeneration: expectedAccountGeneration, loadGeneration: expectedLoadGeneration) else {
            return nil
        }
        guard let snapshot = await Self.decodeCacheSnapshotOffMainActor(payloadData),
              isCurrentSession(sessionID, accountGeneration: expectedAccountGeneration, loadGeneration: expectedLoadGeneration) else {
            return nil
        }
        return snapshot
    }

    /// 適用定義マップ全キーと採用元設定から単一セッションのキャッシュキーダイジェストを算出します。
    ///
    /// 責務: `Set(definitions.keys)` 全量と `recordedDistanceKilometers` 等を含む一意キーを生成します。
    private nonisolated static func makeSingleSessionCacheKeyDigest(
        session: ConnectionSession,
        decodingContext: SessionDecodingContext,
        definitions: [OBDPIDRequest: OBDPIDDefinition],
        environmentSnapshot: DrivingEnvironmentSnapshot?
    ) -> String {
        let definitionDigest = AnalysisWorkspaceDefinitionResolver.definitionDigest(
            for: Set(definitions.keys),
            definitions: definitions
        )
        let metricPreferencesDigest = AnalysisWorkspaceDefinitionResolver.metricPreferencesDigest(
            preferenceMap: decodingContext.metricPreferences
        )
        return AnalysisCacheReusePolicy.singleSessionCacheKeyDigest(
            session: session,
            vehicleContext: decodingContext.vehicleContext,
            definitionDigest: definitionDigest,
            metricPreferencesDigest: metricPreferencesDigest,
            environmentSnapshot: environmentSnapshot
        )
    }

    /// 永続キャッシュからの読込失敗を `nil` へ畳み込み、通常デコードへ安全にフォールバックさせます。
    ///
    /// 責務: キャッシュ I/O 例外によって解析表示全体を失敗させないようにします。
    private func loadSingleSessionPayloadSafely(
        port: any AnalysisSessionCachePort,
        sessionID: ConnectionSessionID,
        accountIdentifier: String,
        expectedCacheKeyDigest: String
    ) async -> Data? {
        try? await port.loadSingleSessionAnalysis(
            sessionID: sessionID,
            accountIdentifier: accountIdentifier,
            schemaVersion: AnalysisCacheReusePolicy.currentSchemaVersion,
            expectedCacheKeyDigest: expectedCacheKeyDigest
        )
    }

    /// 現在の確定済み解析状態から永続キャッシュ保存用スナップショットを構築します。
    ///
    /// 責務: `timeline`・サンプル件数・可視化・5系統観察・適用定義インスペクターを欠損なく束ねます。
    private func makeCurrentCacheSnapshot() -> SessionLogAnalysisCacheSnapshot {
        SessionLogAnalysisCacheSnapshot(
            timeline: state.timeline,
            decodedSampleCount: state.decodedSampleCount,
            totalSampleCount: state.totalSampleCount,
            visualization: SessionLogVisualizationSnapshot(
                series: state.pidSeries,
                performanceSummary: state.performanceSummary,
                componentInsights: state.componentInsights,
                relationships: state.relationships
            ),
            observation: state.observation,
            appliedInspectorPresentation: state.appliedInspectorPresentation
        )
    }

    /// 永続キャッシュの JSON バイト列をバックグラウンドで `SessionLogAnalysisCacheSnapshot` へ復号します。
    ///
    /// 責務: 大容量 `timeline` 復号で `@MainActor` を占有せず、破損時は `nil` で通常経路へフォールバックさせます。
    private nonisolated static func decodeCacheSnapshotOffMainActor(
        _ data: Data
    ) async -> SessionLogAnalysisCacheSnapshot? {
        let task = Task.detached(priority: .userInitiated) { () -> SessionLogAnalysisCacheSnapshot? in
            guard !Task.isCancelled else { return nil }
            return try? AnalysisSessionCacheCodec.decodeJSON(SessionLogAnalysisCacheSnapshot.self, from: data)
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// `SessionLogAnalysisCacheSnapshot` をバックグラウンドで JSON バイト列へ符号化します。
    ///
    /// 責務: 大容量 `timeline` 符号化で `@MainActor` を占有せず、非有限値等の符号化エラー時は `nil` を返します。
    private nonisolated static func encodeCacheSnapshotOffMainActor(
        _ snapshot: SessionLogAnalysisCacheSnapshot
    ) async -> Data? {
        let task = Task.detached(priority: .userInitiated) { () -> Data? in
            guard !Task.isCancelled else { return nil }
            return try? AnalysisSessionCacheCodec.encodeJSON(snapshot)
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }
}
