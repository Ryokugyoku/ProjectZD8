import Foundation
import Observation
import ZD8Domain

/// 解析ワークスペース（全 6 系統統合読込・キャッシュ再集計・一括 DL・設定パッチ・世代管理）を統括するモデルです。
@MainActor
@Observable
final class AnalysisWorkspaceModel {
    /// 画面および Presentation が参照する現在状態です。
    var state: AnalysisWorkspaceState
    /// 全 6 系統データの統合読込・再集計ユースケースです。
    @ObservationIgnored let loadWorkspace: LoadAnalysisWorkspaceDataUseCase
    /// 確認アラート見積りおよび 1 セッション排他一括ダウンロードユースケースです。
    @ObservationIgnored let batchDownload: BatchDownloadConnectionSessionRawLogsUseCase?
    /// 解析専用設定を非破壊パッチ保存するユースケースです。
    @ObservationIgnored let updatePreferences: UpdateVehicleAnalysisPreferencesUseCase?
    /// 現在の認証済み Apple アカウント識別子です。
    @ObservationIgnored var accountIdentifier: String?
    /// アカウント切替・強制キャンセルごとに更新する世代番号です。
    @ObservationIgnored var accountGeneration: UInt = 0
    /// 読込・フィルタ再集計ごとに更新する世代番号です。
    @ObservationIgnored var analysisGeneration: UInt = 0
    /// 進行中および終了待機中の非同期タスク集合です（ドレイン保証用）。
    @ObservationIgnored var activeTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored var loadTask: Task<Void, Never>?
    @ObservationIgnored var recomputeTask: Task<Void, Never>?
    @ObservationIgnored var batchDownloadEstimateTask: Task<Void, Never>?
    @ObservationIgnored var batchDownloadTask: Task<Void, Never>?
    @ObservationIgnored var preferencesSaveTask: Task<Void, Never>?
    /// 車両単位の中間セッションキャッシュです。
    @ObservationIgnored var cachedSessionsByVehicle: [VehicleID: [ConnectionSessionID: AnalysisCachedSession]] = [:]
    /// 車両単位の整備統合サマリーキャッシュです。
    @ObservationIgnored var cachedMaintenanceByVehicle: [VehicleID: AnalysisMaintenanceSummary] = [:]
    /// 車両単位の交通規制横断サマリーキャッシュです。
    @ObservationIgnored var cachedRoadRegulationByVehicle: [VehicleID: AnalysisRoadRegulationSummary] = [:]
    /// 車両単位の対応 PID キャッシュです。
    @ObservationIgnored var cachedCapabilitiesByVehicle: [VehicleID: [VehiclePIDCapability]] = [:]
    /// 車両単位の解決済み PID 定義キャッシュです。
    @ObservationIgnored var cachedDefinitionsByVehicle: [VehicleID: [OBDPIDRequest: OBDPIDDefinition]] = [:]
    /// 車両単位の手動採用元設定キャッシュです。
    @ObservationIgnored var cachedMetricPreferencesByVehicle: [VehicleID: [String: OBDPIDRequest]] = [:]

    /// 依存ユースケース群を注入して解析ワークスペースモデルを生成します。
    ///
    /// 責務: 統合読込・一括ダウンロード・解析専用設定パッチ保存の各ユースケースを状態管理へ結び付けます。
    init(
        state: AnalysisWorkspaceState = AnalysisWorkspaceState(),
        loadWorkspace: LoadAnalysisWorkspaceDataUseCase,
        batchDownload: BatchDownloadConnectionSessionRawLogsUseCase? = nil,
        updatePreferences: UpdateVehicleAnalysisPreferencesUseCase? = nil
    ) {
        self.state = state
        self.loadWorkspace = loadWorkspace
        self.batchDownload = batchDownload
        self.updatePreferences = updatePreferences
    }

    /// 実行中のすべての解析・一括ダウンロード・設定保存タスクをキャンセルします。
    deinit {
        activeTasks.values.forEach { $0.cancel() }
    }

    /// 型付き操作を受け取り、状態更新および非同期ワークフローへ振り分けます。
    ///
    /// 責務: アカウント切替・車両選択・フィルタ変更・一括ダウンロード・設定保存の各操作を処理します。
    /// - Parameter action: 実行する操作。
    func send(_ action: AnalysisWorkspaceAction) {
        switch action {
        case let .accountIdentifierChanged(identifier):
            activateAccount(identifier)
        case let .vehicleSelected(vehicleID):
            selectVehicle(vehicleID)
        case let .vehiclesChanged(vehicles):
            handleVehiclesChanged(vehicles)
        case .refreshRequested:
            refreshCurrentVehicle()
        case let .dataChanged(vehicleID):
            handleDataChanged(for: vehicleID)
        case .batchDownloadRequested,
             .batchDownloadConfirmationDismissed,
             .batchDownloadConfirmed,
             .batchDownloadCancelled,
             .batchDownloadErrorDismissed:
            handleBatchDownloadAction(action)
        default:
            handleFilterOrPreferencesAction(action)
        }
    }

