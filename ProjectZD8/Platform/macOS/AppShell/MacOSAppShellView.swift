#if os(macOS)
import SwiftUI

/// macOSアプリケーション専用のルートレイアウトを描画します。
struct MacOSAppShellView: View {
    /// macOSシェルが現在表示している遷移先です。
    @State private var selectedDestination: MacOSSidebarDestination = .home

    /// NavigationSplitViewのサイドバー表示状態です。
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    /// HOMEから開始した車両識別の遷移判断を待っているかを示します。
    @State private var awaitsVehicleConnectionOutcome = false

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

    /// 車両コンディション・性能総括を提供するモデルです。
    let vehicleConditionSummaryModel: VehicleConditionSummaryModel

    /// セッション詳細の走行ルート(地図)を提供するモデルです。
    let drivingRouteDetailModel: DrivingRouteDetailModel

    /// 解析画面の走行ルート(色分けとグラフ連動)を提供するモデルです。
    let routeAnalysisModel: RouteAnalysisModel

    /// 交通規制データの管理画面(取得・更新・削除)の状態を提供するモデルです。
    let roadRegulationSettingsModel: RoadRegulationSettingsModel

    /// 解析画面の交通規制の照合の状態を提供するモデルです。
    let sessionRoadRegulationReviewModel: SessionRoadRegulationReviewModel

    /// HOME接続要求をApplicationワークフローへ通知するユースケースです。
    let startVehicleConnection: StartVehicleConnectionUseCase

    /// Authenticationが管理するアカウント削除の現在段階です。
    let accountDeletionPhase: AccountDeletionPhase

    /// Authenticationが保持する直近のアカウント削除失敗です。
    let accountDeletionFailure: AccountDeletionFailure?

    /// 「エンジン停止とみなす時間」の設定を提供するモデルです。
    let vehicleOffDelayModel: VehicleOffDetectionDelayModel

