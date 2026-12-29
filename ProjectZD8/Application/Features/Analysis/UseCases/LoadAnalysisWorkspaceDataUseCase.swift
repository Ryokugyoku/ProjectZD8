import Foundation
import ZD8Domain

/// 対象車両の全解析データ（Raw ログ・気象・GPS 標高・整備・交通規制・対応 PID）を統合ロードするユースケースです。
@MainActor
struct LoadAnalysisWorkspaceDataUseCase {
    /// ワークスペース読込で発生し得る既知エラーです。
    nonisolated enum LoadError: Error, Equatable, Sendable {
        /// 対象車両が存在しないか削除済みです。
        case vehicleNotFound
    }

    /// 統合ロードおよび再集計の出力一式です。
    nonisolated struct Output: Equatable, Sendable {
        /// 対象車両の最新プロフィールです。
        let vehicleProfile: VehicleProfile
        /// 同一アカウントで選択可能な非削除車両一覧です。
        let availableVehicles: [VehicleProfile]
        /// セッション ID ごとの中間解析キャッシュです。
        let cachedSessions: [ConnectionSessionID: AnalysisCachedSession]
        /// 読み込み済みの整備統合サマリーです。
        let maintenanceSummary: AnalysisMaintenanceSummary
        /// 読み込み済みの交通規制横断サマリーです。
        let roadRegulationSummary: AnalysisRoadRegulationSummary
        /// 対象車両の対応 PID 一覧です。
        let vehicleCapabilities: [VehiclePIDCapability]
        /// 車両属性を反映した解決済み PID 定義マップです。
        var resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
        /// 車両別の手動採用元設定辞書です。
        var metricPreferences: [String: OBDPIDRequest] = [:]
        /// 構築済みの全 6 系統スナップショットです。
        let snapshot: AnalysisWorkspaceSnapshot
    }

    /// 基準となる固定必須 OBD Service/PID 集合です（互換参照用）。
    static var requiredPIDRequests: Set<OBDPIDRequest> {
        AnalysisWorkspaceDefinitionResolver.baselineRequiredPIDRequests
    }

    private let vehicleRepository: any VehicleRepository
    private let sessionRepository: any ConnectionSessionRepository
    private let rawLogRepository: any ConnectionSessionRawLogRepository
    private let definitionRepository: any OBDPIDDefinitionRepository
    private let capabilityRepository: any VehiclePIDCapabilityRepository
    private let metricPreferenceRepository: (any VehiclePIDMetricPreferenceRepository)?
    private let environmentRepository: any DrivingEnvironmentSnapshotRepository
    private let locationRepository: any ConnectionSessionLocationRepository
    private let maintenanceReadPort: any AnalysisMaintenanceReadPort
    private let roadRegulationPort: any AnalysisRoadRegulationSummaryPort
    private let deletedSessionIDsProvider: (@MainActor (String) async throws -> Set<ConnectionSessionID>)?
    let sessionCachePort: (any AnalysisSessionCachePort)?
    private let evaluator: OBDPIDFormulaEvaluator
    private let rawLogBatchSize: Int
    private let now: @Sendable () -> Date
    private let calendar: Calendar

    /// 必要なリポジトリ群・横断ポート・評価器を注入して生成します。
    ///
    /// 責務: `@MainActor` および `nonisolated` 境界の統合読込に必要な依存関係を固定します。
    init(
        vehicleRepository: any VehicleRepository,
        sessionRepository: any ConnectionSessionRepository,
        rawLogRepository: any ConnectionSessionRawLogRepository,
        definitionRepository: any OBDPIDDefinitionRepository,
        capabilityRepository: any VehiclePIDCapabilityRepository,
        metricPreferenceRepository: (any VehiclePIDMetricPreferenceRepository)? = nil,
        environmentRepository: any DrivingEnvironmentSnapshotRepository,
        locationRepository: any ConnectionSessionLocationRepository,
        maintenanceReadPort: any AnalysisMaintenanceReadPort,
        roadRegulationPort: any AnalysisRoadRegulationSummaryPort,
        deletedSessionIDsProvider: (@MainActor (String) async throws -> Set<ConnectionSessionID>)? = nil,
        sessionCachePort: (any AnalysisSessionCachePort)? = nil,
        evaluator: OBDPIDFormulaEvaluator = .init(),
        rawLogBatchSize: Int = 512,
        now: @escaping @Sendable () -> Date = Date.init,
        calendar: Calendar = .current
    ) {
        self.vehicleRepository = vehicleRepository
        self.sessionRepository = sessionRepository
        self.rawLogRepository = rawLogRepository
        self.definitionRepository = definitionRepository
        self.capabilityRepository = capabilityRepository
        self.metricPreferenceRepository = metricPreferenceRepository
        self.environmentRepository = environmentRepository
        self.locationRepository = locationRepository
        self.maintenanceReadPort = maintenanceReadPort
        self.roadRegulationPort = roadRegulationPort
        self.deletedSessionIDsProvider = deletedSessionIDsProvider
        self.sessionCachePort = sessionCachePort
        self.evaluator = evaluator
        self.rawLogBatchSize = max(1, rawLogBatchSize)
        self.now = now
        self.calendar = calendar
    }

