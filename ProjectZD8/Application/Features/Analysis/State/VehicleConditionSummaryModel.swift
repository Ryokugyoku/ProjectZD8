import Foundation
import Observation
import ZD8Domain

/// 車両コンディション・性能総括の状態遷移・指紋キャッシュ・世代管理を統括するモデルです。
@MainActor @Observable
final class VehicleConditionSummaryModel {
    /// 画面へ公開する車両コンディション総括状態です。
    private(set) var state: VehicleConditionSummaryState
    /// セッション・Raw・環境・整備を統合読込するユースケースです。
    @ObservationIgnored private let loadSummary: LoadVehicleConditionSummaryUseCase
    /// オンデバイス AI 車両総括を生成するポートです（未注入時は `nil`）。
    @ObservationIgnored let narrativePort: (any SessionAnalysisNarrativePort)?
    /// 現在の認証済み Apple アカウント識別子です。
    @ObservationIgnored private(set) var accountIdentifier: String?
    /// アカウント切替ごとに更新し、古い世代の非同期結果を破棄するための世代番号です。
    @ObservationIgnored private(set) var accountGeneration: UInt = 0
    /// 読込・再集計ごとに更新し、古いタスク結果を破棄するための世代番号です。
    @ObservationIgnored private(set) var loadGeneration: UInt = 0
    /// AI サマリー生成の開始・中断ごとに更新する世代番号です。
    @ObservationIgnored var narrativeGeneration: UInt = 0
    /// 現在実行中のデータ読込または再フィルタリングタスクです。
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    /// 現在実行中の AI サマリー生成タスクです。
    @ObservationIgnored var narrativeTask: Task<Void, Never>?
    /// 車両 ID ごとのセッション指紋・観察結果キャッシュです。
    @ObservationIgnored private var cachedSessionsByVehicle: [VehicleID: [ConnectionSessionID: LoadVehicleConditionSummaryUseCase.CachedSession]] = [:]
    /// 車両 ID ごとの有効整備記録キャッシュです（環境フィルタ再集計用）。
    @ObservationIgnored private var cachedMaintenanceByVehicle: [VehicleID: [MaintenanceRecord]] = [:]

    /// 初期状態と依存ユースケース・任意の AI 生成ポートを注入して生成します。
    ///
    /// 責務: 車両総括の状態管理とデータ読込・任意 AI 要約生成境界を固定します。
    init(
        state: VehicleConditionSummaryState = VehicleConditionSummaryState(),
        loadSummary: LoadVehicleConditionSummaryUseCase,
        narrativePort: (any SessionAnalysisNarrativePort)? = nil
    ) {
        self.state = state
        self.loadSummary = loadSummary
        self.narrativePort = narrativePort
    }

    /// 実行中の読込タスクおよび AI サマリー生成タスクを破棄します。
    deinit {
        loadTask?.cancel()
        narrativeTask?.cancel()
        narrativeGeneration &+= 1
    }

    /// 画面操作やライフサイクル通知を状態遷移へ適用します。
    ///
    /// 責務: アカウント変更・車両選択・環境フィルタ切替・更新・AI要求・終了の各操作を処理します。
    /// - Parameter action: 適用する型付き操作。
    func send(_ action: VehicleConditionSummaryAction) {
        switch action {
        case let .accountIdentifierChanged(identifier): activateAccount(identifier)
        case let .vehicleSelected(vehicleID): selectVehicle(vehicleID)
        case let .environmentFilterChanged(filter): changeEnvironmentFilter(filter)
        case .refreshRequested: refreshCurrentVehicle()
        case let .dataChanged(vehicleID): handleDataChanged(for: vehicleID)
        case .narrativeRequested: requestNarrative()
        case .dismissed: dismiss()
        }
    }

    /// 実行中の読込処理および AI サマリー生成処理が終わるまで待機します。テスト用です。
    ///
    /// 責務: `loadTask` と `narrativeTask` の両方が完了するまで順に待機します。
    func waitUntilIdle() async {
        while true {
            if let task = loadTask {
                await task.value
                continue
            }
            if let task = narrativeTask {
                await task.value
                continue
            }
            return
        }
    }

