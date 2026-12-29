/// アプリのルートが保持する、iOSとmacOSで共通のモデル一式です。
///
/// 各モデルは `ApplicationRootAssembly` が1回だけ生成し、モデル間の通知クロージャは同じインスタンスを捕捉します。
@MainActor
struct ApplicationRootModels {
    /// 認証セッションのモデルです。
    let authentication: AuthenticationSessionModel
    /// アカウント設定のモデルです。
    let accountSettings: AccountSettingsModel
    /// 車両管理のモデルです。
    let vehicleManagement: VehicleManagementModel
    /// 整備のモデルです。
    let maintenance: MaintenanceModel
    /// PID継続取得のモデルです。
    let liveTelemetry: LiveTelemetryModel
    /// 接続セッションのライフサイクルのモデルです。
    let connectionSessionLifecycle: ConnectionSessionLifecycleModel
    /// 接続履歴のモデルです。
    let connectionHistory: ConnectionHistoryModel
    /// 保存済みPIDログ解析のモデルです。
    let sessionLogAnalysis: SessionLogAnalysisModel
    /// 車両コンディション・性能総括のモデルです。
    let vehicleConditionSummary: VehicleConditionSummaryModel
    /// 刷新された全体解析ハブ＋5 系統解析ワークスペースのモデルです。
    let analysisWorkspace: AnalysisWorkspaceModel
    /// セッション詳細の走行ルート(地図)のモデルです。
    let drivingRouteDetail: DrivingRouteDetailModel
    /// セッション詳細の走行KPIのモデルです。
    let connectionSessionDrivingKPI: ConnectionSessionDrivingKPIModel
    /// セッション詳細の取得負荷要約のモデルです。
    let connectionSessionAcquisitionLoad: ConnectionSessionAcquisitionLoadModel
    /// 解析画面の走行ルート(色分けとグラフ連動)のモデルです。
    let routeAnalysis: RouteAnalysisModel
    /// 現在のセッション・許可・前面かどうかを走行ルート記録へ伝える型です。`launch()` が未呼出しの状態で渡します。
    let sessionLocationRecording: SessionLocationRecordingDriver
    /// 設定画面の交通規制データのモデルです。
    let roadRegulationSettings: RoadRegulationSettingsModel
    /// 解析画面の交通規制の照合のモデルです。
    let sessionRoadRegulationReview: SessionRoadRegulationReviewModel
    /// 独自PID探索・ログHex数式ラボ・コミュニティ共有のモデルです。
    let pidExplorer: PIDExplorerModel
    /// 接続履歴と後処理の CloudKit 操作を直列化する共有コーディネータです。
    let logHistorySynchronizationCoordinator: LogHistoryCloudSynchronizationCoordinator
    /// プラットフォーム固有のバックグラウンド転送を同期停止する処理です。
    let beginPlatformBackgroundTransferDrain: @MainActor () -> Void
    /// プラットフォーム固有のバックグラウンド転送完了を待つ処理です。
    let waitForPlatformBackgroundTransferDrain: @MainActor () async -> Void
    /// プラットフォーム固有のバックグラウンド転送を再開する処理です。
    let resumePlatformBackgroundTransfers: @MainActor () -> Void
    /// アカウント解除やサインアウト時に走行環境のインフライト作業を停止する処理です。
    let cancelDrivingEnvironmentWork: @MainActor () async -> Void
    /// アカウント解除・切替時に解析ワークスペースのインフライト一括ダウンロードや集計を同期キャンセルするフックです。
    let cancelAnalysisWorkspaceWork: @MainActor () -> Void
    /// アカウント削除・遠隔失効時に解析ワークスペースのインフライト処理完了を待つ非同期待機フックです。
    let waitForAnalysisWorkspaceDrain: @MainActor () async -> Void