    /// 指定車両のデータを統合読込し、セッション単位中間キャッシュと全 6 系統の解析スナップショットを構築します。
    ///
    /// 責務: 削除墓石を除外し、`entries(for:matching:after:limit:)`（`rawLogBatchSize = 512`）と `nonisolated` バッチ取得を用いて
    /// UI スレッド占有を抑えながら解析ワークスペースを組み立てます。
    /// - Parameters:
    ///   - vehicleID: 対象車両識別子。
    ///   - accountIdentifier: 所有 Apple アカウント識別子。
    ///   - filter: 初期適用する共通フィルタ・補正条件。
    ///   - cachedSessions: 既存のセッション単位中間キャッシュ。
    /// - Returns: 車両情報・最新キャッシュ・整備・交通規制・全 6 系統スナップショットを含む出力。
    func execute(
        vehicleID: VehicleID,
        accountIdentifier: String,
        filter: AnalysisWorkspaceFilter = .default,
        cachedSessions: [ConnectionSessionID: AnalysisCachedSession] = [:]
    ) async throws -> Output {
        try Task.checkCancellation()
        let activeVehicles = try await loadActiveVehicles(accountIdentifier: accountIdentifier)
        guard let vehicle = activeVehicles.first(where: { $0.id == vehicleID }) else {
            throw LoadError.vehicleNotFound
        }
        try Task.checkCancellation()

        let deletedIDs = try await loadDeletedSessionIDs(accountIdentifier: accountIdentifier)
        let vehicleSessions = try sessionRepository.sessions(for: accountIdentifier).filter { session in
            session.vehicle?.id == vehicleID && !deletedIDs.contains(session.id)
        }
        let definitionMap = try loadDefinitionMap(for: vehicle)
        let metricPreferences = loadMetricPreferences(for: vehicleID)
        let capabilities = try capabilityRepository.capabilities(for: vehicleID)
        let updatedCache = try await buildUpdatedCache(
            vehicleSessions: vehicleSessions,
            accountIdentifier: accountIdentifier,
            cachedSessions: cachedSessions,
            definitionMap: definitionMap,
            metricPreferences: metricPreferences
        )
        let currentOdometer = latestOdometerKilometers(from: vehicleSessions)
        let maintenanceSummary = try await maintenanceReadPort.loadSummary(
            vehicleID: vehicleID,
            accountIdentifier: accountIdentifier,
            currentOdometerKilometers: currentOdometer,
            referenceDate: now()
        )
        try Task.checkCancellation()
        let roadRegulationSummary = try await roadRegulationPort.summarize(sessions: vehicleSessions)
        try Task.checkCancellation()
        let snapshot = try await recomputeSnapshot(
            vehicle: vehicle,
            cachedSessions: updatedCache,
            filter: filter,
            maintenanceSummary: maintenanceSummary,
            roadRegulationSummary: roadRegulationSummary,
            capabilities: capabilities,
            resolvedDefinitions: definitionMap,
            metricPreferences: metricPreferences
        )
        return Output(
            vehicleProfile: vehicle,
            availableVehicles: activeVehicles,
            cachedSessions: updatedCache,
            maintenanceSummary: maintenanceSummary,
            roadRegulationSummary: roadRegulationSummary,
            vehicleCapabilities: capabilities,
            resolvedDefinitions: definitionMap,
            metricPreferences: metricPreferences,
            snapshot: snapshot
        )
    }