    /// アカウント削除の型付き操作をAuthenticationへ通知します。
    let sendAuthenticationAction: (AuthenticationAction) -> Void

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
    ///   - vehicleConditionSummaryModel: 車両コンディション・性能総括を提供するモデル。
    ///   - drivingRouteDetailModel: セッション詳細の走行ルート(地図)を提供するモデル。
    ///   - routeAnalysisModel: 解析画面の走行ルート(色分けとグラフ連動)を提供するモデル。
    ///   - roadRegulationSettingsModel: 交通規制データの管理画面の状態を提供するモデル。
    ///   - sessionRoadRegulationReviewModel: 解析画面の交通規制の照合の状態を提供するモデル。
    ///   - startVehicleConnection: HOME接続要求を車両識別とPID取得へ展開するユースケース。
    ///   - vehicleOffDelayModel: 「エンジン停止とみなす時間」の設定を提供するモデル。
    ///   - accountDeletionPhase: アカウント削除の現在段階。
    ///   - accountDeletionFailure: 直近のアカウント削除失敗。
    ///   - sendAuthenticationAction: アカウント削除操作の通知先。
    init(
        accountSettingsModel: AccountSettingsModel,
        settingsModel: MacOSSettingsPresentationModel,
        vehicleManagementModel: VehicleManagementModel,
        maintenanceModel: MaintenanceModel,
        liveTelemetryModel: LiveTelemetryModel,
        connectionHistoryModel: ConnectionHistoryModel,
        connectionSessionLifecycleModel: ConnectionSessionLifecycleModel,
        sessionLogAnalysisModel: SessionLogAnalysisModel,
        vehicleConditionSummaryModel: VehicleConditionSummaryModel,
        drivingRouteDetailModel: DrivingRouteDetailModel,
        routeAnalysisModel: RouteAnalysisModel,
        roadRegulationSettingsModel: RoadRegulationSettingsModel,
        sessionRoadRegulationReviewModel: SessionRoadRegulationReviewModel,
        startVehicleConnection: StartVehicleConnectionUseCase,
        vehicleOffDelayModel: VehicleOffDetectionDelayModel,
        accountDeletionPhase: AccountDeletionPhase,
        accountDeletionFailure: AccountDeletionFailure?,
        sendAuthenticationAction: @escaping (AuthenticationAction) -> Void
    ) {
        self.accountSettingsModel = accountSettingsModel
        self.settingsModel = settingsModel
        self.vehicleOffDelayModel = vehicleOffDelayModel
        self.vehicleManagementModel = vehicleManagementModel
        self.maintenanceModel = maintenanceModel
        self.liveTelemetryModel = liveTelemetryModel
        self.connectionHistoryModel = connectionHistoryModel
        self.connectionSessionLifecycleModel = connectionSessionLifecycleModel
        self.sessionLogAnalysisModel = sessionLogAnalysisModel
        self.vehicleConditionSummaryModel = vehicleConditionSummaryModel
        self.drivingRouteDetailModel = drivingRouteDetailModel
        self.routeAnalysisModel = routeAnalysisModel
        self.roadRegulationSettingsModel = roadRegulationSettingsModel
        self.sessionRoadRegulationReviewModel = sessionRoadRegulationReviewModel
        self.startVehicleConnection = startVehicleConnection
        self.accountDeletionPhase = accountDeletionPhase
        self.accountDeletionFailure = accountDeletionFailure
        self.sendAuthenticationAction = sendAuthenticationAction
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
        NavigationSplitView(columnVisibility: $columnVisibility) {
            MacOSSidebarView(
                selection: $selectedDestination,
                interruptedHistoryCount: connectionHistoryModel.state.interruptedCount
            )
            .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 280)
        } detail: {
            GeometryReader { proxy in
                detailContent(metrics: MacOSAppShellMetrics.resolve(for: proxy.size))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background {
            keyboardShortcutTriggers
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-app-shell")
        .frame(minWidth: 920, minHeight: 540)
        .environment(\.locale, Locale(identifier: accountSettingsModel.settings.language.localeIdentifier))
        .onChange(of: vehicleManagementModel.state.phase) { _, phase in
            handleVehicleManagementPhase(phase)
        }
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
            vehicleConditionSummaryState: vehicleConditionSummaryModel.state,
            drivingRouteDetailState: drivingRouteDetailModel.state,
            routeAnalysisState: routeAnalysisModel.state,
            roadRegulationSettingsState: roadRegulationSettingsModel.state,
            sessionRoadRegulationReviewState: sessionRoadRegulationReviewModel.state,
            sendHomeAction: handleHomeAction,
            sendSettingsAction: settingsModel.send,
            sendAccountSettingsAction: accountSettingsModel.send,
            sendVehicleManagementAction: vehicleManagementModel.send,
            sendMaintenanceAction: maintenanceModel.send,
            sendLiveTelemetryAction: liveTelemetryModel.send,
            sendConnectionHistoryAction: connectionHistoryModel.send,
            sendSessionLogAnalysisAction: sessionLogAnalysisModel.send,
            sendVehicleConditionSummaryAction: vehicleConditionSummaryModel.send,
            sendDrivingRouteDetailAction: drivingRouteDetailModel.send,
            sendRouteAnalysisAction: routeAnalysisModel.send,
            sendRoadRegulationSettingsAction: roadRegulationSettingsModel.send,
            sendSessionRoadRegulationReviewAction: sessionRoadRegulationReviewModel.send,
            accountDeletionPhase: accountDeletionPhase,
            accountDeletionFailure: accountDeletionFailure,
            vehicleOffSection: vehicleOffDelayModel.section,
            sendVehicleOffAction: vehicleOffDelayModel.send,
            sendAuthenticationAction: sendAuthenticationAction
        )
    }

    /// ⌘1〜⌘5の遷移ショートカットをウインドウレベルで受け付ける隠しボタン群です。
    private var keyboardShortcutTriggers: some View {
        HStack(spacing: 0) {
            ForEach(MacOSSidebarDestination.allCases) { destination in
                Button {
                    selectedDestination = destination
                } label: {
                    EmptyView()
                }
                .keyboardShortcut(destination.shortcut, modifiers: .command)
            }
        }
        .frame(width: 0, height: 0)
        .clipped()
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// HOMEから受け取った1件の操作をmacOSナビゲーションへ反映します。
    ///
    /// 責務: HOMEの1件の型付き操作を対応するAppShell状態更新またはApplication通知へ振り分けます。
    /// - Parameter action: HOMEから通知された型付き操作。
    private func handleHomeAction(_ action: MacOSHomeAction) {
        switch action {
        case .adapterSetupRequested:
            selectedDestination = .settings
            settingsModel.send(.adapterAttentionRequested)
        case let .vehicleConnectionRequested(endpoint):
            awaitsVehicleConnectionOutcome = true
            startVehicleConnection.execute(endpoint: endpoint)
        case .vehicleDisconnectionRequested:
            liveTelemetryModel.send(.stopRequested)
        }
    }

    /// 車両識別後のユーザー操作が必要な段階をmacOSナビゲーションへ反映します。
    ///
    /// 責務: 車両管理段階がGarage表示を必要とする場合だけ遷移先を更新します。
    /// - Parameter phase: 車両識別を含む車両管理ワークフローの現在段階。
    private func handleVehicleManagementPhase(_ phase: VehicleManagementState.Phase) {
        guard awaitsVehicleConnectionOutcome else { return }
        if phase == .readyToConnect {
            awaitsVehicleConnectionOutcome = false
            return
        }
        guard let destination = Self.destination(forVehicleManagementPhase: phase) else { return }
        awaitsVehicleConnectionOutcome = false
        selectedDestination = destination
    }

    /// 車両管理段階から自動表示が必要なmacOS遷移先を解決します。
    ///
    /// 責務: ユーザー操作を要する車両管理段階だけをGarage遷移へ変換します。
    /// - Parameter phase: 車両識別を含む車両管理ワークフローの現在段階。
    /// - Returns: 自動表示する遷移先。登録済み車両の接続を含め、遷移不要の場合は `nil`。
    static func destination(
        forVehicleManagementPhase phase: VehicleManagementState.Phase
    ) -> MacOSSidebarDestination? {
        switch phase {
        case .confirmingIdentification, .registering, .failed:
            .garage
        case .idle, .loading, .identifying, .editing, .readyToConnect:
            nil
        }
    }
}
#endif
