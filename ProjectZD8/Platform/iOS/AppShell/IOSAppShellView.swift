#if os(iOS)
import SwiftUI
import ZD8Domain

/// iOSアプリケーション専用のルートレイアウトを描画します。
struct IOSAppShellView: View {
    /// iOSシェルが現在表示している遷移先です。
    @State private var selectedDestination: IOSAppShellDestination = .home

    /// AppShell 全体で共有する選択中車両 ID です。
    @State private var selectedVehicleID: VehicleID?

    /// 接続履歴タブの階層遷移を管理する状態です。
    @State private var historyNavigationState = IOSConnectionHistoryNavigationState()

    /// Connectionを除くアカウント同期対象設定を提供するモデルです。
    let accountSettingsModel: AccountSettingsModel

    /// Bluetoothアダプター選択状態を画面操作へ変換するモデルです。
    let settingsModel: IOSSettingsPresentationModel

    /// 車両一覧、登録、同期状態を提供するモデルです。
    let vehicleManagementModel: VehicleManagementModel

    /// 車両別整備一覧、編集、同期状態を提供するモデルです。
    let maintenanceModel: MaintenanceModel

    /// 主要PIDの読取状態を提供するモデルです。
    let liveTelemetryModel: LiveTelemetryModel

    /// 常駐リンク監視の現在状態です。
    let supervisionState: AdapterLinkSupervisionState

    /// 常駐BLEリンク自体の現在状態です。
    let linkState: AdapterLinkState

    /// 接続セッション履歴を提供するモデルです。
    let connectionHistoryModel: ConnectionHistoryModel

    /// 記録中の接続セッション(開始時刻と車両)を提供するモデルです。
    let connectionSessionLifecycleModel: ConnectionSessionLifecycleModel

    /// 保存済みPID時系列解析を提供するモデルです。
    let sessionLogAnalysisModel: SessionLogAnalysisModel

    /// セッション詳細の走行ルート(地図)を提供するモデルです。
    let drivingRouteDetailModel: DrivingRouteDetailModel

    /// セッション詳細の走行KPIを提供するモデルです。
    let connectionSessionDrivingKPIModel: ConnectionSessionDrivingKPIModel?

    /// セッション詳細の取得負荷要約と遅延推定を提供するモデルです。
    let connectionSessionAcquisitionLoadModel: ConnectionSessionAcquisitionLoadModel?

    /// 解析画面の走行ルート(色分けとグラフ連動)を提供するモデルです。
    let routeAnalysisModel: RouteAnalysisModel

    /// 交通規制データの管理画面(取得・更新・削除)の状態を提供するモデルです。
    let roadRegulationSettingsModel: RoadRegulationSettingsModel

    /// 解析画面の交通規制の照合の状態を提供するモデルです。
    let sessionRoadRegulationReviewModel: SessionRoadRegulationReviewModel

    /// 全体解析ハブおよび5詳細画面を統括するワークスペースモデルです。
    let analysisWorkspaceModel: AnalysisWorkspaceModel

    /// HOME接続要求をApplicationワークフローへ通知するユースケースです。
    let startVehicleConnection: StartVehicleConnectionUseCase

    /// 自動記録設定と記録開始方法の選択画面の状態を提供するモデルです。
    let automaticRecordingModel: AutomaticRecordingPreferenceModel

    /// 「走行ルートを記録」の設定と許可の状態を提供するモデルです。
    let routeRecordingSettingsModel: RouteRecordingSettingsModel

    /// 「エンジン停止とみなす時間」の設定を提供するモデルです。
    let vehicleOffDelayModel: VehicleOffDetectionDelayModel

    /// OBD ポーリングプリセットの設定を提供するモデルです。
    let pollingPresetModel: OBDPollingPresetModel

    /// 未登録車両の警告を提供するモデルです。
    let unassignedVINWarningModel: UnassignedObservedVINWarningModel

    /// 車両を特定できなかったログの警告と紐付けを提供するモデルです。
    let vehicleUnknownSessionModel: VehicleUnknownSessionModel

    /// Authenticationが管理するアカウント削除の現在段階です。
    let accountDeletionPhase: AccountDeletionPhase

    /// Authenticationが保持する直近のアカウント削除失敗です。
    let accountDeletionFailure: AccountDeletionFailure?

    /// アカウント削除の型付き操作をAuthenticationへ通知します。
    let sendAuthenticationAction: (AuthenticationAction) -> Void