    /// アカウント切替時に実行中タスク・世代・キャッシュ・公開状態を完全にリセットします。
    ///
    /// 責務: 前アカウントの残存非同期処理やキャッシュが次アカウントへ漏洩するのを防ぎます。
    private func activateAccount(_ identifier: String?) {
        let normalized = identifier?.isEmpty == true ? nil : identifier
        guard normalized != accountIdentifier else { return }
        accountIdentifier = normalized
        loadTask?.cancel()
        loadTask = nil
        resetNarrativeWork()
        loadGeneration &+= 1
        accountGeneration &+= 1
        clearAllCaches()
        state = VehicleConditionSummaryState()
    }

    /// 指定車両の総括読込を開始します（同一車両の再表示時はキャッシュ突合付き更新を行います）。
    ///
    /// 責務: 未読込または別車両なら初回読込、既読込車両の再選択時はリフレッシュ読込を起動します。
    private func selectVehicle(_ vehicleID: VehicleID) {
        guard accountIdentifier != nil else { return }
        if state.selectedVehicleID == vehicleID {
            guard state.phase != .loading && !state.isRefreshing else { return }
            beginLoading(vehicleID: vehicleID, isRefresh: state.phase == .loaded)
        } else {
            beginLoading(vehicleID: vehicleID, isRefresh: false)
        }
    }

    /// 走行環境フィルタを更新し、既存キャッシュがあれば即座に再集計を実行します。
    ///
    /// 責務: `.loaded` 時は既存セッション観察キャッシュから I/O なしで再フィルタリングし、AI サマリーを更新します。
    private func changeEnvironmentFilter(_ filter: EnvironmentConditionFilter) {
        guard state.environmentFilter != filter else { return }
        state.environmentFilter = filter
        guard accountIdentifier != nil,
              state.phase == .loaded,
              let vehicleID = state.selectedVehicleID,
              let vehicleProfile = state.vehicleProfile,
              let cachedSessions = cachedSessionsByVehicle[vehicleID],
              let maintenance = cachedMaintenanceByVehicle[vehicleID] else {
            return
        }
        beginFilterRebuild(
            vehicleID: vehicleID,
            vehicleProfile: vehicleProfile,
            cachedSessions: cachedSessions,
            maintenance: maintenance,
            filter: filter
        )
    }

    /// 選択中車両の最新データ再読込を開始します。
    ///
    /// 責務: 指紋突合を伴うデータ再取得を実行します。
    private func refreshCurrentVehicle() {
        guard accountIdentifier != nil, let vehicleID = state.selectedVehicleID else { return }
        beginLoading(vehicleID: vehicleID, isRefresh: state.phase == .loaded)
    }

    /// 外部からのデータ変更通知を受け、該当キャッシュを無効化して必要時に再読込します。
    ///
    /// 責務: 車両・セッション・整備・同期完了後のキャッシュ陳腐化を防ぎます。
    private func handleDataChanged(for targetVehicleID: VehicleID?) {
        if let targetVehicleID {
            cachedSessionsByVehicle.removeValue(forKey: targetVehicleID)
            cachedMaintenanceByVehicle.removeValue(forKey: targetVehicleID)
        } else {
            clearAllCaches()
        }
        guard accountIdentifier != nil,
              let currentVehicleID = state.selectedVehicleID,
              state.phase != .idle else {
            return
        }
        if targetVehicleID == nil || targetVehicleID == currentVehicleID {
            beginLoading(vehicleID: currentVehicleID, isRefresh: state.phase == .loaded)
        }
    }

    /// 車両総括の読込タスクを二重世代管理付きで開始します。
    ///
    /// 責務: 既存タスクの停止・世代更新・読込状態の初期化を行い、バックグラウンド集計を起動します。
    private func beginLoading(vehicleID: VehicleID, isRefresh: Bool) {
        guard let accountID = accountIdentifier else { return }
        loadTask?.cancel()
        loadGeneration &+= 1
        resetNarrativeWork()

        let expectedAccountGeneration = accountGeneration
        let expectedLoadGeneration = loadGeneration
        let initialFilter = isRefresh ? state.environmentFilter : .all
        if !isRefresh {
            state = VehicleConditionSummaryState(
                phase: .loading,
                selectedVehicleID: vehicleID,
                environmentFilter: initialFilter
            )
        } else {
            state.isRefreshing = true
            state.failureKey = nil
        }

        let existingCache = cachedSessionsByVehicle[vehicleID] ?? [:]
        loadTask = Task { [weak self] in
            await self?.runLoading(
                vehicleID: vehicleID,
                accountIdentifier: accountID,
                initialFilter: initialFilter,
                existingCache: existingCache,
                expectedAccountGeneration: expectedAccountGeneration,
                expectedLoadGeneration: expectedLoadGeneration
            )
        }
    }

