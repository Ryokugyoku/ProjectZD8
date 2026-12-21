import Foundation
import ZD8Domain

/// 車両単位の蓄積セッション・Raw ログ・環境スナップショット・整備記録を統合読込するユースケースです。
struct LoadVehicleConditionSummaryUseCase {
    /// 車両総括の読込で発生し得る既知エラーです。
    nonisolated enum LoadError: Error, Equatable, Sendable {
        /// 対象車両が存在しないか削除済みです。
        case vehicleNotFound
    }

    /// セッション観察キャッシュの再利用可否を判定するための指紋です。
    nonisolated struct SessionFingerprint: Equatable, Sendable {
        /// セッションの安定識別子です。
        let sessionID: ConnectionSessionID
        /// セッション終了日時です。
        let endedAt: Date?
        /// セッション終了理由です。
        let endReason: ConnectionSessionEndReason?
        /// 中断確認のユーザー判定結果です。
        let stopReviewDecision: ConnectionSessionStopReviewDecision?
        /// 車両情報の更新日時です。
        let vehicleUpdatedAt: Date?
        /// 記録された走行距離（km）です。
        let recordedDistanceKilometers: Double?
        /// Raw ログの記録件数です。
        let rawRecordCount: Int64
        /// Raw ログの現在端末保管状態です。
        let rawLocalState: ConnectionSessionLocalRawState
        /// 関連する走行環境スナップショットの取得日時です。
        let environmentFetchedAt: Date?
        /// 関連する走行環境スナップショットのサンプル件数です。
        let environmentSampleCount: Int

        /// セッション概要と環境スナップショットからキャッシュ指紋を生成します。
        ///
        /// 責務: Raw 再読込や観察再計算が必要となる状態変化を漏れなく指紋へ固定します。
        init(session: ConnectionSession, snapshot: DrivingEnvironmentSnapshot?) {
            self.sessionID = session.id
            self.endedAt = session.endedAt
            self.endReason = session.endReason
            self.stopReviewDecision = session.stopReviewDecision
            self.vehicleUpdatedAt = session.vehicleUpdatedAt
            self.recordedDistanceKilometers = session.recordedDistanceKilometers
            self.rawRecordCount = session.rawLogSummary.recordCount
            self.rawLocalState = session.rawLogSummary.localState
            self.environmentFetchedAt = snapshot?.fetchedAt
            self.environmentSampleCount = snapshot?.samples.count ?? 0
        }
    }

    /// セッションごとの指紋と決定論的観察結果のキャッシュ要素です。
    nonisolated struct CachedSession: Equatable, Sendable {
        /// 再利用判定に使用するセッション指紋です。
        let fingerprint: SessionFingerprint
        /// セッションメタ情報と単一観察結果の組です。
        let entry: VehicleTelemetrySessionEntry
    }

    /// 車両総括の読込・集計結果と再利用可能なキャッシュ一式です。
    nonisolated struct Output: Equatable, Sendable {
        /// 対象車両の最新プロフィールです。
        let vehicleProfile: VehicleProfile
        /// 環境フィルタ適用済みの車両総括プロファイルです。
        let profile: VehiclePerformanceProfile
        /// セッション ID ごとの指紋・観察キャッシュです。
        let cachedSessions: [ConnectionSessionID: CachedSession]
        /// 対象車両の有効な整備記録一覧です。
        let maintenanceRecords: [MaintenanceRecord]
    }

