#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOSアプリケーション専用のルートレイアウトを描画します。
struct MacOSAppShellView: View {
    /// macOSシェルが現在表示している遷移先です。
    @State private var selectedDestination: MacOSSidebarDestination = .home

    /// NavigationSplitViewのサイドバー表示状態です。
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    /// HOMEから開始した車両識別の遷移判断を待っているかを示します。
    @State private var awaitsVehicleConnectionOutcome = false

    /// サイドバー車両セレクター・Maintenance・Garage 間で共有する現在の選択車両 ID です。
    @State private var selectedVehicleID: VehicleID?

    /// Connectionを除くアカウント同期対象設定を提供するモデルです。
    let accountSettingsModel: AccountSettingsModel

    /// アダプター選択状態を画面操作へ変換するモデルです。
    let settingsModel: MacOSSettingsPresentationModel

    /// 車両一覧、登録、同期状態を提供するモデルです。
    let vehicleManagementModel: VehicleManagementModel

    /// 車両別整備一覧、編集、同期状態を提供するモデルです。
    let maintenanceModel: MaintenanceModel

    /// 主要PIDの読取状態を提供するモデルです。
    let liveTelemetryModel: LiveTelemetryModel

    /// 接続セッション履歴を提供するモデルです。
    let connectionHistoryModel: ConnectionHistoryModel

    /// 記録中の接続セッション(開始時刻と車両)を提供するモデルです。
    let connectionSessionLifecycleModel: ConnectionSessionLifecycleModel

    /// 保存済みPID時系列解析を提供するモデルです。
    let sessionLogAnalysisModel: SessionLogAnalysisModel

    /// セッション詳細の走行ルート(地図)を提供するモデルです。
    let drivingRouteDetailModel: DrivingRouteDetailModel

    /// セッション詳細の走行KPIを提供するモデルです。
    let connectionSessionDrivingKPIModel: ConnectionSessionDrivingKPIModel

    /// セッション詳細の取得負荷要約を提供するモデルです。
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

    /// Authenticationが管理するアカウント削除の現在段階です。
    let accountDeletionPhase: AccountDeletionPhase

    /// Authenticationが保持する直近のアカウント削除失敗です。
    let accountDeletionFailure: AccountDeletionFailure?

    /// 「エンジン停止とみなす時間」の設定を提供するモデルです。
    let vehicleOffDelayModel: VehicleOffDetectionDelayModel

    /// OBD ポーリングプリセットの設定を提供するモデルです。
    let pollingPresetModel: OBDPollingPresetModel

    /// アカウント削除の型付き操作をAuthenticationへ通知します。
    let sendAuthenticationAction: (AuthenticationAction) -> Void

    /// 独自 PID 探索・数式ラボ・コミュニティ共有のモデルです。未配線時は `nil`。
    let pidExplorerModel: PIDExplorerModel?