    /// 共通モデル一式とバックグラウンド転送制御境界を固定して生成します。
    ///
    /// 責務: 既存テスト互換のデフォルト引数付きでルートモデル一式と共有同期コーディネータを結び付けます。
    /// 本番組み立て（`ApplicationRootAssembly` / `IOSApplicationRoot`）では `pidExplorer` に `PIDExplorerComposition.makeRootExplorer` で生成した単一の実インスタンスを必ず注入します。
    init(
        authentication: AuthenticationSessionModel,
        accountSettings: AccountSettingsModel,
        vehicleManagement: VehicleManagementModel,
        maintenance: MaintenanceModel,
        liveTelemetry: LiveTelemetryModel,
        connectionSessionLifecycle: ConnectionSessionLifecycleModel,
        connectionHistory: ConnectionHistoryModel,
        sessionLogAnalysis: SessionLogAnalysisModel,
        vehicleConditionSummary: VehicleConditionSummaryModel? = nil,
        analysisWorkspace: AnalysisWorkspaceModel? = nil,
        drivingRouteDetail: DrivingRouteDetailModel,
        connectionSessionDrivingKPI: ConnectionSessionDrivingKPIModel? = nil,
        connectionSessionAcquisitionLoad: ConnectionSessionAcquisitionLoadModel? = nil,
        routeAnalysis: RouteAnalysisModel,
        sessionLocationRecording: SessionLocationRecordingDriver,
        roadRegulationSettings: RoadRegulationSettingsModel,
        sessionRoadRegulationReview: SessionRoadRegulationReviewModel,
        logHistorySynchronizationCoordinator: LogHistoryCloudSynchronizationCoordinator = LogHistoryCloudSynchronizationCoordinator(),
        beginPlatformBackgroundTransferDrain: @escaping @MainActor () -> Void = {},
        waitForPlatformBackgroundTransferDrain: @escaping @MainActor () async -> Void = {},
        resumePlatformBackgroundTransfers: @escaping @MainActor () -> Void = {},
        cancelDrivingEnvironmentWork: @escaping @MainActor () async -> Void = {},
        cancelAnalysisWorkspaceWork: (@MainActor () -> Void)? = nil,
        waitForAnalysisWorkspaceDrain: (@MainActor () async -> Void)? = nil,
        pidExplorer: PIDExplorerModel? = nil
    ) {
        let resolvedAnalysisWorkspace = analysisWorkspace ?? Self.makeFallbackAnalysisWorkspace()
        self.authentication = authentication
        self.accountSettings = accountSettings
        self.vehicleManagement = vehicleManagement
        self.maintenance = maintenance
        self.liveTelemetry = liveTelemetry
        self.connectionSessionLifecycle = connectionSessionLifecycle
        self.connectionHistory = connectionHistory
        self.sessionLogAnalysis = sessionLogAnalysis
        self.vehicleConditionSummary = vehicleConditionSummary ?? Self.makeFallbackVehicleConditionSummary()
        self.analysisWorkspace = resolvedAnalysisWorkspace
        self.drivingRouteDetail = drivingRouteDetail
        self.connectionSessionDrivingKPI = connectionSessionDrivingKPI ?? Self.makeFallbackConnectionSessionDrivingKPI()
        self.connectionSessionAcquisitionLoad = connectionSessionAcquisitionLoad ?? ConnectionSessionAcquisitionLoadComposition.makeFallbackModel()
        self.routeAnalysis = routeAnalysis
        self.sessionLocationRecording = sessionLocationRecording
        self.roadRegulationSettings = roadRegulationSettings
        self.sessionRoadRegulationReview = sessionRoadRegulationReview
        self.pidExplorer = pidExplorer ?? PIDExplorerComposition.makeFallbackModel()
        self.logHistorySynchronizationCoordinator = logHistorySynchronizationCoordinator
        self.beginPlatformBackgroundTransferDrain = beginPlatformBackgroundTransferDrain
        self.waitForPlatformBackgroundTransferDrain = waitForPlatformBackgroundTransferDrain
        self.resumePlatformBackgroundTransfers = resumePlatformBackgroundTransfers
        self.cancelDrivingEnvironmentWork = cancelDrivingEnvironmentWork
        self.cancelAnalysisWorkspaceWork = {
            resolvedAnalysisWorkspace.cancelAllWork()
            sessionLogAnalysis.send(.dismissed)
            cancelAnalysisWorkspaceWork?()
        }
        self.waitForAnalysisWorkspaceDrain = {
            await resolvedAnalysisWorkspace.waitUntilIdle()
            await sessionLogAnalysis.waitUntilIdle()
            if let waitForAnalysisWorkspaceDrain {
                await waitForAnalysisWorkspaceDrain()
            }
        }
    }
}