    /// 独自 PID 探索・数式ラボ・コミュニティ共有のモデルです。未配線時は `nil`。
    let pidExplorerModel: PIDExplorerModel?

    /// アカウント設定モデルとConnection設定モデルを注入してiOSルート画面を生成します。
    ///
    /// 責務: iOS AppShellを同期設定、Connection設定、車両管理の独立したモデルへ結び付けます。
    /// - Parameters:
    ///   - accountSettingsModel: 言語と外観を提供するアカウント設定モデル。
    ///   - settingsModel: Bluetooth候補選択状態を提供するモデル。
    ///   - vehicleManagementModel: 登録車両とVIN確認状態を提供するモデル。
    ///   - maintenanceModel: 車両別の整備一覧、編集、同期状態を提供するモデル。
    ///   - liveTelemetryModel: 主要PID読取状態を提供するモデル。
    ///   - supervisionState: 常駐リンク監視の現在状態。既定値は `.standby`。
    ///   - linkState: 常駐BLEリンクの現在状態。既定値は `.idle`。
    ///   - connectionHistoryModel: アカウント単位の接続履歴を提供するモデル。
    ///   - connectionSessionLifecycleModel: 記録中の接続セッションを提供するモデル。
    ///   - sessionLogAnalysisModel: 保存済みPID時系列解析を提供するモデル。
    ///   - drivingRouteDetailModel: セッション詳細の走行ルート(地図)を提供するモデル。
    ///   - connectionSessionDrivingKPIModel: セッション詳細の走行KPIを提供するモデル。未配線時は `nil`。
    ///   - connectionSessionAcquisitionLoadModel: セッション詳細の取得負荷要約を提供するモデル。未配線時は `nil`。
    ///   - routeAnalysisModel: 解析画面の走行ルート(色分けとグラフ連動)を提供するモデル。
    ///   - roadRegulationSettingsModel: 交通規制データの管理画面の状態を提供するモデル。
    ///   - sessionRoadRegulationReviewModel: 解析画面の交通規制の照合の状態を提供するモデル。
    ///   - analysisWorkspaceModel: 全体解析ワークスペースの状態と操作を統括するモデル。
    ///   - startVehicleConnection: HOME接続要求を車両識別とPID取得へ展開するユースケース。
    ///   - automaticRecordingModel: 自動記録設定と記録開始方法の選択画面の状態を提供するモデル。
    ///   - routeRecordingSettingsModel: 「走行ルートを記録」の設定と許可の状態を提供するモデル。
    ///   - vehicleOffDelayModel: 「エンジン停止とみなす時間」の設定を提供するモデル。
    ///   - pollingPresetModel: OBD ポーリングプリセットの設定を提供するモデル。
    ///   - unassignedVINWarningModel: 未登録車両の警告を提供するモデル。
    ///   - vehicleUnknownSessionModel: 車両を特定できなかったログの警告と紐付けを提供するモデル。
    ///   - accountDeletionPhase: アカウント削除の現在段階。
    ///   - accountDeletionFailure: 直近のアカウント削除失敗。
    ///   - sendAuthenticationAction: アカウント削除操作の通知先。
    ///   - pidExplorerModel: 独自 PID 探索・数式ラボ・コミュニティ共有のモデル。未配線時は `nil`。
    init(
        accountSettingsModel: AccountSettingsModel,
        settingsModel: IOSSettingsPresentationModel,
        vehicleManagementModel: VehicleManagementModel,
        maintenanceModel: MaintenanceModel,
        liveTelemetryModel: LiveTelemetryModel,
        supervisionState: AdapterLinkSupervisionState = .standby,
        linkState: AdapterLinkState = .idle,
        connectionHistoryModel: ConnectionHistoryModel,
        connectionSessionLifecycleModel: ConnectionSessionLifecycleModel,
        sessionLogAnalysisModel: SessionLogAnalysisModel,
        drivingRouteDetailModel: DrivingRouteDetailModel,
        connectionSessionDrivingKPIModel: ConnectionSessionDrivingKPIModel? = nil,
        connectionSessionAcquisitionLoadModel: ConnectionSessionAcquisitionLoadModel? = nil,
        routeAnalysisModel: RouteAnalysisModel,
        roadRegulationSettingsModel: RoadRegulationSettingsModel,
        sessionRoadRegulationReviewModel: SessionRoadRegulationReviewModel,
        analysisWorkspaceModel: AnalysisWorkspaceModel,
        startVehicleConnection: StartVehicleConnectionUseCase,
        automaticRecordingModel: AutomaticRecordingPreferenceModel,
        routeRecordingSettingsModel: RouteRecordingSettingsModel,
        vehicleOffDelayModel: VehicleOffDetectionDelayModel,
        pollingPresetModel: OBDPollingPresetModel,
        unassignedVINWarningModel: UnassignedObservedVINWarningModel,
        vehicleUnknownSessionModel: VehicleUnknownSessionModel,
        accountDeletionPhase: AccountDeletionPhase,
        accountDeletionFailure: AccountDeletionFailure?,
        sendAuthenticationAction: @escaping (AuthenticationAction) -> Void,
        pidExplorerModel: PIDExplorerModel? = nil
    ) {
        self.accountSettingsModel = accountSettingsModel
        self.settingsModel = settingsModel
        self.vehicleManagementModel = vehicleManagementModel
        self.maintenanceModel = maintenanceModel
        self.liveTelemetryModel = liveTelemetryModel
        self.supervisionState = supervisionState
        self.linkState = linkState
        self.connectionHistoryModel = connectionHistoryModel
        self.connectionSessionLifecycleModel = connectionSessionLifecycleModel
        self.sessionLogAnalysisModel = sessionLogAnalysisModel
        self.drivingRouteDetailModel = drivingRouteDetailModel
        self.connectionSessionDrivingKPIModel = connectionSessionDrivingKPIModel
        self.connectionSessionAcquisitionLoadModel = connectionSessionAcquisitionLoadModel
        self.routeAnalysisModel = routeAnalysisModel
        self.roadRegulationSettingsModel = roadRegulationSettingsModel
        self.sessionRoadRegulationReviewModel = sessionRoadRegulationReviewModel
        self.analysisWorkspaceModel = analysisWorkspaceModel
        self.startVehicleConnection = startVehicleConnection
        self.automaticRecordingModel = automaticRecordingModel
        self.routeRecordingSettingsModel = routeRecordingSettingsModel
        self.vehicleOffDelayModel = vehicleOffDelayModel
        self.pollingPresetModel = pollingPresetModel
        self.unassignedVINWarningModel = unassignedVINWarningModel
        self.vehicleUnknownSessionModel = vehicleUnknownSessionModel
        self.accountDeletionPhase = accountDeletionPhase
        self.accountDeletionFailure = accountDeletionFailure
        self.sendAuthenticationAction = sendAuthenticationAction
        self.pidExplorerModel = pidExplorerModel
    }

