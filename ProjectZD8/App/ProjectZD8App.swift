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

    /// 解析画面の走行ルート(色分けとグラフ連動)の状態を保持するモデルです。
    @State private var routeAnalysisModel: RouteAnalysisModel

    /// 交通規制データの管理画面(取得・更新・削除)の状態を保持するモデルです。
    @State private var roadRegulationSettingsModel: RoadRegulationSettingsModel

    /// 解析画面の交通規制の照合の状態を保持するモデルです。
    @State private var sessionRoadRegulationReviewModel: SessionRoadRegulationReviewModel

    /// HOME接続要求を車両識別とPID継続取得へ展開するユースケースです。
    private let startVehicleConnection: StartVehicleConnectionUseCase

    /// 「エンジン停止とみなす時間」の設定を保持するモデルです。
    @State private var vehicleOffDelayModel: VehicleOffDetectionDelayModel

    /// 現在のセッション・位置情報の許可・前面かどうかを走行ルート記録へ伝える型です。
    private let sessionLocationRecording: SessionLocationRecordingDriver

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
    /// 画面の表示を待たずに走行ルート記録の観測を、iOSでは常駐リンク監視も始めます。
    init() {
        #if os(iOS)
        let root = IOSApplicationRoot.make()
        let models = root.models
        #elseif os(macOS)
        let models = ApplicationRootAssembly.makeModels(MacOSApplicationComposition.self)
        #endif
        models.connectAccountDeletionDrain()
        _authenticationModel = State(initialValue: models.authentication)
        _vehicleOffDelayModel = State(initialValue: ApplicationRootAssembly.makeVehicleOffDetectionDelayModel())
        _accountSettingsModel = State(initialValue: models.accountSettings)
        #if os(iOS)
        _iOSSettingsModel = State(initialValue: IOSApplicationComposition.makeSettingsPresentationModel())
        #elseif os(macOS)
        _macOSSettingsModel = State(initialValue: MacOSApplicationComposition.makeSettingsPresentationModel())
        #endif
        _vehicleManagementModel = State(initialValue: models.vehicleManagement)
        _maintenanceModel = State(initialValue: models.maintenance)
        _liveTelemetryModel = State(initialValue: models.liveTelemetry)
        _connectionSessionLifecycleModel = State(initialValue: models.connectionSessionLifecycle)
        _connectionHistoryModel = State(initialValue: models.connectionHistory)
        _sessionLogAnalysisModel = State(initialValue: models.sessionLogAnalysis)
        _drivingRouteDetailModel = State(initialValue: models.drivingRouteDetail)
        _routeAnalysisModel = State(initialValue: models.routeAnalysis)
        _roadRegulationSettingsModel = State(initialValue: models.roadRegulationSettings)
        _sessionRoadRegulationReviewModel = State(initialValue: models.sessionRoadRegulationReview)
        startVehicleConnection = ApplicationRootAssembly.makeStartVehicleConnection(vehicleManagement: models.vehicleManagement)
        sessionLocationRecording = models.sessionLocationRecording
        models.sessionLocationRecording.launch()
        #if os(iOS)
        _automaticRecordingModel = State(initialValue: root.automaticRecording)
        _routeRecordingSettingsModel = State(initialValue: root.routeRecordingSettings)
        _unassignedVINWarningModel = State(initialValue: root.unassignedVINWarning)
        _vehicleUnknownSessionModel = State(initialValue: root.vehicleUnknownSessions)
        adapterLinkSupervision = root.adapterLinkSupervision
        root.adapterLinkSupervision.launch()
        sessionActivity = root.sessionActivity
        root.sessionActivity.launch()
        #endif
    }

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
                    .onAppear(perform: activateAuthenticatedSettingsScope)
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
                    .onAppear(perform: activateAuthenticatedSettingsScope)
                } else {
                    MacOSLoginView(
                        state: authenticationModel.state,
                        send: authenticationModel.send
                    )
                    .transition(.opacity)
                }