extension ApplicationRootModels {
    /// 共通モデル一式から非 `.onAppear` 観測ドライバー用の共通ターゲット束を生成します。
    ///
    /// 責務: iOS と macOS で共通の自動アップロード・車両・整備のモデル間連携先をまとめます。
    /// - Returns: `ApplicationModelObservationDriver` へ渡す共通ターゲット束。
    func makeObservationTargets() -> ApplicationModelObservationDriver.CommonTargets {
        ApplicationModelObservationDriver.CommonTargets(
            accountSettings: accountSettings,
            connectionSessionLifecycle: connectionSessionLifecycle,
            connectionHistory: connectionHistory,
            vehicleManagement: vehicleManagement,
            maintenance: maintenance,
            analysisWorkspace: analysisWorkspace
        )
    }

    /// 共通モデル一式とプラットフォーム固有処理を結ぶアカウントスコープ操作ターゲット束を生成します。
    ///
    /// 責務: `AccountSettings` 復元と `automaticUpload` 反映を `ConnectionSessionLifecycleModel` 起動より先に済ませ、
    /// 前面復帰時の再同期・サインアウト時の初期化を含む一括制御ターゲットを組み立てます。
    /// - Parameters:
    ///   - vehicleOffDelay: 端末ローカルのエンジン停止判定時間モデル。
    ///   - pollingPreset: 端末ローカルの OBD ポーリングプリセット設定モデル。
    ///   - resetPlatformSettings: プラットフォーム設定プレゼンテーション状態のサインアウト初期化処理。
    ///   - platformActivate: プラットフォーム固有モデルのアカウント有効化処理。
    ///   - platformDetach: プラットフォーム固有モデルのアカウント解除処理。
    ///   - platformReloadPreferences: プラットフォーム固有の端末ローカル設定再読込処理。
    /// - Returns: `AccountScopeDriver` へ渡すプラットフォーム非依存のターゲット束。
    func makeAccountScopeTargets(
        vehicleOffDelay: VehicleOffDetectionDelayModel,
        pollingPreset: OBDPollingPresetModel,
        resetPlatformSettings: @escaping @MainActor () -> Void,
        platformActivate: @escaping @MainActor (String) -> Void = { _ in },
        platformDetach: @escaping @MainActor () -> Void = {},
        platformReloadPreferences: @escaping @MainActor () -> Void = {}
    ) -> AccountScopeDriver.Targets {
        AccountScopeDriver.Targets(
            endLiveTelemetry: { reason in
                liveTelemetry.send(.endRequested(reason))
            },
            activateAccount: { userIdentifier in
                activateCommonAccountScope(userIdentifier)
                platformActivate(userIdentifier)
            },
            detachAccount: {
                detachCommonAccountScope()
                platformDetach()
            },
            resetLocalStateOnSignOut: {
                Task { await cancelDrivingEnvironmentWork() }
                resetPlatformSettings()
                vehicleOffDelay.send(.reloadPreference)
                pollingPreset.send(.reloadPreference)
                platformReloadPreferences()
            },
            refreshActiveAccount: {
                refreshCommonActiveAccount()
            }
        )
    }