    /// 補助データ取得・指紋照合・ページング読込・中間キャッシュ構築を一括実行します。
    ///
    /// 責務: 動的抽出対象 PID 集合・定義ダイジェスト・採用元ダイジェストを使ってキャッシュを更新します。
    private func buildUpdatedCache(
        vehicleSessions: [ConnectionSession],
        accountIdentifier: String,
        cachedSessions: [ConnectionSessionID: AnalysisCachedSession],
        definitionMap: [OBDPIDRequest: OBDPIDDefinition],
        metricPreferences: [String: OBDPIDRequest]
    ) async throws -> [ConnectionSessionID: AnalysisCachedSession] {
        try Task.checkCancellation()
        let requiredRequests = AnalysisWorkspaceDefinitionResolver.requiredPIDRequests(from: definitionMap)
        let metricPreferencesDigest = AnalysisWorkspaceDefinitionResolver.metricPreferencesDigest(
            preferenceMap: metricPreferences
        )
        let auxiliary = try await loadAuxiliaryDataOffMainActor(
            accountIdentifier: accountIdentifier,
            sessionIDs: vehicleSessions.map(\.id)
        )
        try Task.checkCancellation()
        let mergedCache = try await loadPersistentCachedSessions(
            for: vehicleSessions,
            existingMemoryCache: cachedSessions,
            accountIdentifier: accountIdentifier
        )
        try Task.checkCancellation()
        let rawFetch = try await fetchRawEntriesRequiringRecompute(
            sessions: vehicleSessions,
            snapshotsBySessionID: auxiliary.snapshotsBySessionID,
            elevationsBySessionID: auxiliary.elevationsBySessionID,
            cachedSessions: mergedCache,
            definitionMap: definitionMap,
            metricPreferencesDigest: metricPreferencesDigest,
            requiredRequests: requiredRequests
        )
        try Task.checkCancellation()
        let updatedSessions = try await buildCachedSessionsOffMainActor(
            sessions: vehicleSessions,
            reusedSessions: rawFetch.reusedSessions,
            rawEntriesBySessionID: rawFetch.rawEntriesBySessionID,
            snapshotsBySessionID: auxiliary.snapshotsBySessionID,
            elevationsBySessionID: auxiliary.elevationsBySessionID,
            definitionMap: definitionMap,
            metricPreferences: metricPreferences,
            metricPreferencesDigest: metricPreferencesDigest,
            requiredRequests: requiredRequests
        )
        try Task.checkCancellation()
        try await persistUpdatedWorkspaceSessions(
            reusedSessionIDs: Set(rawFetch.reusedSessions.keys),
            updatedSessions: updatedSessions,
            accountIdentifier: accountIdentifier
        )
        return updatedSessions
    }