    /// ユースケース実行と最新フィルタ確認を行い、結果を公開状態へ反映します。
    ///
    /// 責務: 非同期境界ごとに世代と対象車両一致を検証し、古い結果を破棄しつつ状態を確定します。
    private func runLoading(
        vehicleID: VehicleID,
        accountIdentifier: String,
        initialFilter: EnvironmentConditionFilter,
        existingCache: [ConnectionSessionID: LoadVehicleConditionSummaryUseCase.CachedSession],
        expectedAccountGeneration: UInt,
        expectedLoadGeneration: UInt
    ) async {
        defer {
            if loadGeneration == expectedLoadGeneration {
                loadTask = nil
            }
        }
        await Task.yield()
        guard isCurrentLoad(vehicleID: vehicleID, accountGeneration: expectedAccountGeneration, loadGeneration: expectedLoadGeneration) else {
            return
        }
        do {
            let output = try await loadSummary.execute(
                vehicleID: vehicleID,
                accountIdentifier: accountIdentifier,
                environmentFilter: initialFilter,
                cachedSessions: existingCache
            )
            await finalizeLoadingOutput(
                output,
                vehicleID: vehicleID,
                initialFilter: initialFilter,
                expectedAccountGeneration: expectedAccountGeneration,
                expectedLoadGeneration: expectedLoadGeneration
            )
        } catch is CancellationError {
            return
        } catch {
            guard isCurrentLoad(vehicleID: vehicleID, accountGeneration: expectedAccountGeneration, loadGeneration: expectedLoadGeneration) else {
                return
            }
            applyFailure(for: error)
        }
    }

    /// 読込完了後に最新環境フィルタの追従と世代確認を行い、結果を反映します。
    ///
    /// 責務: 読込中に環境フィルタが変わった場合はキャッシュから再集計してから公開状態を確定します。
    private func finalizeLoadingOutput(
        _ output: LoadVehicleConditionSummaryUseCase.Output,
        vehicleID: VehicleID,
        initialFilter: EnvironmentConditionFilter,
        expectedAccountGeneration: UInt,
        expectedLoadGeneration: UInt
    ) async {
        guard isCurrentLoad(vehicleID: vehicleID, accountGeneration: expectedAccountGeneration, loadGeneration: expectedLoadGeneration) else {
            return
        }
        let latestFilter = state.environmentFilter
        var finalProfile = output.profile
        if latestFilter != initialFilter,
           let rebuilt = await loadSummary.rebuildProfile(
               vehicle: output.vehicleProfile,
               cachedSessions: output.cachedSessions,
               maintenanceRecords: output.maintenanceRecords,
               environmentFilter: latestFilter
           ) {
            guard isCurrentLoad(vehicleID: vehicleID, accountGeneration: expectedAccountGeneration, loadGeneration: expectedLoadGeneration) else {
                return
            }
            finalProfile = rebuilt
        }
        applyLoadedOutput(vehicleProfile: output.vehicleProfile, profile: finalProfile, output: output)
    }