    /// iPhone向けのコンテンツ領域と下部ナビゲーションを提供します。
    ///
    /// 責務: 選択中の遷移先と表示設定を使ってiOS AppShellを描画します。
    var body: some View {
        appearanceAppliedContent
    }

    /// 選択した外観がシステム追従へ戻せる状態でiOSシェルへ適用された表示です。
    @ViewBuilder
    private var appearanceAppliedContent: some View {
        switch accountSettingsModel.settings.appearance {
        case .system:
            content
        case .light:
            content.preferredColorScheme(.light)
        case .dark:
            content.preferredColorScheme(.dark)
        }
    }

    /// 言語と外観を適用する前のiOSシェル本体です。
    private var content: some View {
        IOSAppShellTabBar(
            selection: Binding(
                get: { selectedDestination },
                set: { newValue in
                    guard AccountDeletionNavigationPolicy.allowsDestinationChange(for: accountDeletionPhase) else {
                        return
                    }
                    selectedDestination = newValue
                }
            )
        ) { destination in
            destinationContent(for: destination)
        }
        .background {
            IOSAppShellBackground()
        }
        .environment(\.locale, Locale(identifier: accountSettingsModel.settings.language.localeIdentifier))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-app-shell")
        .modifier(
            IOSAppShellVehicleSyncModifier(
                vehicles: vehicleManagementModel.state.vehicles,
                activeConnectionVehicleID: activeConnectionVehicleID,
                accountDeletionPhase: accountDeletionPhase,
                selectedDestination: selectedDestination,
                maintenanceState: maintenanceModel.state,
                onAppearSync: { reconcileVehicleSelection(preferActiveConnection: false) },
                onVehiclesChange: { reconcileVehicleSelection(preferActiveConnection: false) },
                onConnectionVehicleChange: { reconcileVehicleSelection(preferActiveConnection: $0 != nil) },
                onAccountDeletionChange: { reconcileVehicleSelection(preferActiveConnection: false) },
                onMaintenanceSelectedVehicleChange: adoptMaintenanceSelectionIfNeeded,
                onMaintenanceSyncOpportunity: syncMaintenanceSelectionIfAllowed
            )
        )
        .onChange(of: selectedDestination) { _, destination in
            handleDestinationSelection(destination)
        }
        .onChange(of: selectedVehicleID) { _, newValue in
            syncMaintenanceSelectionIfAllowed()
            analysisWorkspaceModel.syncVehicleSelection(newValue, refreshIfLoaded: false)
        }
        .modifier(
            IOSAppShellSheetPresentation(
                vehicleUnknownSessionModel: vehicleUnknownSessionModel,
                vehicleManagementModel: vehicleManagementModel,
                automaticRecordingModel: automaticRecordingModel,
                accountSettingsModel: accountSettingsModel,
                settingsModel: settingsModel,
                liveTelemetryModel: liveTelemetryModel,
                supervisionState: supervisionState,
                linkState: linkState,
                connectionHistoryModel: connectionHistoryModel,
                routeRecordingSettingsModel: routeRecordingSettingsModel,
                vehicleOffDelayModel: vehicleOffDelayModel,
                pollingPresetModel: pollingPresetModel,
                roadRegulationSettingsModel: roadRegulationSettingsModel,
                accountDeletionPhase: accountDeletionPhase,
                accountDeletionFailure: accountDeletionFailure,
                sendAuthenticationAction: sendAuthenticationAction,
                pidExplorerModel: pidExplorerModel,
                localeIdentifier: accountSettingsModel.settings.language.localeIdentifier,
                appearance: accountSettingsModel.settings.appearance
            )
        )
    }