#endif
            }
            .onChange(of: authenticationModel.state.phase) { previous, phase in
                handleAuthenticationPhaseChange(phase, previous: previous)
            }
            .onChange(of: scenePhase) { _, phase in
                handleScenePhaseChange(phase)
            }
            .onChange(of: accountSettingsModel.settings.automaticSessionUploadEnabled) { _, isEnabled in
                connectionSessionLifecycleModel.send(.automaticUploadChanged(isEnabled))
                connectionHistoryModel.send(.automaticUploadChanged(isEnabled))
            }
            .onChange(of: vehicleManagementModel.state.vehicles) { _, vehicles in
                maintenanceModel.send(.vehiclesChanged(vehicles))
            }
            .onChange(of: vehicleManagementModel.state.activityByVehicleID) { _, _ in
                sendOdometerReadingsToMaintenance()
            }
            #if os(iOS)
            .onChange(of: iOSSettingsModel.state.defaultAdapterPreference) { _, _ in
                adapterLinkSupervision.defaultAdapterPreferenceDidChange()
            }
            #endif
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
            connectionHistoryModel: connectionHistoryModel,
            connectionSessionLifecycleModel: connectionSessionLifecycleModel,
            sessionLogAnalysisModel: sessionLogAnalysisModel,
            drivingRouteDetailModel: drivingRouteDetailModel,
            routeAnalysisModel: routeAnalysisModel,
            roadRegulationSettingsModel: roadRegulationSettingsModel,
            sessionRoadRegulationReviewModel: sessionRoadRegulationReviewModel,
            startVehicleConnection: startVehicleConnection,
            automaticRecordingModel: automaticRecordingModel,
            routeRecordingSettingsModel: routeRecordingSettingsModel,
            vehicleOffDelayModel: vehicleOffDelayModel,
            unassignedVINWarningModel: unassignedVINWarningModel,
            vehicleUnknownSessionModel: vehicleUnknownSessionModel,
            accountDeletionPhase: authenticationModel.state.accountDeletionPhase,
            accountDeletionFailure: authenticationModel.state.accountDeletionFailure,
            sendAuthenticationAction: authenticationModel.send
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
            routeAnalysisModel: routeAnalysisModel,
            roadRegulationSettingsModel: roadRegulationSettingsModel,
            sessionRoadRegulationReviewModel: sessionRoadRegulationReviewModel,
            startVehicleConnection: startVehicleConnection,
            vehicleOffDelayModel: vehicleOffDelayModel,
            accountDeletionPhase: authenticationModel.state.accountDeletionPhase,
            accountDeletionFailure: authenticationModel.state.accountDeletionFailure,
            sendAuthenticationAction: authenticationModel.send
        )
    }
    #endif

    /// バックグラウンド移行時に保存待ちの取得記録を保存させ、操作可能へ戻ったとき取得の一時停止へ復帰の機会を伝え、
    /// 認証へ前面復帰(確認できなかったサインインの再確認)を、iOSでは常駐リンク監視へ前面復帰・背面移行を、
    /// 記録中のLive Activityへ前面復帰を、走行ルート記録へ前面復帰・背面移行を伝え、認証済みセッション概要と整備記録を再同期します。
    ///
    /// 責務: 1件のScene段階変更を取得記録のflush要求・取得ループの起床通知・前面復帰の通知、
    /// または認証済み接続履歴と整備記録の更新要求へ変換します。
    /// - Parameter phase: 現在のScene段階。
    private func handleScenePhaseChange(_ phase: ScenePhase) {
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
        sessionActivity.appDidBecomeActive()
        #endif
        guard authenticationModel.state.phase == .signedIn else { return }
        connectionHistoryModel.send(.refreshRequested)
        maintenanceModel.send(.refreshRequested)
    }

    /// 車両ごとの最新の走行距離を整備へ渡します。
    ///
    /// 責務: 走行距離が分かる車両だけを抜き出して通知します。
    private func sendOdometerReadingsToMaintenance() {
        let readings = vehicleManagementModel.state.activityByVehicleID.compactMapValues(\.latestOdometerKilometers)
        maintenanceModel.send(.odometerReadingsChanged(readings))
    }

    /// 認証済みAppleユーザーを設定、車両、整備、接続履歴の保存スコープへ反映します。
    ///
    /// 責務: 現在の認証セッション識別子を各アカウントスコープ付き機能へ通知します。
    private func activateAuthenticatedSettingsScope() {
        let userIdentifier = authenticationModel.state.session?.userIdentifier
        accountSettingsModel.send(
            .accountIdentifierChanged(userIdentifier)
        )
        connectionSessionLifecycleModel.send(
            .automaticUploadChanged(accountSettingsModel.settings.automaticSessionUploadEnabled)
        )
        vehicleManagementModel.send(
            .accountIdentifierChanged(userIdentifier)
        )
        maintenanceModel.send(
            .accountIdentifierChanged(userIdentifier)
        )
        maintenanceModel.send(
            .vehiclesChanged(vehicleManagementModel.state.vehicles)
        )
        sendOdometerReadingsToMaintenance()
        connectionSessionLifecycleModel.send(
            .accountIdentifierChanged(userIdentifier)
        )
        connectionHistoryModel.send(
            .accountIdentifierChanged(userIdentifier)
        )
        connectionHistoryModel.send(
            .automaticUploadChanged(accountSettingsModel.settings.automaticSessionUploadEnabled)
        )
        sessionLogAnalysisModel.send(
            .accountIdentifierChanged(userIdentifier)
        )
        drivingRouteDetailModel.send(
            .accountIdentifierChanged(userIdentifier)
        )
        routeAnalysisModel.send(
            .accountIdentifierChanged(userIdentifier)
        )
        sessionRoadRegulationReviewModel.send(
            .accountIdentifierChanged(userIdentifier)
        )
        #if os(iOS)
        automaticRecordingModel.send(.signInStateChanged(isSignedIn: authenticationModel.state.phase == .signedIn))
        unassignedVINWarningModel.send(
            .accountIdentifierChanged(userIdentifier)
        )
        vehicleUnknownSessionModel.send(
            .accountIdentifierChanged(userIdentifier)
        )
        #endif
    }

    /// 認証段階の変化に応じて、各機能のアカウントスコープと端末内表示状態を切り替えます。
    ///
    /// 責務: 認証段階の変化をアカウントスコープの解除・復元とプラットフォーム設定状態の再生成へ反映します。
    /// 進行中の取得は `AuthenticationAcquisitionEndPolicy` が決めた理由(サインアウトとアカウント削除の開始なら `accountSignedOut`)で終えます。
    /// アカウント削除の開始(`deletingAccount`)や遠隔失効の開始(`revokingSession`)では各機能のスコープを外して
    /// 同期・保存・自動アップロード・自動記録を止め、削除が失敗して認証済みへ戻ったときはスコープを復元します。
    /// - Parameters:
    ///   - phase: Authenticationが確定した新しい認証段階。
    ///   - previous: 変化前の認証段階。
    private func handleAuthenticationPhaseChange(_ phase: AuthenticationPhase, previous: AuthenticationPhase) {
        if let reason = AuthenticationAcquisitionEndPolicy().endReason(forChangeTo: phase) {
            liveTelemetryModel.send(.endRequested(reason))
        }
        switch phase {
        case .signedIn:
            if previous == .deletingAccount { activateAuthenticatedSettingsScope() }
            #if os(iOS)
            automaticRecordingModel.send(.signInStateChanged(isSignedIn: true))
            #endif
        case .deletingAccount, .revokingSession:
            detachAccountScope()
        case .signedOut:
            detachAccountScope()
            resetPlatformSettingsModel()
            reloadDeviceLocalPreferences()
        case .checkingSession, .signingIn:
            break
        }
    }

    /// 全機能のアカウントスコープを外します。
    ///
    /// 責務: 同期・保存・自動アップロード・自動記録が現在のアカウントへ作用しない状態にします。
    private func detachAccountScope() {
        connectionSessionLifecycleModel.send(.accountIdentifierChanged(nil))
        connectionHistoryModel.send(.accountIdentifierChanged(nil))
        sessionLogAnalysisModel.send(.accountIdentifierChanged(nil))
        drivingRouteDetailModel.send(.accountIdentifierChanged(nil))
        routeAnalysisModel.send(.accountIdentifierChanged(nil))
        sessionRoadRegulationReviewModel.send(.accountIdentifierChanged(nil))
        accountSettingsModel.send(.accountIdentifierChanged(nil))
        vehicleManagementModel.send(.accountIdentifierChanged(nil))
        maintenanceModel.send(.accountIdentifierChanged(nil))
        #if os(iOS)
        automaticRecordingModel.send(.signInStateChanged(isSignedIn: false))
        unassignedVINWarningModel.send(.accountIdentifierChanged(nil))
        vehicleUnknownSessionModel.send(.accountIdentifierChanged(nil))
        #endif
    }

    /// ログアウトで端末内の設定画面状態を初期化します。
    ///
    /// 責務: プラットフォーム別の設定プレゼンテーションモデルを作り直します。
    private func resetPlatformSettingsModel() {
        #if os(iOS)
        iOSSettingsModel = IOSApplicationComposition.makeSettingsPresentationModel()
        #elseif os(macOS)
        macOSSettingsModel = MacOSApplicationComposition.makeSettingsPresentationModel()
        #endif
    }

    /// サインアウト時に端末ローカル設定モデルのメモリ状態を永続ストアから読み直します。
    ///
    /// 責務: アカウント削除や遠隔失効で `UserDefaults` が消去された直後に、端末ローカル設定モデルと依存ユースケースの
    /// メモリ状態を最新の永続値(消去後は既定値)へ再同期します。
    private func reloadDeviceLocalPreferences() {
        vehicleOffDelayModel.send(.reloadPreference)
        #if os(iOS)
        automaticRecordingModel.send(.reloadPreference)
        routeRecordingSettingsModel.send(.reloadPreference)
        #endif
    }
}