    /// 登録車両を取得するリポジトリです（`@MainActor`）。
    private let vehicleRepository: any VehicleRepository
    /// 接続セッション一覧を取得するリポジトリです（`@MainActor`）。
    private let sessionRepository: any ConnectionSessionRepository
    /// 未デコード Raw ログを取得するリポジトリです（`@MainActor`）。
    private let rawLogRepository: any ConnectionSessionRawLogRepository
    /// PID 変換定義を取得するリポジトリです（`@MainActor`）。
    private let definitionRepository: any OBDPIDDefinitionRepository
    /// 走行環境スナップショットを取得するリポジトリです（`nonisolated`）。
    private let environmentRepository: any DrivingEnvironmentSnapshotRepository
    /// 整備記録を取得するリポジトリです（`nonisolated`）。
    private let maintenanceRepository: any MaintenanceRecordRepository
    /// クラウド削除済みセッション ID を任意で提供するクロージャです。
    private let deletedSessionIDsProvider: (@MainActor (String) async throws -> Set<ConnectionSessionID>)?
    /// Raw ログデコード用の数式評価器です。
    private let evaluator: OBDPIDFormulaEvaluator
    /// 単一セッション観察構築ポリシーです。
    private let observationPolicy: SessionTelemetryObservationPolicy
    /// 車両総括統合ポリシーです。
    private let profilePolicy: VehiclePerformanceProfilePolicy
    /// 1 ページあたりに読み込む Raw ログ件数です。
    private let rawLogBatchSize: Int
    /// 経過日数算出等に用いる現在時刻クロージャです。
    private let now: @Sendable () -> Date

    /// 必要なリポジトリ群とポリシーを注入して生成します。
    ///
    /// 責務: 車両・セッション・Raw・PID定義・環境・整備の各境界と決定論ポリシーを固定します。
    init(
        vehicleRepository: any VehicleRepository,
        sessionRepository: any ConnectionSessionRepository,
        rawLogRepository: any ConnectionSessionRawLogRepository,
        definitionRepository: any OBDPIDDefinitionRepository,
        environmentRepository: any DrivingEnvironmentSnapshotRepository,
        maintenanceRepository: any MaintenanceRecordRepository,
        deletedSessionIDsProvider: (@MainActor (String) async throws -> Set<ConnectionSessionID>)? = nil,
        evaluator: OBDPIDFormulaEvaluator = .init(),
        observationPolicy: SessionTelemetryObservationPolicy = .init(),
        profilePolicy: VehiclePerformanceProfilePolicy = .init(),
        rawLogBatchSize: Int = 512,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.vehicleRepository = vehicleRepository
        self.sessionRepository = sessionRepository
        self.rawLogRepository = rawLogRepository
        self.definitionRepository = definitionRepository
        self.environmentRepository = environmentRepository
        self.maintenanceRepository = maintenanceRepository
        self.deletedSessionIDsProvider = deletedSessionIDsProvider
        self.evaluator = evaluator
        self.observationPolicy = observationPolicy
        self.profilePolicy = profilePolicy
        self.rawLogBatchSize = max(1, rawLogBatchSize)
        self.now = now
    }

    /// 指定車両のデータを読み込み、キャッシュ指紋を突合して車両総括プロファイルを構築します。
    ///
    /// 責務: `@MainActor` リポジトリからページング取得した値を `Task.detached` へ渡し、安全かつ高効率に総括を構築します。
    /// - Parameters:
    ///   - vehicleID: 対象の登録車両 ID。
    ///   - accountIdentifier: 所有する Apple アカウント識別子。
    ///   - environmentFilter: 適用する走行環境フィルタ。
    ///   - cachedSessions: セッション単位の既存観察キャッシュ。
    /// - Returns: 車両プロフィール・総括プロファイル・更新済みキャッシュ一式。
    func execute(
        vehicleID: VehicleID,
        accountIdentifier: String,
        environmentFilter: EnvironmentConditionFilter = .all,
        cachedSessions: [ConnectionSessionID: CachedSession] = [:]
    ) async throws -> Output {
        try Task.checkCancellation()
        let vehicle = try await loadActiveVehicle(vehicleID: vehicleID, accountIdentifier: accountIdentifier)
        try Task.checkCancellation()

        let deletedIDs = try await loadDeletedSessionIDs(accountIdentifier: accountIdentifier)
        let vehicleSessions = try sessionRepository.sessions(for: accountIdentifier).filter { session in
            session.vehicle?.id == vehicleID && !deletedIDs.contains(session.id)
        }
        let definitionMap = try loadDefinitionMap()
        try Task.checkCancellation()

        let auxiliary = try await loadAuxiliaryDataOffMainActor(
            vehicleID: vehicleID,
            accountIdentifier: accountIdentifier,
            sessionIDs: vehicleSessions.map(\.id)
        )
        try Task.checkCancellation()

        let rawFetchResult = try await fetchRawEntriesRequiringRecompute(
            sessions: vehicleSessions,
            snapshotsBySessionID: auxiliary.snapshotsBySessionID,
            cachedSessions: cachedSessions
        )
        try Task.checkCancellation()

        return try await buildOutputOffMainActor(
            vehicle: vehicle,
            sessions: vehicleSessions,
            reusedSessions: rawFetchResult.reusedSessions,
            rawEntriesBySessionID: rawFetchResult.rawEntriesBySessionID,
            snapshotsBySessionID: auxiliary.snapshotsBySessionID,
            definitionMap: definitionMap,
            maintenanceRecords: auxiliary.maintenanceRecords,
            environmentFilter: environmentFilter
        )
    }

