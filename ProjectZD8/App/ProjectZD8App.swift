import SwiftUI

/// ProjectZD8のプロセスエントリーポイントとプラットフォーム別ルート画面を構築します。
@main
struct ProjectZD8App: App {
    /// ウインドウが再び操作可能になったことを同期開始へ利用するScene状態です。
    @Environment(\.scenePhase) private var scenePhase

    /// ルート画面の表示可否を決定する認証セッションモデルです。
    @State private var authenticationModel: AuthenticationSessionModel

    /// Connectionを除く設定をアカウント単位で保持するモデルです。
    @State private var accountSettingsModel: AccountSettingsModel

    /// 登録車両、VIN確認、CloudKit同期を保持するモデルです。
    @State private var vehicleManagementModel: VehicleManagementModel

    /// 車両別の軽整備・重整備とCloudKit同期を保持するモデルです。
    @State private var maintenanceModel: MaintenanceModel

    /// 主要PIDの1回読取り状態を保持するモデルです。
    @State private var liveTelemetryModel: LiveTelemetryModel

    /// 接続セッションの開始、車両関連付け、終了を保持するモデルです。
    @State private var connectionSessionLifecycleModel: ConnectionSessionLifecycleModel

    /// アカウント単位の接続履歴を保持するモデルです。
    @State private var connectionHistoryModel: ConnectionHistoryModel

    /// 保存済みPIDログの読取専用解析状態を保持するモデルです。
    @State private var sessionLogAnalysisModel: SessionLogAnalysisModel

    /// セッション詳細の走行ルート(地図)の読み込み状態を保持するモデルです。
    @State private var drivingRouteDetailModel: DrivingRouteDetailModel

    /// 接続セッション詳細の走行KPIの読み込み・遅延集計状態を保持するモデルです。
    @State private var connectionSessionDrivingKPIModel: ConnectionSessionDrivingKPIModel

    /// 接続セッション詳細の取得負荷要約の読み込み・遅延推定状態を保持するモデルです。
    @State private var connectionSessionAcquisitionLoadModel: ConnectionSessionAcquisitionLoadModel

    /// 第1層ハブ・第2層5詳細画面を統括する解析ワークスペースモデルです。
    @State private var analysisWorkspaceModel: AnalysisWorkspaceModel

    /// 解析画面の走行ルート(色分けとグラフ連動)の状態を保持するモデルです。
    @State private var routeAnalysisModel: RouteAnalysisModel

    /// 交通規制データの管理画面(取得・更新・削除)の状態を保持するモデルです。
    @State private var roadRegulationSettingsModel: RoadRegulationSettingsModel

    /// 解析画面の交通規制の照合の状態を保持するモデルです。
    @State private var sessionRoadRegulationReviewModel: SessionRoadRegulationReviewModel

    /// 独自PID探索・数式ラボ・コミュニティ共有を保持するモデルです。
    @State private var pidExplorerModel: PIDExplorerModel

    /// HOME接続要求を車両識別とPID継続取得へ展開するユースケースです。
    private let startVehicleConnection: StartVehicleConnectionUseCase

    /// 「エンジン停止とみなす時間」の設定を保持するモデルです。
    @State private var vehicleOffDelayModel: VehicleOffDetectionDelayModel

    /// OBD ポーリングプリセットの設定を保持するモデルです。
    @State private var pollingPresetModel: OBDPollingPresetModel

    /// 現在のセッション・位置情報の許可・前面かどうかを走行ルート記録へ伝える型です。
    private let sessionLocationRecording: SessionLocationRecordingDriver

    /// 認証状態と前面復帰に応じて各機能へアカウントスコープを配布・解除・再同期する型です。
    private let accountScopeDriver: AccountScopeDriver

    /// 画面表示(`.onAppear` / `.onChange`)に依存せず、モデル間の状態連携を観測・同期するドライバーです。
    private let modelObservationDriver: ApplicationModelObservationDriver

    #if os(iOS)
    /// iOS設定画面へ注入するプレゼンテーションモデルです。
    @State private var iOSSettingsModel: IOSSettingsPresentationModel

    /// 自動記録設定と記録開始方法の選択画面の状態を保持するモデルです。
    @State private var automaticRecordingModel: AutomaticRecordingPreferenceModel

    /// 「走行ルートを記録」の設定と位置情報の許可の状態を保持するモデルです。
    @State private var routeRecordingSettingsModel: RouteRecordingSettingsModel

    /// 未登録車両の警告を保持するモデルです。
    @State private var unassignedVINWarningModel: UnassignedObservedVINWarningModel

    /// 車両を特定できなかったログの警告と紐付けを保持するモデルです。
    @State private var vehicleUnknownSessionModel: VehicleUnknownSessionModel