    /// 接続中セッションから確定している車両 ID です。
    private var activeConnectionVehicleID: VehicleID? {
        connectionSessionLifecycleModel.activeSession?.vehicle?.id
    }

    /// 未登録車両の警告と車両不明ログの警告を読み込み直させます。
    ///
    /// 責務: 2つの警告のモデルへ再読込を要求します。
    private func refreshWarnings() {
        unassignedVINWarningModel.send(.refreshRequested)
        vehicleUnknownSessionModel.send(.refreshRequested)
    }

    /// 指定されたタブに対応するiOS専用画面を生成します。
    ///
    /// 責務: 1件のAppShell遷移先を必要な表示状態と操作通知先へ接続します。
    /// - Parameter destination: 生成する画面を識別する遷移先。
    /// - Returns: 指定された遷移先に対応するiOS画面。
    private func destinationContent(for destination: IOSAppShellDestination) -> some View {
        IOSDestinationView(
            destination: destination,
            settingsState: settingsModel.state,
            accountSettings: accountSettingsModel.settings,
            vehicleManagementState: vehicleManagementModel.state,
            maintenanceState: maintenanceModel.state,
            liveTelemetryState: liveTelemetryModel.state,
            supervisionState: supervisionState,
            linkState: linkState,
            activeConnectionSession: connectionSessionLifecycleModel.activeSession,
            connectionHistoryState: connectionHistoryModel.state,
            sessionLogAnalysisState: sessionLogAnalysisModel.state,
            drivingRouteDetailState: drivingRouteDetailModel.state,
            routeAnalysisState: routeAnalysisModel.state,
            sessionRoadRegulationReviewState: sessionRoadRegulationReviewModel.state,
            analysisWorkspaceState: analysisWorkspaceModel.state,
            sendHomeAction: handleHomeAction,
            sendAccountSettingsAction: accountSettingsModel.send,
            sendVehicleManagementAction: vehicleManagementModel.send,
            sendMaintenanceAction: maintenanceModel.send,
            sendLiveTelemetryAction: liveTelemetryModel.send,
            sendConnectionHistoryAction: connectionHistoryModel.send,
            sendSessionLogAnalysisAction: sessionLogAnalysisModel.send,
            sendDrivingRouteDetailAction: drivingRouteDetailModel.send,
            sendRouteAnalysisAction: routeAnalysisModel.send,
            sendSessionRoadRegulationReviewAction: sessionRoadRegulationReviewModel.send,
            sendAnalysisWorkspaceAction: { analysisWorkspaceModel.send($0) },
            unassignedVINWarning: unassignedVINWarningModel.warning,
            sendUnassignedVINWarningAction: handleUnassignedVINWarningAction,
            vehicleUnknownSessionWarning: vehicleUnknownSessionModel.warning,
            sendVehicleUnknownSessionWarningAction: { vehicleUnknownSessionModel.send(.warningActionSelected($0)) },
            historyNavigationState: $historyNavigationState,
            selectedVehicleID: $selectedVehicleID,
            openSettings: {
                guard AccountDeletionNavigationPolicy.allowsDestinationChange(for: accountDeletionPhase) else {
                    return
                }
                settingsModel.send(.settingsOpened(.manual))
            },
            openAnalysisHub: openAnalysisHub(for:),
            drivingKPIState: connectionSessionDrivingKPIModel?.state ?? ConnectionSessionDrivingKPIState(),
            sendDrivingKPIAction: { connectionSessionDrivingKPIModel?.send($0) },
            acquisitionLoadState: connectionSessionAcquisitionLoadModel?.state ?? ConnectionSessionAcquisitionLoadState(),
            sendAcquisitionLoadAction: { connectionSessionAcquisitionLoadModel?.send($0) },
            openVehiclePIDSettings: openVehiclePIDSettings(for:),
            pidExplorer: pidExplorerModel
        )
    }