    /// 既存の中間キャッシュから I/O なしで全 6 系統の解析スナップショットを再計算します。
    ///
    /// 責務: 共通フィルタ変更・気象補正切替・解析設定更新時にバックグラウンドスレッドで決定論的に再集計します。
    /// - Returns: 再計算された `AnalysisWorkspaceSnapshot`。キャンセル時は `CancellationError` を送出します。
    func recomputeSnapshot(
        vehicle: VehicleProfile,
        cachedSessions: [ConnectionSessionID: AnalysisCachedSession],
        filter: AnalysisWorkspaceFilter,
        maintenanceSummary: AnalysisMaintenanceSummary,
        roadRegulationSummary: AnalysisRoadRegulationSummary,
        capabilities: [VehiclePIDCapability],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:],
        metricPreferences: [String: OBDPIDRequest] = [:]
    ) async throws -> AnalysisWorkspaceSnapshot {
        let ordered = AnalysisSessionCacheBuilder.sortedCachedSessions(Array(cachedSessions.values))
        let referenceDate = now()
        let cal = calendar
        let supportedKeys = Set(capabilities.compactMap { capability -> String? in
            guard let definition = resolvedDefinitions[capability.id.request],
                  !definition.isDeprecated,
                  definition.verificationStatus == .verified,
                  definition.originKind != .localCustom,
                  let raw = definition.canonicalMetricKey else {
                return nil
            }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        })
        let input = AnalysisWorkspaceSnapshotBuilder.Input(
            vehicle: vehicle,
            orderedSessions: ordered,
            filter: filter,
            maintenanceSummary: maintenanceSummary,
            roadRegulationSummary: roadRegulationSummary,
            vehicleCapabilities: capabilities,
            referenceDate: referenceDate,
            calendar: cal,
            resolvedDefinitions: resolvedDefinitions,
            metricPreferences: metricPreferences,
            supportedCanonicalMetricKeys: supportedKeys
        )
        let task = Task.detached(priority: .userInitiated) { () throws -> AnalysisWorkspaceSnapshot in
            try Task.checkCancellation()
            return AnalysisWorkspaceSnapshotBuilder.build(input)
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// 削除墓石を除いた有効な登録車両一覧を読み込みます。
    ///
    /// 責務: `deletedAt != nil` の墓石車両を除外した有効車両のみを返します。
    private func loadActiveVehicles(accountIdentifier: String) async throws -> [VehicleProfile] {
        try await vehicleRepository.loadVehicles(for: accountIdentifier)
            .filter { $0.deletedAt == nil }
    }

    /// 削除済みセッション ID 集合を安全に取得します。
    ///
    /// 責務: オフラインや同期停止時は空集合へフォールバックし、`CancellationError` のみ再送出します。
    private func loadDeletedSessionIDs(accountIdentifier: String) async throws -> Set<ConnectionSessionID> {
        guard let deletedSessionIDsProvider else { return [] }
        do {
            return try await deletedSessionIDsProvider(accountIdentifier)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return []
        }
    }

    /// 対象車両の属性を反映した PID 定義マップを読み込みます。
    ///
    /// 責務: 型式・年式・VIN・変速機区分に適合する PID 定義マップを返します。
    private func loadDefinitionMap(for vehicle: VehicleProfile) throws -> [OBDPIDRequest: OBDPIDDefinition] {
        let context = AnalysisWorkspaceDefinitionResolver.VehicleContext(vehicle: vehicle)
        return AnalysisWorkspaceDefinitionResolver.definitionLookup(
            from: try definitionRepository.definitions(),
            vehicleContext: context
        )
    }

    /// 指定車両の手動採用元選択辞書を読み込みます。
    ///
    /// 責務: DB 不備時にも解析全体が停止しないよう空辞書へフォールバックします。
    private func loadMetricPreferences(for vehicleID: VehicleID) -> [String: OBDPIDRequest] {
        guard let metricPreferenceRepository,
              let preferences = try? metricPreferenceRepository.preferences(for: vehicleID) else {
            return [:]
        }
        return AnalysisWorkspaceDefinitionResolver.preferenceDictionary(from: preferences)
    }

    /// `nonisolated` な気象・位置リポジトリを `Task.detached` 上で一括取得します。
    ///
    /// 責務: `@MainActor` を占有せず N+1 を避けながら環境スナップショット群と標高速度サマリー群を取得します。
    private func loadAuxiliaryDataOffMainActor(
        accountIdentifier: String,
        sessionIDs: [ConnectionSessionID]
    ) async throws -> (
        snapshotsBySessionID: [ConnectionSessionID: DrivingEnvironmentSnapshot],
        elevationsBySessionID: [ConnectionSessionID: [SessionElevationSpeedSample]]
    ) {
        guard !sessionIDs.isEmpty else { return ([:], [:]) }
        let envRepo = environmentRepository
        let locRepo = locationRepository
        let task = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let snapshots = try envRepo.snapshots(for: sessionIDs, accountIdentifier: accountIdentifier)
            try Task.checkCancellation()
            let elevations = try locRepo.altitudeAndSpeedSummaries(for: sessionIDs)
            return (snapshots, elevations)
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// 指紋照合を行い、再計算が必要な終了済みローカル Raw 保持セッションのみページング読込します。
    ///
    /// 責務: `.removed` / `.empty` / 未終了セッションの不要読込と、定義・採用元一致キャッシュの再読込を回避します。
    private func fetchRawEntriesRequiringRecompute(
        sessions: [ConnectionSession],
        snapshotsBySessionID: [ConnectionSessionID: DrivingEnvironmentSnapshot],
        elevationsBySessionID: [ConnectionSessionID: [SessionElevationSpeedSample]],
        cachedSessions: [ConnectionSessionID: AnalysisCachedSession],
        definitionMap: [OBDPIDRequest: OBDPIDDefinition],
        metricPreferencesDigest: UInt64,
        requiredRequests: Set<OBDPIDRequest>
    ) async throws -> (
        reusedSessions: [ConnectionSessionID: AnalysisCachedSession],
        rawEntriesBySessionID: [ConnectionSessionID: [ConnectionSessionRawLogEntry]]
    ) {
        var reused: [ConnectionSessionID: AnalysisCachedSession] = [:]
        var rawEntriesBySessionID: [ConnectionSessionID: [ConnectionSessionRawLogEntry]] = [:]

        for session in sessions {
            try Task.checkCancellation()
            if let cached = cachedSessions[session.id] {
                let defDigest = AnalysisWorkspaceDefinitionResolver.definitionDigest(
                    for: cached.observedPIDRequests.union(requiredRequests),
                    definitions: definitionMap
                )
                let fingerprint = AnalysisSessionFingerprint(
                    session: session,
                    snapshot: snapshotsBySessionID[session.id],
                    elevationSampleCount: elevationsBySessionID[session.id]?.count ?? 0,
                    definitionDigest: defDigest,
                    metricPreferencesDigest: metricPreferencesDigest
                )
                if AnalysisCacheReusePolicy.canReuseWorkspaceCache(
                    cachedFingerprint: cached.fingerprint,
                    currentFingerprint: fingerprint
                ) {
                    let isEvictedReuse = fingerprint.rawLocalState == .removed
                        && (cached.fingerprint.rawLocalState == .available || cached.isPrecomputedCacheReused)
                    reused[session.id] = cached.reused(with: session, isPrecomputedCacheReused: isEvictedReuse)
                    continue
                }
            }
            if session.endedAt != nil && session.rawLogSummary.localState == .available {
                rawEntriesBySessionID[session.id] = try await fetchPagedRawEntries(
                    for: session.id,
                    matching: requiredRequests
                )
            } else {
                rawEntriesBySessionID[session.id] = []
            }
        }
        return (reused, rawEntriesBySessionID)
    }

    /// 1 セッション分の必要 PID のみカーソルページングと `Task.yield()` で分割取得します。
    ///
    /// 責務: `entries(for:matching:after:limit:)`（`rawLogBatchSize = 512`）を使い動的抽出対象集合で取得します。
    private func fetchPagedRawEntries(
        for sessionID: ConnectionSessionID,
        matching requiredRequests: Set<OBDPIDRequest>
    ) async throws -> [ConnectionSessionRawLogEntry] {
        var collected: [ConnectionSessionRawLogEntry] = []
        var lastSequence: Int64?
        while true {
            try Task.checkCancellation()
            let page = try rawLogRepository.entries(
                for: sessionID,
                matching: requiredRequests,
                after: lastSequence,
                limit: rawLogBatchSize
            )
            guard let newLast = page.last?.sequence else { break }
            collected.append(contentsOf: page)
            if let prev = lastSequence, newLast <= prev { break }
            lastSequence = newLast
            await Task.yield()
        }
        return collected
    }

    /// 取得した Raw ログ・環境・位置からセッション中間キャッシュをバックグラウンド構築します。
    ///
    /// 責務: 数式デコード・時系列整列・重複排除・電装サンプル抽出を `Task.detached` で実行します。
    private func buildCachedSessionsOffMainActor(
        sessions: [ConnectionSession],
        reusedSessions: [ConnectionSessionID: AnalysisCachedSession],
        rawEntriesBySessionID: [ConnectionSessionID: [ConnectionSessionRawLogEntry]],
        snapshotsBySessionID: [ConnectionSessionID: DrivingEnvironmentSnapshot],
        elevationsBySessionID: [ConnectionSessionID: [SessionElevationSpeedSample]],
        definitionMap: [OBDPIDRequest: OBDPIDDefinition],
        metricPreferences: [String: OBDPIDRequest],
        metricPreferencesDigest: UInt64,
        requiredRequests: Set<OBDPIDRequest> = []
    ) async throws -> [ConnectionSessionID: AnalysisCachedSession] {
        let eval = evaluator
        let task = Task.detached(priority: .userInitiated) { () throws -> [ConnectionSessionID: AnalysisCachedSession] in
            var updated = reusedSessions
            for session in sessions {
                try Task.checkCancellation()
                if updated[session.id] != nil { continue }
                let rawEntries = rawEntriesBySessionID[session.id] ?? []
                let snapshot = snapshotsBySessionID[session.id]
                let elevations = elevationsBySessionID[session.id] ?? []
                updated[session.id] = AnalysisSessionCacheBuilder.makeCachedSession(
                    session: session,
                    rawEntries: rawEntries,
                    snapshot: snapshot,
                    elevations: elevations,
                    definitions: definitionMap,
                    evaluator: eval,
                    metricPreferences: metricPreferences,
                    metricPreferencesDigest: metricPreferencesDigest,
                    requiredRequests: requiredRequests
                )
            }
            return updated
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// セッション群から判明している最新の累積走行距離（km）を取り出します。
    ///
    /// 責務: 整備次回目安の残り距離計算へ渡す現在オドメーター代表値を求めます。
    private func latestOdometerKilometers(from sessions: [ConnectionSession]) -> Double? {
        sessions
            .compactMap { $0.endingOdometerKilometers ?? $0.startingOdometerKilometers }
            .filter { $0.isFinite && $0 >= 0 }
            .max()
    }
}