    /// 起動・認証状態・既定アダプター設定・前面復帰を常駐リンク監視へ伝える型です。
    private let adapterLinkSupervision: IOSAdapterLinkSupervisionDriver

    /// PID継続取得の状態と前面復帰を記録中のLive Activityへ伝える型です。
    private let sessionActivity: IOSRecordingSessionActivityDriver
    #endif

    #if os(macOS)
    /// macOS設定画面へ注入するプレゼンテーションモデルです。
    @State private var macOSSettingsModel: MacOSSettingsPresentationModel
    #endif

    /// プラットフォーム固有の依存関係を組み立ててアプリを生成します。
    ///
    /// 責務: 現在のプラットフォーム用Compositionからアプリケーションルート依存関係を構築します。
    /// 画面の表示を待たずにアカウントスコープ管理・走行ルート記録の観測を、iOSでは常駐リンク監視も始めます。
    init() {
        #if os(iOS)
        let root = IOSApplicationRoot.make()
        let models = root.models
        let settingsModel = IOSApplicationComposition.makeSettingsPresentationModel()
        #elseif os(macOS)
        let models = ApplicationRootAssembly.makeModels(MacOSApplicationComposition.self)
        let settingsModel = MacOSApplicationComposition.makeSettingsPresentationModel()
        #endif
        let preferences = Self.makeDevicePreferenceModels()
        models.connectAccountDeletionDrain()
        _authenticationModel = State(initialValue: models.authentication)
        _vehicleOffDelayModel = State(initialValue: preferences.vehicleOffDelay)
        _pollingPresetModel = State(initialValue: preferences.pollingPreset)
        _accountSettingsModel = State(initialValue: models.accountSettings)
        _vehicleManagementModel = State(initialValue: models.vehicleManagement)
        _maintenanceModel = State(initialValue: models.maintenance)
        _liveTelemetryModel = State(initialValue: models.liveTelemetry)
        _connectionSessionLifecycleModel = State(initialValue: models.connectionSessionLifecycle)
        _connectionHistoryModel = State(initialValue: models.connectionHistory)
        _sessionLogAnalysisModel = State(initialValue: models.sessionLogAnalysis)
        _drivingRouteDetailModel = State(initialValue: models.drivingRouteDetail)
        _connectionSessionDrivingKPIModel = State(initialValue: models.connectionSessionDrivingKPI)
        _connectionSessionAcquisitionLoadModel = State(initialValue: models.connectionSessionAcquisitionLoad)
        _analysisWorkspaceModel = State(initialValue: models.analysisWorkspace)
        _routeAnalysisModel = State(initialValue: models.routeAnalysis)
        _roadRegulationSettingsModel = State(initialValue: models.roadRegulationSettings)
        _sessionRoadRegulationReviewModel = State(initialValue: models.sessionRoadRegulationReview)
        _pidExplorerModel = State(initialValue: models.pidExplorer)
        startVehicleConnection = ApplicationRootAssembly.makeStartVehicleConnection(vehicleManagement: models.vehicleManagement)
        sessionLocationRecording = models.sessionLocationRecording
        #if os(iOS)
        _iOSSettingsModel = State(initialValue: settingsModel)
        _automaticRecordingModel = State(initialValue: root.automaticRecording)
        _routeRecordingSettingsModel = State(initialValue: root.routeRecordingSettings)
        _unassignedVINWarningModel = State(initialValue: root.unassignedVINWarning)
        _vehicleUnknownSessionModel = State(initialValue: root.vehicleUnknownSessions)
        adapterLinkSupervision = root.adapterLinkSupervision
        sessionActivity = root.sessionActivity
        let drivers = Self.makeAndLaunchIOSDrivers(
            root: root,
            models: models,
            settingsModel: settingsModel,
            vehicleOffDelay: preferences.vehicleOffDelay,
            pollingPreset: preferences.pollingPreset
        )
        #elseif os(macOS)
        _macOSSettingsModel = State(initialValue: settingsModel)
        let drivers = Self.makeAndLaunchMacOSDrivers(
            models: models,
            settingsModel: settingsModel,
            vehicleOffDelay: preferences.vehicleOffDelay,
            pollingPreset: preferences.pollingPreset
        )
        #endif
        accountScopeDriver = drivers.scopeDriver
        modelObservationDriver = drivers.observationDriver
    }

    /// 端末ローカル設定の共通モデル組を生成します。
    ///
    /// 責務: `ApplicationRootAssembly` からエンジン停止判定時間モデルと OBD ポーリングプリセットモデルをまとめて組み立てます。
    private static func makeDevicePreferenceModels() -> (
        vehicleOffDelay: VehicleOffDetectionDelayModel,
        pollingPreset: OBDPollingPresetModel
    ) {
        (
            vehicleOffDelay: ApplicationRootAssembly.makeVehicleOffDetectionDelayModel(),
            pollingPreset: ApplicationRootAssembly.makeOBDPollingPresetModel()
        )
    }