    /// 共通9モデルへサインイン済みアカウントのスコープと自動送信設定を正しい依存順で配布します。
    ///
    /// 責務: まず停止していたバックグラウンド転送と共有同期コーディネータのゲートを開き、
    /// 続いて設定・車両・整備・履歴のスコープと自動アップロード設定を確定させてから接続セッション回復を実行します。
    /// - Parameter userIdentifier: サインイン済みAppleユーザー識別子。
    private func activateCommonAccountScope(_ userIdentifier: String) {
        logHistorySynchronizationCoordinator.resume()
        resumePlatformBackgroundTransfers()
        accountSettings.send(.accountIdentifierChanged(userIdentifier))
        let automaticUpload = accountSettings.settings.automaticSessionUploadEnabled
        vehicleManagement.send(.accountIdentifierChanged(userIdentifier))
        maintenance.send(.accountIdentifierChanged(userIdentifier))
        maintenance.send(.vehiclesChanged(vehicleManagement.state.vehicles))
        let readings = vehicleManagement.state.activityByVehicleID.compactMapValues(\.latestOdometerKilometers)
        maintenance.send(.odometerReadingsChanged(readings))
        if connectionHistory.accountIdentifier != nil && connectionHistory.accountIdentifier != userIdentifier {
            connectionHistory.send(.accountIdentifierChanged(nil))
        }
        connectionHistory.send(.automaticUploadChanged(automaticUpload))
        connectionHistory.send(.accountIdentifierChanged(userIdentifier))
        connectionSessionLifecycle.send(.automaticUploadChanged(automaticUpload))
        connectionSessionLifecycle.send(.accountIdentifierChanged(userIdentifier))
        sessionLogAnalysis.send(.accountIdentifierChanged(userIdentifier))
        vehicleConditionSummary.send(.accountIdentifierChanged(userIdentifier))
        analysisWorkspace.send(.accountIdentifierChanged(userIdentifier))
        analysisWorkspace.send(.vehiclesChanged(vehicleManagement.state.vehicles))
        drivingRouteDetail.send(.accountIdentifierChanged(userIdentifier))
        connectionSessionDrivingKPI.send(.accountIdentifierChanged(userIdentifier))
        connectionSessionAcquisitionLoad.send(.accountIdentifierChanged(userIdentifier))
        routeAnalysis.send(.accountIdentifierChanged(userIdentifier))
        sessionRoadRegulationReview.send(.accountIdentifierChanged(userIdentifier))
        pidExplorer.send(.accountIdentifierChanged(userIdentifier))
    }

    /// 共通9モデルからアカウントスコープを解除して同期・保存・自動送信を停止します。
    ///
    /// 責務: 進行中セッション管理を先頭に、全アカウントスコープ付きモデルの識別子を `nil` へ戻します。
    private func detachCommonAccountScope() {
        Task { await cancelDrivingEnvironmentWork() }
        cancelAnalysisWorkspaceWork()
        connectionSessionLifecycle.cancelPendingDrivingKPIComputations()
        connectionSessionLifecycle.send(.accountIdentifierChanged(nil))
        connectionHistory.send(.accountIdentifierChanged(nil))
        sessionLogAnalysis.send(.accountIdentifierChanged(nil))
        vehicleConditionSummary.send(.accountIdentifierChanged(nil))
        analysisWorkspace.send(.accountIdentifierChanged(nil))
        drivingRouteDetail.send(.accountIdentifierChanged(nil))
        connectionSessionDrivingKPI.send(.accountIdentifierChanged(nil))
        connectionSessionAcquisitionLoad.send(.accountIdentifierChanged(nil))
        routeAnalysis.send(.accountIdentifierChanged(nil))
        sessionRoadRegulationReview.send(.accountIdentifierChanged(nil))
        pidExplorer.send(.accountIdentifierChanged(nil))
        accountSettings.send(.accountIdentifierChanged(nil))
        vehicleManagement.send(.accountIdentifierChanged(nil))
        maintenance.send(.accountIdentifierChanged(nil))
    }