    /// 選択された画面が必要とする最新表示を型付き操作で要求します。
    ///
    /// 責務: AppShellの遷移先変更を選択画面だけの更新要求へ変換します。
    /// - Parameter destination: ユーザーまたは画面操作が選択した遷移先。
    private func handleDestinationSelection(_ destination: IOSAppShellDestination) {
        switch destination {
        case .analysis:
            reconcileVehicleSelection()
            analysisWorkspaceModel.syncVehicleSelection(selectedVehicleID, refreshIfLoaded: true)
        case .history:
            connectionHistoryModel.send(.refreshRequested)
            vehicleUnknownSessionModel.send(.refreshRequested)
        case .garage:
            vehicleManagementModel.send(.refreshRequested)
            refreshWarnings()
        case .home:
            refreshWarnings()
        case .maintenance:
            break
        }
    }

    /// 登録車両・接続中車両・アカウント削除段階の変化に合わせて共通選択車両 ID を再解決します。
    ///
    /// 責務: AppShell 選択の優先順位を維持し、解決結果を Maintenance へ安全に同期します。
    /// - Parameter preferActiveConnection: 新しい接続車両が確定した直後のみ接続中車両を最優先する場合は `true`。
    private func reconcileVehicleSelection(preferActiveConnection: Bool = false) {
        let resolved = IOSAppShellVehicleSelectionResolver.resolveSelectedVehicleID(
            currentSelectedVehicleID: selectedVehicleID,
            vehicles: vehicleManagementModel.state.vehicles,
            activeConnectionVehicleID: activeConnectionVehicleID,
            accountDeletionPhase: accountDeletionPhase,
            preferActiveConnection: preferActiveConnection
        )
        if selectedVehicleID != resolved {
            selectedVehicleID = resolved
        }
        syncMaintenanceSelectionIfAllowed()
        analysisWorkspaceModel.syncVehicleSelection(resolved, refreshIfLoaded: false)
    }

    /// 編集・保存・確認アラート中でない場合のみ、AppShell の選択車両を Maintenance へ同期します。
    ///
    /// 責務: Maintenance の編集シート強制終了や不要な破棄確認アラートの発生を抑止しつつ選択を揃えます。
    private func syncMaintenanceSelectionIfAllowed() {
        guard accountDeletionPhase == .idle, let selectedVehicleID else { return }
        let maintenanceState = maintenanceModel.state
        guard IOSAppShellVehicleSelectionResolver.canSyncMaintenanceSelection(
            draftIsActive: maintenanceState.draft != nil,
            isSaving: maintenanceState.phase == .saving,
            hasPendingConfirmation: maintenanceState.pendingConfirmation != nil
        ) else {
            return
        }
        guard maintenanceState.vehicles.contains(where: { $0.id == selectedVehicleID }) else { return }
        if maintenanceState.selectedVehicleID != selectedVehicleID {
            maintenanceModel.send(.vehicleSelected(selectedVehicleID))
        }
    }