    /// アカウント設定モデルとConnection設定モデルを注入してmacOSルート画面を生成します。
    ///
    /// 責務: macOS AppShellを同期設定、Connection設定、車両管理の独立したモデルへ結び付けます。
    /// - Parameters:
    ///   - accountSettingsModel: 言語と外観を提供するアカウント設定モデル。
    ///   - settingsModel: アダプター選択状態を提供するモデル。
    ///   - vehicleManagementModel: 登録車両とVIN確認状態を提供するモデル。
    ///   - maintenanceModel: 車両別の整備一覧、編集、同期状態を提供するモデル。
    ///   - liveTelemetryModel: 主要PID読取状態を提供するモデル。
    ///   - connectionHistoryModel: アカウント単位の接続履歴を提供するモデル。
    ///   - connectionSessionLifecycleModel: 記録中の接続セッションを提供するモデル。
    ///   - sessionLogAnalysisModel: 保存済みPID時系列解析を提供するモデル。
    ///   - drivingRouteDetailModel: セッション詳細の走行ルート(地図)を提供するモデル。
    ///   - connectionSessionDrivingKPIModel: セッション詳細の走行KPIを提供するモデル。
    ///   - connectionSessionAcquisitionLoadModel: セッション詳細の取得負荷要約を提供するモデル。未配線時は `nil`。
    ///   - routeAnalysisModel: 解析画面の走行ルート(色分けとグラフ連動)を提供するモデル。
    ///   - roadRegulationSettingsModel: 交通規制データの管理画面の状態を提供するモデル。
    ///   - sessionRoadRegulationReviewModel: 解析画面の交通規制の照合の状態を提供するモデル。
    ///   - analysisWorkspaceModel: 全体解析ワークスペースの状態と操作を統括するモデル。
    ///   - startVehicleConnection: HOME接続要求を車両識別とPID取得へ展開するユースケース。
    ///   - vehicleOffDelayModel: 「エンジン停止とみなす時間」の設定を提供するモデル。
    ///   - pollingPresetModel: OBD ポーリングプリセットの設定を提供するモデル。
    ///   - accountDeletionPhase: アカウント削除の現在段階。
    ///   - accountDeletionFailure: 直近のアカウント削除失敗。
    ///   - sendAuthenticationAction: アカウント削除操作の通知先。
    ///   - pidExplorerModel: 独自 PID 探索・数式ラボ・コミュニティ共有のモデル。未配線時は `nil`。
    init(
        accountSettingsModel: AccountSettingsModel,
        settingsModel: MacOSSettingsPresentationModel,
        vehicleManagementModel: VehicleManagementModel,
        maintenanceModel: MaintenanceModel,
        liveTelemetryModel: LiveTelemetryModel,
        connectionHistoryModel: ConnectionHistoryModel,
        connectionSessionLifecycleModel: ConnectionSessionLifecycleModel,
        sessionLogAnalysisModel: SessionLogAnalysisModel,
        drivingRouteDetailModel: DrivingRouteDetailModel,
        connectionSessionDrivingKPIModel: ConnectionSessionDrivingKPIModel,
        connectionSessionAcquisitionLoadModel: ConnectionSessionAcquisitionLoadModel? = nil,
        routeAnalysisModel: RouteAnalysisModel,
        roadRegulationSettingsModel: RoadRegulationSettingsModel,
        sessionRoadRegulationReviewModel: SessionRoadRegulationReviewModel,
        analysisWorkspaceModel: AnalysisWorkspaceModel,
        startVehicleConnection: StartVehicleConnectionUseCase,
        vehicleOffDelayModel: VehicleOffDetectionDelayModel,
        pollingPresetModel: OBDPollingPresetModel,
        accountDeletionPhase: AccountDeletionPhase,
        accountDeletionFailure: AccountDeletionFailure?,
        sendAuthenticationAction: @escaping (AuthenticationAction) -> Void,
        pidExplorerModel: PIDExplorerModel? = nil
    ) {
        self.accountSettingsModel = accountSettingsModel
        self.settingsModel = settingsModel
        self.vehicleOffDelayModel = vehicleOffDelayModel
        self.pollingPresetModel = pollingPresetModel
        self.vehicleManagementModel = vehicleManagementModel
        self.maintenanceModel = maintenanceModel
        self.liveTelemetryModel = liveTelemetryModel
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
        self.accountDeletionPhase = accountDeletionPhase
        self.accountDeletionFailure = accountDeletionFailure
        self.sendAuthenticationAction = sendAuthenticationAction
        self.pidExplorerModel = pidExplorerModel
    }

    /// アプリケーション状態やインフラ状態を所有しないレスポンシブなmacOSシェルを提供します。
    ///
    /// 責務: 現在のウインドウ寸法と選択中の遷移先を使ってmacOS AppShellを描画します。
    var body: some View {
        appearanceAppliedContent
    }

    /// 選択した外観がシステム追従へ戻せる状態でmacOSシェルへ適用された表示です。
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