    /// 実行中の全非同期作業を同期的にキャンセルし、世代を進めて作業状態を初期化します。
    ///
    /// 責務: 同期メソッド `detachCommonAccountScope()` やアカウント削除開始経路から即座に呼び出せる停止境界を提供します。
    func cancelAllWork() {
        accountGeneration &+= 1
        analysisGeneration &+= 1
        activeTasks.values.forEach { $0.cancel() }
        clearAllCaches()
        state = AnalysisWorkspaceState()
    }

    /// キャンセル済みを含むすべてのインフライト非同期タスクの完全終了を待機します。
    ///
    /// 責務: アカウント削除やサインアウト時の消去処理より前に一括ダウンロード・読込・保存が完全に停止していることを保証します。
    func waitUntilIdle() async {
        while let task = activeTasks.values.first {
            await task.value
        }
    }

    /// アカウント切替時に実行中タスク・世代・キャッシュ・状態をすべてリセットします。
    ///
    /// 責務: 前アカウントのデータや実行中処理が次アカウントへ混入するのを防ぎます。
    private func activateAccount(_ identifier: String?) {
        let normalized = identifier?.isEmpty == true ? nil : identifier
        guard normalized != accountIdentifier else { return }
        cancelAllWork()
        accountIdentifier = normalized
    }

    /// 選択車両を切り替え、必要に応じてデータ読込を開始します。
    ///
    /// 責務: `nil` 選択時は待機状態へ戻し、有効車両選択時はキャッシュ活用または新規読込を起動します。
    private func selectVehicle(_ vehicleID: VehicleID?) {
        guard let vehicleID else {
            loadTask?.cancel()
            recomputeTask?.cancel()
            analysisGeneration &+= 1
            state.selectedVehicleID = nil
            state.vehicleProfile = nil
            state.snapshot = nil
            state.phase = .idle
            state.isRefreshing = false
            state.failureKey = nil
            state.batchDownloadConfirmation = nil
            state.preferencesFailureKey = nil
            return
        }
        guard accountIdentifier != nil else {
            state.selectedVehicleID = vehicleID
            return
        }
        if state.selectedVehicleID == vehicleID {
            guard state.phase != .loading && !state.isRefreshing else { return }
            beginLoading(vehicleID: vehicleID, isRefresh: state.phase == .loaded)
        } else {
            state.filter = .default
            state.batchDownloadConfirmation = nil
            state.preferencesFailureKey = nil
            beginLoading(vehicleID: vehicleID, isRefresh: false)
        }
    }

    /// 車両一覧変更通知を受けて選択候補・車両プロフィールを更新し、削除時は安全にフォールバックします。
    ///
    /// 責務: 選択中車両の削除や解析設定外部更新をワークスペース状態へ整合させます。
    private func handleVehiclesChanged(_ vehicles: [VehicleProfile]) {
        let active = vehicles.filter { $0.deletedAt == nil }
        state.availableVehicles = active
        guard let currentID = state.selectedVehicleID else { return }
        guard let updated = active.first(where: { $0.id == currentID }) else {
            clearCaches(for: currentID)
            selectVehicle(active.first?.id)
            return
        }
        guard updated != state.vehicleProfile else { return }
        state.vehicleProfile = updated
        if state.phase == .loaded {
            recomputeFromMemoryCache(for: updated)
        } else if accountIdentifier != nil && state.phase == .idle {
            beginLoading(vehicleID: currentID, isRefresh: false)
        }
    }

    /// 選択中車両の最新データを再読込します。
    ///
    /// 責務: 手動リフレッシュ時にキャッシュ指紋突合付きで最新データを取得します。
    private func refreshCurrentVehicle() {
        guard accountIdentifier != nil, let vehicleID = state.selectedVehicleID else { return }
        beginLoading(vehicleID: vehicleID, isRefresh: state.phase == .loaded)
    }