    /// 既存キャッシュと整備記録を使って、I/O なしで環境フィルタ別の総括プロファイルを再構築します。
    ///
    /// 責務: 環境フィルタ切替時にバックグラウンドスレッドで `VehiclePerformanceProfilePolicy` のみを再実行します。
    /// - Parameters:
    ///   - vehicle: 対象の登録車両プロフィール。
    ///   - cachedSessions: セッション観察キャッシュ。
    ///   - maintenanceRecords: 読み込み済みの有効整備記録。
    ///   - environmentFilter: 新しく適用する環境フィルタ。
    /// - Returns: 再集計された車両総括プロファイル。キャンセル時は `nil`。
    func rebuildProfile(
        vehicle: VehicleProfile,
        cachedSessions: [ConnectionSessionID: CachedSession],
        maintenanceRecords: [MaintenanceRecord],
        environmentFilter: EnvironmentConditionFilter
    ) async -> VehiclePerformanceProfile? {
        let entries = Array(cachedSessions.values.map(\.entry))
        let policy = profilePolicy
        let referenceDate = now()
        let task = Task.detached(priority: .userInitiated) { () -> VehiclePerformanceProfile? in
            guard !Task.isCancelled else { return nil }
            return policy.build(
                vehicle: vehicle,
                entries: entries,
                maintenanceRecords: maintenanceRecords,
                environmentFilter: environmentFilter,
                referenceDate: referenceDate
            )
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// 削除墓石を除いた対象車両をメインアクター上で読み込みます。
    ///
    /// 責務: `@MainActor` な `VehicleRepository` から有効車両を解決し、不在・削除済みの場合はエラーを送出します。
    private func loadActiveVehicle(
        vehicleID: VehicleID,
        accountIdentifier: String
    ) async throws -> VehicleProfile {
        let vehicles = try await vehicleRepository.loadVehicles(for: accountIdentifier)
        guard let vehicle = vehicles.first(where: { $0.id == vehicleID && $0.deletedAt == nil }) else {
            throw LoadError.vehicleNotFound
        }
        return vehicle
    }

    /// 削除済みセッション ID 集合を安全に取得します。
    ///
    /// 責務: 削除マーカー取得プロバイダ設定時のみ参照し、オフライン等の取得失敗では本体読込を阻害せず空集合を返します。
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

    /// 登録済み PID 定義を Service/PID マップとして読み込みます。
    ///
    /// 責務: `@MainActor` な `OBDPIDDefinitionRepository` から値域・数式検証用の定義辞書を構築します。
    private func loadDefinitionMap() throws -> [OBDPIDRequest: OBDPIDDefinition] {
        let definitions = try definitionRepository.definitions()
        return Dictionary(
            definitions.map { (OBDPIDRequest(service: $0.service, pid: $0.pid), $0) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// `nonisolated` な環境・整備リポジトリをバックグラウンドで読み込みます。
    ///
    /// 責務: `@MainActor` を占有せずに環境スナップショット群と削除済み除外済み整備記録を取得します。
    private func loadAuxiliaryDataOffMainActor(
        vehicleID: VehicleID,
        accountIdentifier: String,
        sessionIDs: [ConnectionSessionID]
    ) async throws -> (snapshotsBySessionID: [ConnectionSessionID: DrivingEnvironmentSnapshot], maintenanceRecords: [MaintenanceRecord]) {
        let envRepo = environmentRepository
        let maintRepo = maintenanceRepository
        let task = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            var snapshots: [ConnectionSessionID: DrivingEnvironmentSnapshot] = [:]
            for sessionID in sessionIDs {
                try Task.checkCancellation()
                if let snapshot = try envRepo.snapshot(for: sessionID, accountIdentifier: accountIdentifier) {
                    snapshots[sessionID] = snapshot
                }
            }
            try Task.checkCancellation()
            let allRecords = try await maintRepo.records(for: accountIdentifier)
            let activeRecords = allRecords.filter { $0.vehicleID == vehicleID && $0.deletedAt == nil }
            return (snapshots, activeRecords)
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// 指紋突合を行い、再計算が必要な終了済みローカル Raw 保持セッションのみページング取得します。
    ///
    /// 責務: キャッシュ一致セッションの Raw 読込を回避しつつ、`entries(for:after:limit:)` + `Task.yield()` で分割取得します。
    private func fetchRawEntriesRequiringRecompute(
        sessions: [ConnectionSession],
        snapshotsBySessionID: [ConnectionSessionID: DrivingEnvironmentSnapshot],
        cachedSessions: [ConnectionSessionID: CachedSession]
    ) async throws -> (reusedSessions: [ConnectionSessionID: CachedSession], rawEntriesBySessionID: [ConnectionSessionID: [ConnectionSessionRawLogEntry]]) {
        var reused: [ConnectionSessionID: CachedSession] = [:]
        var rawEntriesBySessionID: [ConnectionSessionID: [ConnectionSessionRawLogEntry]] = [:]

        for session in sessions {
            try Task.checkCancellation()
            let fingerprint = SessionFingerprint(session: session, snapshot: snapshotsBySessionID[session.id])
            if let cached = cachedSessions[session.id], cached.fingerprint == fingerprint {
                reused[session.id] = cached
                continue
            }
            if session.endedAt != nil && session.rawLogSummary.localState == .available {
                rawEntriesBySessionID[session.id] = try await fetchPagedRawEntries(for: session.id)
            } else {
                rawEntriesBySessionID[session.id] = []
            }
        }
        return (reused, rawEntriesBySessionID)
    }

    /// 1 セッション分の Raw ログをカーソルページングと `Task.yield()` で取得します。
    ///
    /// 責務: `@MainActor` な `ConnectionSessionRawLogRepository` を小分けに呼び出しメインスレッドの長時間占有を防ぎます。
    private func fetchPagedRawEntries(for sessionID: ConnectionSessionID) async throws -> [ConnectionSessionRawLogEntry] {
        var collected: [ConnectionSessionRawLogEntry] = []
        var lastSequence: Int64?
        while true {
            try Task.checkCancellation()
            let page = try rawLogRepository.entries(
                for: sessionID,
                after: lastSequence,
                limit: rawLogBatchSize
            )
            guard !page.isEmpty else { break }
            collected.append(contentsOf: page)
            lastSequence = page.last?.sequence
            await Task.yield()
        }
        return collected
    }

    /// Raw デコード・単一セッション観察・車両総括プロファイル構築をバックグラウンドで実行します。
    ///
    /// 責務: `Sendable` 値配列のみを受け取り、`Task.detached` 上で決定論的集計を完了します。
    private func buildOutputOffMainActor(
        vehicle: VehicleProfile,
        sessions: [ConnectionSession],
        reusedSessions: [ConnectionSessionID: CachedSession],
        rawEntriesBySessionID: [ConnectionSessionID: [ConnectionSessionRawLogEntry]],
        snapshotsBySessionID: [ConnectionSessionID: DrivingEnvironmentSnapshot],
        definitionMap: [OBDPIDRequest: OBDPIDDefinition],
        maintenanceRecords: [MaintenanceRecord],
        environmentFilter: EnvironmentConditionFilter
    ) async throws -> Output {
        let eval = evaluator
        let obsPolicy = observationPolicy
        let profPolicy = profilePolicy
        let referenceDate = now()

        let task = Task.detached(priority: .userInitiated) { () throws -> Output in
            var updatedCache = reusedSessions
            for session in sessions {
                try Task.checkCancellation()
                if updatedCache[session.id] != nil {
                    continue
                }
                let rawEntries = rawEntriesBySessionID[session.id] ?? []
                let snapshot = snapshotsBySessionID[session.id]
                let observation = Self.buildObservation(
                    session: session,
                    rawEntries: rawEntries,
                    snapshot: snapshot,
                    definitions: definitionMap,
                    evaluator: eval,
                    observationPolicy: obsPolicy
                )
                let fingerprint = SessionFingerprint(session: session, snapshot: snapshot)
                updatedCache[session.id] = CachedSession(
                    fingerprint: fingerprint,
                    entry: VehicleTelemetrySessionEntry(session: session, observation: observation)
                )
            }
            try Task.checkCancellation()
            let entries = sessions.compactMap { updatedCache[$0.id]?.entry }
            let profile = profPolicy.build(
                vehicle: vehicle,
                entries: entries,
                maintenanceRecords: maintenanceRecords,
                environmentFilter: environmentFilter,
                referenceDate: referenceDate
            )
            return Output(
                vehicleProfile: vehicle,
                profile: profile,
                cachedSessions: updatedCache,
                maintenanceRecords: maintenanceRecords
            )
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// 1 セッション分の Raw ログをデコードし、`SessionTelemetryObservationPolicy` へ渡して観察結果を構築します。
    ///
    /// 責務: 既存ポリシーの値域検証・未デコード除外規則を再利用し、二重実装を排除して観察結果を確定します。
    nonisolated private static func buildObservation(
        session: ConnectionSession,
        rawEntries: [ConnectionSessionRawLogEntry],
        snapshot: DrivingEnvironmentSnapshot?,
        definitions: [OBDPIDRequest: OBDPIDDefinition],
        evaluator: OBDPIDFormulaEvaluator,
        observationPolicy: SessionTelemetryObservationPolicy
    ) -> SessionTelemetryObservation {
        let samples = rawEntries.map { entry in
            makeSampleInput(entry: entry, definitions: definitions, evaluator: evaluator)
        }
        return observationPolicy.observe(
            samples: samples,
            sessionID: session.id,
            startedAt: session.startedAt,
            endedAt: session.endedAt,
            distanceKilometers: session.recordedDistanceKilometers,
            isInterrupted: session.status == .interrupted,
            environmentSnapshot: snapshot
        )
    }

    /// 1 件の Raw ログを定義照合・数式評価済みの `SessionTelemetrySampleInput` へ変換します。
    ///
    /// 責務: `isDecodable` と `minimumValue` / `maximumValue` を引き継ぎ、範囲外・非有限値・未デコードの 0 埋めを防止します。
    nonisolated private static func makeSampleInput(
        entry: ConnectionSessionRawLogEntry,
        definitions: [OBDPIDRequest: OBDPIDDefinition],
        evaluator: OBDPIDFormulaEvaluator
    ) -> SessionTelemetrySampleInput {
        let request = OBDPIDRequest(service: entry.service, pid: entry.pid)
        guard let definition = definitions[request] else {
            return SessionTelemetrySampleInput(
                sequence: entry.sequence,
                observedAt: entry.observedAt,
                request: request,
                value: nil,
                isDecodable: false
            )
        }
        guard definition.isDecodable else {
            return SessionTelemetrySampleInput(
                sequence: entry.sequence,
                observedAt: entry.observedAt,
                request: request,
                nameKey: definition.nameKey,
                value: nil,
                unit: definition.unit,
                vehicleModelCode: definition.vehicleModelCode,
                minimumValue: definition.minimumValue,
                maximumValue: definition.maximumValue,
                isDecodable: false
            )
        }
        let decodedValue = try? evaluator.evaluate(definition, bytes: entry.payload)
        return SessionTelemetrySampleInput(
            sequence: entry.sequence,
            observedAt: entry.observedAt,
            request: request,
            nameKey: definition.nameKey,
            value: decodedValue,
            unit: definition.unit,
            vehicleModelCode: definition.vehicleModelCode,
            minimumValue: definition.minimumValue,
            maximumValue: definition.maximumValue,
            isDecodable: true
        )
    }
}