    #if os(iOS)
    /// iOS プラットフォームのアカウントスコープ・観測ドライバーを生成して起動します。
    ///
    /// 責務: iOS の各モデルを `AccountScopeDriver` と `ApplicationModelObservationDriver` へ配線し、バックグラウンド監視を開始します。
    private static func makeAndLaunchIOSDrivers(
        root: IOSApplicationRoot,
        models: ApplicationRootModels,
        settingsModel: IOSSettingsPresentationModel,
        vehicleOffDelay: VehicleOffDetectionDelayModel,
        pollingPreset: OBDPollingPresetModel
    ) -> (scopeDriver: AccountScopeDriver, observationDriver: ApplicationModelObservationDriver) {
        let scopeDriver = root.makeAccountScopeDriver(
            vehicleOffDelay: vehicleOffDelay,
            pollingPreset: pollingPreset,
            settingsModel: settingsModel
        )
        let observationDriver = ApplicationModelObservationDriver(
            common: models.makeObservationTargets(),
            warnings: .init(
                unassignedVINWarning: root.unassignedVINWarning,
                vehicleUnknownSessions: root.vehicleUnknownSessions
            ),
            iosAdapters: .init(
                settings: settingsModel,
                adapterLinkSupervision: root.adapterLinkSupervision,
                automaticRecording: root.automaticRecording
            )
        )
        models.sessionLocationRecording.launch()
        scopeDriver.launch()
        root.adapterLinkSupervision.launch()
        root.sessionActivity.launch()
        observationDriver.launch()
        return (scopeDriver, observationDriver)
    }
    #elseif os(macOS)
    /// macOS プラットフォームのアカウントスコープ・観測ドライバーを生成して起動します。
    ///
    /// 責務: macOS の各モデルを `AccountScopeDriver` と `ApplicationModelObservationDriver` へ配線し、観測を開始します。
    private static func makeAndLaunchMacOSDrivers(
        models: ApplicationRootModels,
        settingsModel: MacOSSettingsPresentationModel,
        vehicleOffDelay: VehicleOffDetectionDelayModel,
        pollingPreset: OBDPollingPresetModel
    ) -> (scopeDriver: AccountScopeDriver, observationDriver: ApplicationModelObservationDriver) {
        let targets = models.makeAccountScopeTargets(
            vehicleOffDelay: vehicleOffDelay,
            pollingPreset: pollingPreset,
            resetPlatformSettings: { settingsModel.resetForSignOut() }
        )
        let scopeDriver = AccountScopeDriver(authentication: models.authentication, targets: targets)
        let observationDriver = ApplicationModelObservationDriver(
            common: models.makeObservationTargets()
        )
        models.sessionLocationRecording.launch()
        scopeDriver.launch()
        observationDriver.launch()
        return (scopeDriver, observationDriver)
    }
    #endif

    /// 現在のプラットフォームが所有するルート画面をアプリケーションウインドウへ配置します。
    ///
    /// 責務: 現在のAppleプラットフォームを独立したAppShellへ結び付けます。
    var body: some Scene {
        WindowGroup {
            Group {
#if os(iOS)
                if authenticationModel.state.phase.showsAuthenticatedShell {
                    iOSAuthenticatedShell
                        .transition(.opacity)
                } else {
                    IOSLoginView(
                        state: authenticationModel.state,
                        send: authenticationModel.send
                    )
                    .transition(.opacity)
                }
#elseif os(macOS)
                if authenticationModel.state.phase.showsAuthenticatedShell {
                    macOSAuthenticatedShell
                        .transition(.opacity)
                } else {
                    MacOSLoginView(
                        state: authenticationModel.state,
                        send: authenticationModel.send
                    )
                    .transition(.opacity)
                }
#endif
            }
            .onChange(of: scenePhase) { _, phase in
                handleScenePhaseChange(phase)
            }
        }
    }