    /// 言語と外観を適用する前のmacOSシェル本体です。
    private var content: some View {
        let isNavigationLocked = !AccountDeletionNavigationPolicy.allowsDestinationChange(for: accountDeletionPhase)
        let guardedSelection = Binding(
            get: { selectedDestination },
            set: { newValue in
                guard AccountDeletionNavigationPolicy.allowsDestinationChange(for: accountDeletionPhase) else { return }
                selectedDestination = newValue
            }
        )
        return NavigationSplitView(columnVisibility: $columnVisibility) {
            MacOSSidebarView(
                selection: guardedSelection,
                interruptedHistoryCount: connectionHistoryModel.state.interruptedCount,
                vehicleSelectorState: vehicleSelectorState,
                onSelectVehicle: selectVehicleFromWorkspace,
                onOpenGarage: {
                    guard AccountDeletionNavigationPolicy.allowsDestinationChange(for: accountDeletionPhase) else { return }
                    selectedDestination = .garage
                },
                onRetryVehicleLoad: { vehicleManagementModel.send(.refreshRequested) },
                isNavigationLocked: isNavigationLocked
            )
            .navigationSplitViewColumnWidth(
                min: MacOSAppShellMetrics.appSidebarMinWidth,
                ideal: MacOSAppShellMetrics.appSidebarIdealWidth,
                max: MacOSAppShellMetrics.appSidebarMaxWidth
            )
        } detail: {
            GeometryReader { proxy in
                detailContent(metrics: MacOSAppShellMetrics.resolve(for: proxy.size))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .disabled(isNavigationLocked)
        }
        .background {
            MacOSAppShellShortcutTriggers(isNavigationLocked: isNavigationLocked, onSelect: { selectedDestination = $0 })
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-app-shell")
        .frame(minWidth: MacOSAppShellMetrics.minimumWindowWidth, minHeight: MacOSAppShellMetrics.minimumWindowHeight)
        .environment(\.locale, Locale(identifier: accountSettingsModel.settings.language.localeIdentifier))
        .onChange(of: vehicleManagementModel.state.phase) { _, phase in handleVehicleManagementPhase(phase) }
        .onChange(of: selectedVehicleID) { _, newValue in analysisWorkspaceModel.syncVehicleSelection(newValue, refreshIfLoaded: false) }
        .onChange(of: selectedDestination) { _, destination in
            if destination == .analysis { analysisWorkspaceModel.syncVehicleSelection(selectedVehicleID, refreshIfLoaded: true) }
        }
        .modifier(
            MacOSAppShellVehicleSyncModifier(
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
        .modifier(
            MacOSAppShellSheetPresentation(
                vehicleManagementModel: vehicleManagementModel,
                accountSettingsModel: accountSettingsModel,
                liveTelemetryModel: liveTelemetryModel,
                connectionHistoryModel: connectionHistoryModel,
                pidExplorerModel: pidExplorerModel,
                selectedVehicleID: selectedVehicleID,
                accountDeletionPhase: accountDeletionPhase,
                accountDeletionFailure: accountDeletionFailure,
                sendAuthenticationAction: sendAuthenticationAction,
                localeIdentifier: accountSettingsModel.settings.language.localeIdentifier,
                appearance: accountSettingsModel.settings.appearance
            )
        )
    }

    /// 接続中セッションから確定している車両 ID です（`connectionVehicle` ではなく進行中セッションのみを参照します）。
    private var activeConnectionVehicleID: VehicleID? {
        connectionSessionLifecycleModel.activeSession?.vehicle?.id
    }

    /// サイドバー下部の車両セレクターへ渡す純粋表示状態です。
    private var vehicleSelectorState: MacOSSidebarVehicleSelectorState {
        MacOSSidebarVehicleSelectorState.resolve(
            vehicles: vehicleManagementModel.state.vehicles,
            selectedVehicleID: selectedVehicleID,
            activeConnectionVehicleID: activeConnectionVehicleID,
            vehiclePhase: vehicleManagementModel.state.phase,
            hasLoadedVehicles: vehicleManagementModel.state.hasLoadedVehicles,
            failureKey: vehicleManagementModel.state.failureKey,
            accountDeletionPhase: accountDeletionPhase
        )
    }

    /// 選択中の遷移先に対応する詳細ペインを生成します。
    ///
    /// 責務: 未改修Featureとの互換用表示寸法を添えて遷移先ビューを構築します。
    /// - Parameter metrics: 詳細ペインの寸法から解決した互換表示寸法。
    /// - Returns: 現在の遷移先を表示する詳細ビュー。
    private func detailContent(metrics: MacOSAppShellMetrics) -> some View {
        MacOSDestinationView(
            destination: selectedDestination,
            metrics: metrics,
            settingsState: settingsModel.state,
            accountSettings: accountSettingsModel.settings,
            vehicleManagementState: vehicleManagementModel.state,
            maintenanceState: maintenanceModel.state,
            liveTelemetryState: liveTelemetryModel.state,
            activeConnectionSession: connectionSessionLifecycleModel.activeSession,
            connectionHistoryState: connectionHistoryModel.state,
            sessionLogAnalysisState: sessionLogAnalysisModel.state,
            drivingRouteDetailState: drivingRouteDetailModel.state,
            connectionSessionDrivingKPIState: connectionSessionDrivingKPIModel.state,
            connectionSessionAcquisitionLoadState: connectionSessionAcquisitionLoadModel?.state ?? ConnectionSessionAcquisitionLoadState(),
            routeAnalysisState: routeAnalysisModel.state,
            roadRegulationSettingsState: roadRegulationSettingsModel.state,
            sessionRoadRegulationReviewState: sessionRoadRegulationReviewModel.state,
            analysisWorkspaceState: analysisWorkspaceModel.state,
            sendHomeAction: handleHomeAction,
            sendSettingsAction: settingsModel.send,
            sendAccountSettingsAction: accountSettingsModel.send,
            sendVehicleManagementAction: vehicleManagementModel.send,
            sendMaintenanceAction: maintenanceModel.send,
            sendLiveTelemetryAction: liveTelemetryModel.send,
            sendConnectionHistoryAction: connectionHistoryModel.send,
            sendSessionLogAnalysisAction: sessionLogAnalysisModel.send,
            sendDrivingRouteDetailAction: drivingRouteDetailModel.send,
            sendConnectionSessionDrivingKPIAction: connectionSessionDrivingKPIModel.send,
            sendConnectionSessionAcquisitionLoadAction: { connectionSessionAcquisitionLoadModel?.send($0) },
            sendRouteAnalysisAction: routeAnalysisModel.send,
            sendRoadRegulationSettingsAction: roadRegulationSettingsModel.send,
            sendSessionRoadRegulationReviewAction: sessionRoadRegulationReviewModel.send,
            sendAnalysisWorkspaceAction: { analysisWorkspaceModel.send($0) },
            vehicleOffSection: vehicleOffDelayModel.section,
            sendVehicleOffAction: vehicleOffDelayModel.send,
            pollingPresetSection: pollingPresetModel.section,
            sendPollingPresetAction: pollingPresetModel.send,
            selectedVehicleID: selectedVehicleID,
            onSelectVehicle: { vehicleID in
                if let vehicleID {
                    selectVehicleFromWorkspace(vehicleID)
                }
            },
            openAnalysisHub: openAnalysisHub(for:),
            openVehiclePIDSettings: openVehiclePIDSettings(for:),
            sendAuthenticationAction: sendAuthenticationAction,
            pidExplorer: pidExplorerModel
        )
    }

    /// HOMEから受け取った1件の操作をmacOSナビゲーションへ反映します。
    ///
    /// 責務: HOMEの1件の型付き操作を対応するAppShell状態更新またはApplication通知へ振り分けます。
    /// - Parameter action: HOMEから通知された型付き操作。
    private func handleHomeAction(_ action: MacOSHomeAction) {
        switch action {
        case .adapterSetupRequested:
            guard AccountDeletionNavigationPolicy.allowsDestinationChange(for: accountDeletionPhase) else { return }
            selectedDestination = .settings
            settingsModel.send(.adapterAttentionRequested)
        case let .vehicleConnectionRequested(endpoint):
            guard AccountDeletionNavigationPolicy.allowsDestinationChange(for: accountDeletionPhase) else { return }
            awaitsVehicleConnectionOutcome = true
            startVehicleConnection.execute(endpoint: endpoint)
        case .vehicleDisconnectionRequested:
            liveTelemetryModel.send(.stopRequested)
        }
    }

    /// 車両識別後のユーザー操作が必要な段階をmacOSナビゲーションへ反映します。
    ///
    /// 責務: 車両管理段階がGarage表示を必要とする場合だけ遷移先を更新し、削除フロー進行中は保留フラグを解除します。
    /// - Parameter phase: 車両識別を含む車両管理ワークフローの現在段階。
    private func handleVehicleManagementPhase(_ phase: VehicleManagementState.Phase) {
        guard awaitsVehicleConnectionOutcome else { return }
        guard AccountDeletionNavigationPolicy.allowsDestinationChange(for: accountDeletionPhase) else {
            awaitsVehicleConnectionOutcome = false
            return
        }
        if phase == .readyToConnect {
            awaitsVehicleConnectionOutcome = false
            return
        }
        guard let destination = Self.destination(
            forVehicleManagementPhase: phase,
            accountDeletionPhase: accountDeletionPhase
        ) else { return }
        awaitsVehicleConnectionOutcome = false
        selectedDestination = destination
    }

    /// 車両管理段階から自動表示が必要なmacOS遷移先を解決します。
    ///
    /// 責務: ユーザー操作を要する車両管理段階だけをGarage遷移へ変換し、アカウント削除フロー進行中は自動遷移を抑止します。
    /// - Parameters:
    ///   - phase: 車両識別を含む車両管理ワークフローの現在段階。
    ///   - accountDeletionPhase: アカウント削除の現在段階。既定値は `.idle`。
    /// - Returns: 自動表示する遷移先。登録済み車両の接続や削除フロー進行中を含め、遷移不要の場合は `nil`。
    static func destination(
        forVehicleManagementPhase phase: VehicleManagementState.Phase,
        accountDeletionPhase: AccountDeletionPhase = .idle
    ) -> MacOSSidebarDestination? {
        guard AccountDeletionNavigationPolicy.allowsDestinationChange(for: accountDeletionPhase) else {
            return nil
        }
        switch phase {
        case .confirmingIdentification, .registering, .failed:
            return .garage
        case .idle, .loading, .identifying, .editing, .readyToConnect:
            return nil
        }
    }

    /// サイドバーまたは Garage からの車両選択を AppShell 状態へ反映し、可能なら Maintenance へ同期します。
    ///
    /// 責務: アカウント削除中および無効な車両 ID を除外してワークスペース選択を更新します。
    /// - Parameter vehicleID: ユーザーが選択した登録車両の ID。
    private func selectVehicleFromWorkspace(_ vehicleID: VehicleID) {
        guard accountDeletionPhase == .idle else { return }
        guard vehicleManagementModel.state.vehicles.contains(where: { $0.id == vehicleID }) else { return }
        selectedVehicleID = vehicleID
        syncMaintenanceSelectionIfAllowed()
        analysisWorkspaceModel.syncVehicleSelection(vehicleID, refreshIfLoaded: false)
    }

    /// 履歴・ガレージからの導線経由で対象車両を選択し、全体解析ハブ画面へ遷移します。
    ///
    /// 責務: 選択中車両 ID を対象車両へ更新した上で、サイドバー遷移先を `.analysis` へ切り替えます。
    /// - Parameter vehicleID: 解析対象として開く登録車両の ID。
    private func openAnalysisHub(for vehicleID: VehicleID) {
        guard AccountDeletionNavigationPolicy.allowsDestinationChange(for: accountDeletionPhase) else { return }
        selectVehicleFromWorkspace(vehicleID)
        analysisWorkspaceModel.syncVehicleSelection(vehicleID, refreshIfLoaded: true)
        selectedDestination = .analysis
    }

    /// 履歴詳細からの導線経由で現在の画面を維持したまま対象車両の PID 設定シートを開きます。
    ///
    /// 責務: アカウント削除中でないこと、および対象車両が実在することを検証した上で PID 設定要求アクションを送出します。
    /// - Parameter vehicleID: PID 設定を見直す登録車両の ID。
    private func openVehiclePIDSettings(for vehicleID: VehicleID) {
        guard MacOSPIDSettingsExplorerSheetTransition.canOpenPIDSettings(
            vehicleID: vehicleID,
            vehicles: vehicleManagementModel.state.vehicles,
            accountDeletionPhase: accountDeletionPhase
        ) else {
            return
        }
        vehicleManagementModel.send(.pidSettingsRequested(vehicleID))
    }

    /// 車両一覧・接続セッション・アカウント削除段階の変化に合わせて選択車両を再解決します。
    ///
    /// 責務: AppShell 選択の優先順位を維持し、解決結果を Maintenance へ安全に同期します。
    /// - Parameter preferActiveConnection: 新しい接続車両が確定した直後のみ接続中車両を最優先する場合は `true`。
    private func reconcileVehicleSelection(preferActiveConnection: Bool) {
        let resolved = MacOSSidebarVehicleSelectorState.resolveSelectedVehicleID(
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
        guard MacOSSidebarVehicleSelectorState.canSyncMaintenanceSelection(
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
        let shouldAdopt = MacOSSidebarVehicleSelectorState.shouldAdoptMaintenanceSelection(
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
}
#endif