    /// 外部からのデータ更新通知に応じて対象車両のキャッシュを無効化し、表示中なら再読込します。
    ///
    /// 責務: 履歴・整備・環境・交通規制・車両の変化を解析画面へ遅延なく反映します。
    private func handleDataChanged(for targetVehicleID: VehicleID?) {
        if let targetVehicleID {
            clearCaches(for: targetVehicleID)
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

    /// 統合データロードタスクを二重世代管理付きで起動します。
    ///
    /// 責務: 既存読込/再集計をキャンセルし、現在世代の統合ロード結果を状態へ反映します。
    func beginLoading(vehicleID: VehicleID, isRefresh: Bool) {
        guard let accountID = accountIdentifier else { return }
        loadTask?.cancel()
        recomputeTask?.cancel()
        analysisGeneration &+= 1
        let expectedAccountGen = accountGeneration
        let expectedAnalysisGen = analysisGeneration

        if !isRefresh {
            state.phase = .loading
            state.selectedVehicleID = vehicleID
            state.snapshot = nil
            state.failureKey = nil
        } else {
            state.isRefreshing = true
            state.failureKey = nil
        }

        let existingCache = cachedSessionsByVehicle[vehicleID] ?? [:]
        let currentFilter = state.filter
        let taskID = UUID()
        let task = Task { [weak self] in
            defer { self?.activeTasks[taskID] = nil }
            await self?.runLoading(
                vehicleID: vehicleID,
                accountIdentifier: accountID,
                filter: currentFilter,
                existingCache: existingCache,
                expectedAccountGen: expectedAccountGen,
                expectedAnalysisGen: expectedAnalysisGen
            )
        }
        activeTasks[taskID] = task
        loadTask = task
    }

    /// 統合ロードユースケースを実行し、世代検証通過後に公開状態とキャッシュを更新します。
    ///
    /// 責務: 古い世代・別車両・キャンセル済み結果を確実に破棄します。
    private func runLoading(
        vehicleID: VehicleID,
        accountIdentifier: String,
        filter: AnalysisWorkspaceFilter,
        existingCache: [ConnectionSessionID: AnalysisCachedSession],
        expectedAccountGen: UInt,
        expectedAnalysisGen: UInt
    ) async {
        defer {
            if analysisGeneration == expectedAnalysisGen { loadTask = nil }
        }
        do {
            let output = try await loadWorkspace.execute(
                vehicleID: vehicleID,
                accountIdentifier: accountIdentifier,
                filter: filter,
                cachedSessions: existingCache
            )
            guard isCurrentAnalysis(
                vehicleID: vehicleID,
                accountGeneration: expectedAccountGen,
                analysisGeneration: expectedAnalysisGen
            ) else { return }
            applyLoadedOutput(output, for: vehicleID)
            if state.filter != filter {
                recomputeFromMemoryCache(for: output.vehicleProfile)
            }
        } catch is CancellationError {
            return
        } catch {
            guard isCurrentAnalysis(
                vehicleID: vehicleID,
                accountGeneration: expectedAccountGen,
                analysisGeneration: expectedAnalysisGen
            ) else { return }
            state.isRefreshing = false
            if state.snapshot == nil { state.phase = .failed }
            state.failureKey = "analysis.workspace.error.load_failed"
        }
    }

    /// 読み込み完了した出力をキャッシュと公開状態へ反映します。
    ///
    /// 責務: 車両・セッション・整備・交通規制・対応 PID・スナップショットを一貫更新します。
    private func applyLoadedOutput(_ output: LoadAnalysisWorkspaceDataUseCase.Output, for vehicleID: VehicleID) {
        cachedSessionsByVehicle[vehicleID] = output.cachedSessions
        cachedMaintenanceByVehicle[vehicleID] = output.maintenanceSummary
        cachedRoadRegulationByVehicle[vehicleID] = output.roadRegulationSummary
        cachedCapabilitiesByVehicle[vehicleID] = output.vehicleCapabilities
        cachedDefinitionsByVehicle[vehicleID] = output.resolvedDefinitions
        cachedMetricPreferencesByVehicle[vehicleID] = output.metricPreferences
        state.vehicleProfile = output.vehicleProfile
        state.availableVehicles = output.availableVehicles
        state.snapshot = output.snapshot
        state.pendingDownloadEstimate = output.snapshot.pendingDownloadEstimate
        state.phase = .loaded
        state.isRefreshing = false
        state.failureKey = nil
    }

    /// 非同期処理の結果反映前にアカウント世代・解析世代・対象車両・キャンセル状態の一致を検証します。
    ///
    /// 責務: 古い非同期タスクによる状態汚染を防止します。
    func isCurrentAnalysis(
        vehicleID: VehicleID,
        accountGeneration expectedAccountGen: UInt,
        analysisGeneration expectedAnalysisGen: UInt
    ) -> Bool {
        !Task.isCancelled
            && accountIdentifier != nil
            && accountGeneration == expectedAccountGen
            && analysisGeneration == expectedAnalysisGen
            && state.selectedVehicleID == vehicleID
    }

    /// 指定車両の全メモリキャッシュを削除します。
    ///
    /// 責務: データ更新や車両削除時に古いキャッシュが残らないよう消去します。
    func clearCaches(for vehicleID: VehicleID) {
        cachedSessionsByVehicle.removeValue(forKey: vehicleID)
        cachedMaintenanceByVehicle.removeValue(forKey: vehicleID)
        cachedRoadRegulationByVehicle.removeValue(forKey: vehicleID)
        cachedCapabilitiesByVehicle.removeValue(forKey: vehicleID)
        cachedDefinitionsByVehicle.removeValue(forKey: vehicleID)
        cachedMetricPreferencesByVehicle.removeValue(forKey: vehicleID)
    }

    /// 全車両のメモリキャッシュを削除します。
    ///
    /// 責務: アカウント切替や全データ更新通知時にキャッシュを全消去します。
    func clearAllCaches() {
        cachedSessionsByVehicle.removeAll()
        cachedMaintenanceByVehicle.removeAll()
        cachedRoadRegulationByVehicle.removeAll()
        cachedCapabilitiesByVehicle.removeAll()
        cachedDefinitionsByVehicle.removeAll()
        cachedMetricPreferencesByVehicle.removeAll()
    }
}