    /// キャッシュ済みセッション観察結果から環境フィルタ別にプロファイルを再構築します。
    ///
    /// 責務: フィルタ変更時に既存読込タスクを差し替え、世代一致時のみプロファイル更新と AI 生成起動を行います。
    private func beginFilterRebuild(
        vehicleID: VehicleID,
        vehicleProfile: VehicleProfile,
        cachedSessions: [ConnectionSessionID: LoadVehicleConditionSummaryUseCase.CachedSession],
        maintenance: [MaintenanceRecord],
        filter: EnvironmentConditionFilter
    ) {
        loadTask?.cancel()
        loadGeneration &+= 1
        resetNarrativeWork()
        state.narrativePhase = .idle

        let expectedAccountGeneration = accountGeneration
        let expectedLoadGeneration = loadGeneration
        loadTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.loadGeneration == expectedLoadGeneration {
                    self.loadTask = nil
                }
            }
            await Task.yield()
            guard self.isCurrentLoad(vehicleID: vehicleID, accountGeneration: expectedAccountGeneration, loadGeneration: expectedLoadGeneration),
                  self.state.environmentFilter == filter else {
                return
            }
            guard let rebuilt = await self.loadSummary.rebuildProfile(
                vehicle: vehicleProfile,
                cachedSessions: cachedSessions,
                maintenanceRecords: maintenance,
                environmentFilter: filter
            ) else {
                return
            }
            guard self.isCurrentLoad(vehicleID: vehicleID, accountGeneration: expectedAccountGeneration, loadGeneration: expectedLoadGeneration),
                  self.state.environmentFilter == filter else {
                return
            }
            self.state.profile = rebuilt
            self.startNarrativeGenerationIfNeeded()
        }
    }

    /// 読込成功結果をキャッシュおよび公開状態へ反映し、必要時に AI 総括生成を起動します。
    ///
    /// 責務: 車両キャッシュの更新・`.loaded` 遷移・任意 AI サマリー起動を一貫して行います。
    private func applyLoadedOutput(
        vehicleProfile: VehicleProfile,
        profile: VehiclePerformanceProfile,
        output: LoadVehicleConditionSummaryUseCase.Output
    ) {
        cachedSessionsByVehicle[vehicleProfile.id] = output.cachedSessions
        cachedMaintenanceByVehicle[vehicleProfile.id] = output.maintenanceRecords
        state.phase = .loaded
        state.vehicleProfile = vehicleProfile
        state.profile = profile
        state.failureKey = nil
        state.isRefreshing = false
        state.narrativePhase = .idle
        startNarrativeGenerationIfNeeded()
    }

    /// 読込失敗状態を公開状態へ反映し、古い結果やリフレッシュ表示を停止します。
    ///
    /// 責務: エラー隠蔽をせず `.failed` と失敗キーを設定し、車両不在時はキャッシュを破棄します。
    private func applyFailure(for error: any Error) {
        let isVehicleNotFound = (error as? LoadVehicleConditionSummaryUseCase.LoadError) == .vehicleNotFound
        if isVehicleNotFound, let vehicleID = state.selectedVehicleID {
            cachedSessionsByVehicle.removeValue(forKey: vehicleID)
            cachedMaintenanceByVehicle.removeValue(forKey: vehicleID)
        }
        state.phase = .failed
        state.vehicleProfile = nil
        state.profile = nil
        state.failureKey = isVehicleNotFound
            ? "analysis.condition.error.vehicle_not_found"
            : "analysis.condition.error.storage"
        state.isRefreshing = false
        state.narrativePhase = .idle
    }

    /// 実行中の読込結果を反映してよい現在の車両・世代であるかを検証します。
    ///
    /// 責務: キャンセル状態・アカウント世代・読込世代・選択車両 ID の全一致を確認します。
    private func isCurrentLoad(
        vehicleID: VehicleID,
        accountGeneration expectedAccountGeneration: UInt,
        loadGeneration expectedLoadGeneration: UInt
    ) -> Bool {
        !Task.isCancelled
            && accountGeneration == expectedAccountGeneration
            && loadGeneration == expectedLoadGeneration
            && state.selectedVehicleID == vehicleID
    }

    /// 保持しているすべての車両セッション・整備キャッシュを破棄します。
    ///
    /// 責務: サインアウト・アカウント切替・画面閉鎖時にメモリ上のキャッシュを空にします。
    private func clearAllCaches() {
        cachedSessionsByVehicle.removeAll()
        cachedMaintenanceByVehicle.removeAll()
    }

    /// AI サマリー生成段階のみを拡張ファイルから更新します。
    ///
    /// 責務: `private(set)` な `state.narrativePhase` を安全に更新します。
    func applyNarrativePhase(_ phase: SessionAnalysisNarrativePhase) {
        state.narrativePhase = phase
    }

    /// 表示終了時にすべての非同期処理とキャッシュを停止・破棄し、状態を初期化します。
    ///
    /// 責務: 画面離脱に伴うバックグラウンド作業の残留を防ぎます。
    private func dismiss() {
        loadTask?.cancel()
        loadTask = nil
        loadGeneration &+= 1
        resetNarrativeWork()
        clearAllCaches()
        state = VehicleConditionSummaryState()
    }
}