    /// 前面復帰時にアクティブアカウントの設定・自動送信設定・履歴・整備・車両を再同期します。
    ///
    /// 責務: `accountSettings` 再読込直後に `automaticSessionUploadEnabled` を同期伝播した上で履歴・整備・車両を更新します。
    private func refreshCommonActiveAccount() {
        accountSettings.send(.refreshRequested)
        let automaticUpload = accountSettings.settings.automaticSessionUploadEnabled
        connectionSessionLifecycle.send(.automaticUploadChanged(automaticUpload))
        connectionHistory.send(.automaticUploadChanged(automaticUpload))
        connectionHistory.send(.refreshRequested)
        maintenance.send(.refreshRequested)
        vehicleManagement.send(.refreshRequested)
    }

    /// 既存テスト互換の未注入時に使用する利用不能境界ベースのフォールバックモデルを生成します。
    ///
    /// 責務: 引数省略時も非オプショナルの `vehicleConditionSummary` 契約を安全に満たします。
    private static func makeFallbackVehicleConditionSummary() -> VehicleConditionSummaryModel {
        let unavailableSessionRepo = UnavailableConnectionSessionRepository()
        return VehicleConditionSummaryModel(
            loadSummary: LoadVehicleConditionSummaryUseCase(
                vehicleRepository: UnavailableVehicleRepository(),
                sessionRepository: unavailableSessionRepo,
                rawLogRepository: unavailableSessionRepo,
                definitionRepository: UnavailableOBDPIDDefinitionRepository(),
                environmentRepository: UnavailableDrivingEnvironmentSnapshotRepository(),
                maintenanceRepository: UnavailableMaintenanceRecordRepository()
            )
        )
    }

    /// 既存テスト互換の未注入時に使用する利用不能境界ベースのフォールバック走行KPIモデルを生成します。
    ///
    /// 責務: 引数省略時も非オプショナルの `connectionSessionDrivingKPI` 契約を安全に満たします。
    private static func makeFallbackConnectionSessionDrivingKPI() -> ConnectionSessionDrivingKPIModel {
        let unavailableSessionRepo = UnavailableConnectionSessionRepository()
        let useCase = ComputeConnectionSessionDrivingKPIUseCase(
            sessionRepository: unavailableSessionRepo,
            rawLogRepository: unavailableSessionRepo,
            definitionRepository: UnavailableOBDPIDDefinitionRepository()
        )
        return ConnectionSessionDrivingKPIModel(
            computeKPI: { session in try await useCase.execute(for: session) }
        )
    }

    /// 既存テスト互換の未注入時に使用する利用不能境界ベースのフォールバック解析ワークスペースを生成します。
    ///
    /// 責務: 引数省略時も非オプショナルの `analysisWorkspace` 契約とドレインフックを安全に満たします。
    private static func makeFallbackAnalysisWorkspace() -> AnalysisWorkspaceModel {
        let unavailableSessionRepo = UnavailableConnectionSessionRepository()
        let roadRegulationPort = AnalysisRoadRegulationSummaryAdapter(
            evaluate: { _ in .noRegulationData },
            listActiveDatasets: { try UnavailableRoadRegulationDatasetRepository().activeDatasets() }
        )
        let maintenancePort = AnalysisMaintenanceReadAdapter(repository: UnavailableMaintenanceRecordRepository())
        let loadUseCase = LoadAnalysisWorkspaceDataUseCase(
            vehicleRepository: UnavailableVehicleRepository(),
            sessionRepository: unavailableSessionRepo,
            rawLogRepository: unavailableSessionRepo,
            definitionRepository: UnavailableOBDPIDDefinitionRepository(),
            capabilityRepository: UnavailableVehiclePIDCapabilityRepository(),
            environmentRepository: UnavailableDrivingEnvironmentSnapshotRepository(),
            locationRepository: UnavailableConnectionSessionLocationRepository(),
            maintenanceReadPort: maintenancePort,
            roadRegulationPort: roadRegulationPort
        )
        return AnalysisWorkspaceModel(loadWorkspace: loadUseCase)
    }
}