    /// Maintenance 画面内 Picker でのユーザー操作による車両切替を AppShell へ反映します。
    ///
    /// 責務: Maintenance 側の自動フォールバックを無視し、有効車両間の明示変更のみを採択します。
    /// - Parameters:
    ///   - oldValue: 変更前の Maintenance 選択車両 ID。
    ///   - newValue: 変更後の Maintenance 選択車両 ID。
    private func adoptMaintenanceSelectionIfNeeded(oldValue: VehicleID?, newValue: VehicleID?) {
        let shouldAdopt = IOSAppShellVehicleSelectionResolver.shouldAdoptMaintenanceSelection(
            oldValue: oldValue,
            newValue: newValue,
            currentAppShellSelection: selectedVehicleID,
            vehicles: vehicleManagementModel.state.vehicles,
            accountDeletionPhase: accountDeletionPhase
        )
        if shouldAdopt {
            selectedVehicleID = newValue
        }
    }

    /// 履歴・ガレージからの導線経由で対象車両を選択し、全体解析ハブタブへ切り替えます。
    ///
    /// 責務: 選択中車両 ID を対象車両へ更新し、下部タブを `.analysis` へ遷移させます。
    /// - Parameter vehicleID: 解析対象として開く登録車両の ID。
    private func openAnalysisHub(for vehicleID: VehicleID) {
        guard AccountDeletionNavigationPolicy.allowsDestinationChange(for: accountDeletionPhase) else { return }
        guard vehicleManagementModel.state.vehicles.contains(where: { $0.id == vehicleID }) else { return }
        selectedVehicleID = vehicleID
        analysisWorkspaceModel.syncVehicleSelection(vehicleID, refreshIfLoaded: true)
        selectedDestination = .analysis
    }

    /// 履歴詳細からの導線経由で現在の画面を維持したまま対象車両の PID 設定シートを開きます。
    ///
    /// 責務: アカウント削除中や他モーダル表示中でないこと、および対象車両の実在を検証した上で PID 設定要求アクションを送出します。
    /// - Parameter vehicleID: PID 設定を見直す登録車両の ID。
    private func openVehiclePIDSettings(for vehicleID: VehicleID) {
        guard IOSPIDSettingsSheetPresentationPolicy.shouldOpenFromSessionDetail(
            vehicleID: vehicleID,
            vehicles: vehicleManagementModel.state.vehicles,
            accountDeletionPhase: accountDeletionPhase,
            isSettingsPresented: settingsModel.state.isSettingsPresented,
            isVehicleEditorPresented: IOSVehicleEditorPresentation.isPresented(state: vehicleManagementModel.state),
            isVehicleUnknownAssignmentPresented: vehicleUnknownSessionModel.assignment.isPresented,
            isAutomaticRecordingChoicePresented: automaticRecordingModel.state.isChoicePromptPresented
        ) else {
            return
        }
        vehicleManagementModel.send(.pidSettingsRequested(vehicleID))
    }

    /// 未登録車両の警告から受け取った主要操作を車両登録または再照会へ反映します。
    ///
    /// 責務: 1件の主要操作を、観測VINを引き継いだ車両登録の開始または警告の再照会要求へ変換します。
    /// - Parameter action: 警告カードから通知された主要操作。
    private func handleUnassignedVINWarningAction(_ action: UnassignedObservedVINWarningPrimaryAction) {
        guard AccountDeletionNavigationPolicy.allowsDestinationChange(for: accountDeletionPhase) else { return }
        switch action {
        case let .registerVehicle(vin):
            vehicleManagementModel.send(.observedVINRegistrationRequested(vin))
        case .retryLoading:
            unassignedVINWarningModel.send(.refreshRequested)
        }
    }

    /// HOMEから受け取った1件の操作をiOSナビゲーションへ反映します。
    ///
    /// 責務: HOMEのアダプター設定要求を設定シートの提示と注目要求へ変換します。
    /// - Parameter action: HOMEから通知された型付き操作。
    private func handleHomeAction(_ action: IOSHomeAction) {
        switch action {
        case .adapterSetupRequested:
            guard AccountDeletionNavigationPolicy.allowsDestinationChange(for: accountDeletionPhase) else { return }
            settingsModel.send(.settingsOpened(.homeAdapterSetup))
        case let .vehicleConnectionRequested(endpoint):
            guard AccountDeletionNavigationPolicy.allowsDestinationChange(for: accountDeletionPhase) else { return }
            startVehicleConnection.execute(endpoint: endpoint)
        case .vehicleDisconnectionRequested:
            // 接続切断は安全停止操作のため削除フロー中でも許容します。
            liveTelemetryModel.send(.stopRequested)
        }
    }
}
#endif