    #if os(iOS)
    /// 認証済みの時に表示するiOSのルート画面です。
    private var iOSAuthenticatedShell: some View {
        IOSAppShellView(
            accountSettingsModel: accountSettingsModel,
            settingsModel: iOSSettingsModel,
            vehicleManagementModel: vehicleManagementModel,
            maintenanceModel: maintenanceModel,
            liveTelemetryModel: liveTelemetryModel,
            supervisionState: adapterLinkSupervision.currentState,
            linkState: adapterLinkSupervision.currentLinkState,
            connectionHistoryModel: connectionHistoryModel,
            connectionSessionLifecycleModel: connectionSessionLifecycleModel,
            sessionLogAnalysisModel: sessionLogAnalysisModel,
            drivingRouteDetailModel: drivingRouteDetailModel,
            connectionSessionDrivingKPIModel: connectionSessionDrivingKPIModel,
            connectionSessionAcquisitionLoadModel: connectionSessionAcquisitionLoadModel,
            routeAnalysisModel: routeAnalysisModel,
            roadRegulationSettingsModel: roadRegulationSettingsModel,
            sessionRoadRegulationReviewModel: sessionRoadRegulationReviewModel,
            analysisWorkspaceModel: analysisWorkspaceModel,
            startVehicleConnection: startVehicleConnection,
            automaticRecordingModel: automaticRecordingModel,
            routeRecordingSettingsModel: routeRecordingSettingsModel,
            vehicleOffDelayModel: vehicleOffDelayModel,
            pollingPresetModel: pollingPresetModel,
            unassignedVINWarningModel: unassignedVINWarningModel,
            vehicleUnknownSessionModel: vehicleUnknownSessionModel,
            accountDeletionPhase: authenticationModel.state.accountDeletionPhase,
            accountDeletionFailure: authenticationModel.state.accountDeletionFailure,
            sendAuthenticationAction: authenticationModel.send,
            pidExplorerModel: pidExplorerModel
        )
    }
    #endif

    #if os(macOS)
    /// 認証済みの時に表示するmacOSのルート画面です。
    private var macOSAuthenticatedShell: some View {
        MacOSAppShellView(
            accountSettingsModel: accountSettingsModel,
            settingsModel: macOSSettingsModel,
            vehicleManagementModel: vehicleManagementModel,
            maintenanceModel: maintenanceModel,
            liveTelemetryModel: liveTelemetryModel,
            connectionHistoryModel: connectionHistoryModel,
            connectionSessionLifecycleModel: connectionSessionLifecycleModel,
            sessionLogAnalysisModel: sessionLogAnalysisModel,
            drivingRouteDetailModel: drivingRouteDetailModel,
            connectionSessionDrivingKPIModel: connectionSessionDrivingKPIModel,
            connectionSessionAcquisitionLoadModel: connectionSessionAcquisitionLoadModel,
            routeAnalysisModel: routeAnalysisModel,
            roadRegulationSettingsModel: roadRegulationSettingsModel,
            sessionRoadRegulationReviewModel: sessionRoadRegulationReviewModel,
            analysisWorkspaceModel: analysisWorkspaceModel,
            startVehicleConnection: startVehicleConnection,
            vehicleOffDelayModel: vehicleOffDelayModel,
            pollingPresetModel: pollingPresetModel,
            accountDeletionPhase: authenticationModel.state.accountDeletionPhase,
            accountDeletionFailure: authenticationModel.state.accountDeletionFailure,
            sendAuthenticationAction: authenticationModel.send,
            pidExplorerModel: pidExplorerModel
        )
    }
    #endif

    /// バックグラウンド移行時に保存待ちの取得記録を保存させ、操作可能へ戻ったとき取得の一時停止へ復帰の機会を伝え、
    /// 認証へ前面復帰(確認できなかったサインインの再確認)を、iOSでは常駐リンク監視へ前面復帰・背面移行を、
    /// 記録中のLive Activityへ前面復帰を、走行ルート記録へ前面復帰・背面移行を伝え、アカウントスコープの再同期を依頼します。
    ///
    /// 責務: 1件のScene段階変更を取得記録のflush要求・取得ループの起床通知・前面復帰の通知、
    /// および `AccountScopeDriver` 経由の認証済みデータ再同期要求へ変換します。
    /// - Parameter phase: 現在のScene段階。
    private func handleScenePhaseChange(_ phase: ScenePhase) {
        #if os(iOS)
        sessionActivity.scenePhaseDidChange(phase)
        #endif
        if phase == .background {
            liveTelemetryModel.send(.backgroundTransitionOccurred)
            sessionLocationRecording.appDidEnterBackground()
            #if os(iOS)
            adapterLinkSupervision.appDidEnterBackground()
            #endif
        }
        guard phase == .active else { return }
        liveTelemetryModel.send(.foregroundTransitionOccurred)
        authenticationModel.send(.foregroundEntered)
        sessionLocationRecording.appDidBecomeActive()
        #if os(iOS)
        adapterLinkSupervision.appDidBecomeActive()
        iOSSettingsModel.appDidBecomeActive()
        sessionActivity.appDidBecomeActive()
        #endif
        accountScopeDriver.appDidBecomeActive()
    }
}
