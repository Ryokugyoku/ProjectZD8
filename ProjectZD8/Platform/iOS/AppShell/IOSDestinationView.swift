#if os(iOS)
import SwiftUI
import ZD8Domain

/// 選択されたiOS遷移先に対応する画面を描画します。
struct IOSDestinationView: View {
    /// この画面が表す遷移先です。
    let destination: IOSAppShellDestination

    /// 設定画面へ渡す現在の表示設定です。
    let settingsState: IOSSettingsState

    /// 設定画面へ渡す現在のアカウント同期対象設定です。
    let accountSettings: AccountSettings

    /// HOME登録導線とGarageへ渡す現在の車両管理状態です。
    let vehicleManagementState: VehicleManagementState

    /// 整備画面へ渡す現在の車両別整備状態です。
    let maintenanceState: MaintenanceState

    /// ホームのリアルタイム表示パネルとホームの配置判定へ渡すPID読取状態です。
    let liveTelemetryState: LiveTelemetryState

    /// ホームの状態表示へ渡す常駐リンク監視の現在状態です。
    let supervisionState: AdapterLinkSupervisionState

    /// ホーム・設定画面へ渡す常駐BLEリンク自体の現在状態です。
    var linkState: AdapterLinkState = .idle

    /// ホームのセッション見出しへ渡す記録中の接続セッションです。記録していなければ `nil` です。
    let activeConnectionSession: ConnectionSession?

    /// 接続履歴画面へ渡す現在の履歴状態です。
    let connectionHistoryState: ConnectionHistoryState

    /// 接続履歴内のPID解析画面へ渡す状態です。
    let sessionLogAnalysisState: SessionLogAnalysisState

    /// 接続履歴内のセッション詳細の走行ルート(地図)へ渡す状態です。
    let drivingRouteDetailState: DrivingRouteDetailState

    /// 接続履歴内のPID解析画面の走行ルート(色分けとグラフ連動)へ渡す状態です。
    let routeAnalysisState: RouteAnalysisState

    /// 接続履歴内のPID解析画面の交通規制の照合へ渡す状態です。
    let sessionRoadRegulationReviewState: SessionRoadRegulationReviewState

    /// 全体解析ワークスペースへ渡す統合状態です。
    let analysisWorkspaceState: AnalysisWorkspaceState

    /// HOMEの操作をAppShellへ通知するクロージャです。
    let sendHomeAction: (IOSHomeAction) -> Void

    /// アカウント同期対象の設定操作を通知するクロージャです。
    let sendAccountSettingsAction: (AccountSettingsAction) -> Void

    /// 車両登録・編集操作をVehicleManagementへ通知します。
    let sendVehicleManagementAction: (VehicleManagementAction) -> Void

    /// 軽整備・重整備操作をMaintenanceへ通知します。
    let sendMaintenanceAction: (MaintenanceAction) -> Void

    /// 主要PID読取操作をLiveTelemetryへ通知します。
    let sendLiveTelemetryAction: (LiveTelemetryAction) -> Void

    /// 接続履歴操作をLogHistoryへ通知します。
    let sendConnectionHistoryAction: (ConnectionHistoryAction) -> Void

    /// PID解析操作をAnalysisへ通知します。
    let sendSessionLogAnalysisAction: (SessionLogAnalysisAction) -> Void

    /// 走行ルートの操作をLogHistoryへ通知します。
    let sendDrivingRouteDetailAction: (DrivingRouteDetailAction) -> Void

    /// 解析画面の走行ルートの操作をAnalysisへ通知します。
    let sendRouteAnalysisAction: (RouteAnalysisAction) -> Void

    /// 解析画面の交通規制の照合の操作をAnalysisへ通知します。
    let sendSessionRoadRegulationReviewAction: (SessionRoadRegulationReviewAction) -> Void

    /// 全体解析ワークスペースの操作を通知します。
    let sendAnalysisWorkspaceAction: (AnalysisWorkspaceAction) -> Void

    /// ホームと車両画面に表示する未登録車両の警告です。
    let unassignedVINWarning: UnassignedObservedVINWarning

    /// 未登録車両の警告の主要操作をAppShellへ通知するクロージャです。
    let sendUnassignedVINWarningAction: (UnassignedObservedVINWarningPrimaryAction) -> Void

    /// ホームと車両画面に表示する、車両を特定できなかったログの警告です。
    let vehicleUnknownSessionWarning: VehicleUnknownSessionWarning

    /// 車両不明ログの警告の主要操作をAppShellへ通知するクロージャです。
    let sendVehicleUnknownSessionWarningAction: (VehicleUnknownSessionWarningPrimaryAction) -> Void

    /// 接続履歴タブの階層遷移パスを保持します。
    @Binding var historyNavigationState: IOSConnectionHistoryNavigationState

    /// AppShell 全体で共有する選択中車両 ID のバインディングです。
    @Binding var selectedVehicleID: VehicleID?

    /// 上部設定歯車ボタン押下時に設定シートを開くクロージャです。
    let openSettings: () -> Void

    /// 指定車両を選択して全体解析ハブタブへ切り替えるクロージャです。
    let openAnalysisHub: (VehicleID) -> Void

    /// 接続履歴内のセッション詳細の走行KPIへ渡す状態です。
    var drivingKPIState: ConnectionSessionDrivingKPIState = ConnectionSessionDrivingKPIState()

    /// 走行KPIの操作をLogHistoryへ通知します。
    var sendDrivingKPIAction: (ConnectionSessionDrivingKPIAction) -> Void = { _ in }

    /// 接続履歴内のセッション詳細の取得負荷要約へ渡す状態です。
    var acquisitionLoadState: ConnectionSessionAcquisitionLoadState = ConnectionSessionAcquisitionLoadState()

    /// 取得負荷要約の操作をLogHistoryへ通知します。
    var sendAcquisitionLoadAction: (ConnectionSessionAcquisitionLoadAction) -> Void = { _ in }

    /// 指定車両の PID 設定シートを開くコールバックです。
    var openVehiclePIDSettings: ((VehicleID) -> Void)? = nil

    /// 独自 PID 探索・数式ラボ・コミュニティ共有モデルです。
    var pidExplorer: PIDExplorerModel? = nil

    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale

    /// iOSの接続履歴 alert 構成です。アップロード失敗には再試行ボタンを置きます。
    private let alertFactory = ConnectionHistoryAlertFactory()

    /// alert 本文のRaw件数と容量を整形します。
    private var rawSummaryFormatter: ConnectionHistoryRawSummaryMessageFormatter {
        .localized(locale)
    }

    /// 選択された遷移先に対応するiOS画面を単一の `NavigationStack` 内で提供します。
    ///
    /// 責務: 全5タブの遷移先を統一 `NavigationStack` で包み、`.history` タブではパス同期と子画面にも提示される alert を `NavigationStack` 外側へ接続します。
    var body: some View {
        if destination == .history {
            NavigationStack(path: $historyNavigationState.path) {
                historyContent
            }
            .actionAlerts(
                connectionHistoryAlerts(),
                send: sendConnectionHistoryAction,
                message: connectionHistoryAlertMessage
            )
        } else {
            NavigationStack {
                destinationContent
            }
        }
    }

    /// 接続履歴タブで提示対象となる alert 記述列を `ConnectionHistoryAlertKind.allCases` 順で返します。
    ///
    /// 責務: 現在の `connectionHistoryState` から各 alert の表示要否と内容を導出し、固定長の配列として返します。
    /// - Returns: 各 `ConnectionHistoryAlertKind` に対応する alert 記述列。表示不要な位置は `nil`。
    func connectionHistoryAlerts() -> [ConnectionHistoryAlert?] {
        ConnectionHistoryAlertKind.allCases.map { alertFactory.alert($0, in: connectionHistoryState) }
    }

    /// 接続履歴 alert 本文の表示元を `Text` へ変換します。
    ///
    /// 責務: 1件の alert 本文をローカライズ文言またはRaw集計入りの警告文へ変換します。
    /// - Parameter message: Applicationが準備した alert 本文。
    /// - Returns: alert に表示する本文。
    func connectionHistoryAlertMessage(_ message: ConnectionHistoryAlertMessage) -> Text {
        switch message {
        case let .localized(key):
            Text(LocalizedStringKey(key))
        case let .rawSummary(formatKey, recordCount, byteCount):
            Text(rawSummaryFormatter.text(formatKey: formatKey, recordCount: recordCount, byteCount: byteCount))
        }
    }

    /// 現在の遷移先に対応するルートコンテンツです。
    @ViewBuilder
    private var destinationContent: some View {
        switch destination {
        case .home:
            homeContent
        case .analysis:
            IOSAnalysisHubView(
                state: analysisWorkspaceState,
                selectedVehicleID: $selectedVehicleID,
                vehicles: vehicleManagementState.vehicles,
                send: sendAnalysisWorkspaceAction,
                openSettings: openSettings
            )
        case .history:
            historyContent
        case .maintenance:
            IOSMaintenanceView(state: maintenanceState, send: sendMaintenanceAction)
        case .garage:
            IOSGarageView(
                state: vehicleManagementState,
                send: sendVehicleManagementAction,
                onOpenAnalysisHub: openAnalysisHub,
                showsExperimentalPIDs: accountSettings.showsExperimentalPIDs,
                isConnectionActive: liveTelemetryState.isConnectionActive,
                changeShowsExperimentalPIDs: { sendAccountSettingsAction(.showsExperimentalPIDsChanged($0)) },
                pidExplorer: pidExplorer,
                availableSessions: connectionHistoryState.sessions
            )
                .safeAreaInset(edge: .top, spacing: 0) { unassignedVINWarningInset }
        }
    }

    /// 接続履歴の遷移先の画面です。
    private var historyContent: some View {
        IOSConnectionHistoryView(
            state: connectionHistoryState,
            send: sendConnectionHistoryAction,
            navigationState: $historyNavigationState,
            vehicleUnknownSessionWarning: vehicleUnknownSessionWarning,
            sendVehicleUnknownSessionWarningAction: sendVehicleUnknownSessionWarningAction,
            analysisState: sessionLogAnalysisState,
            sendAnalysis: sendSessionLogAnalysisAction,
            openAnalysisHub: openAnalysisHub,
            drivingRouteState: drivingRouteDetailState,
            sendDrivingRoute: sendDrivingRouteDetailAction,
            routeAnalysisState: routeAnalysisState,
            sendRouteAnalysis: sendRouteAnalysisAction,
            roadRegulationReviewState: sessionRoadRegulationReviewState,
            sendRoadRegulationReview: sendSessionRoadRegulationReviewAction,
            drivingKPIState: drivingKPIState,
            sendDrivingKPI: sendDrivingKPIAction,
            acquisitionLoadState: acquisitionLoadState,
            sendAcquisitionLoad: sendAcquisitionLoadAction,
            openVehiclePIDSettings: openVehiclePIDSettings,
            showsExperimentalPIDs: accountSettings.showsExperimentalPIDs
        )
        .environment(pidExplorer)
    }

    /// ホームの遷移先の画面です。車両の識別・登録の最中は登録画面を、それ以外はリアルタイム表示を差し込んだホームを出します。
    @ViewBuilder
    private var homeContent: some View {
        if vehicleManagementState.shouldPresentRegistrationInHome {
            IOSVehicleRegistrationView(
                state: vehicleManagementState,
                send: sendVehicleManagementAction
            )
        } else {
            IOSHomeView(
                state: IOSHomeState(
                    settingsState: settingsState,
                    liveTelemetryState: liveTelemetryState,
                    activeSession: activeConnectionSession,
                    vehicles: vehicleManagementState.vehicles,
                    supervisionState: supervisionState,
                    linkState: linkState
                ),
                send: sendHomeAction,
                openSettings: openSettings
            ) {
                IOSLiveTelemetryPanel(
                    state: liveTelemetryState,
                    showsExperimentalPIDs: accountSettings.showsExperimentalPIDs,
                    send: sendLiveTelemetryAction
                )
            }
            .safeAreaInset(edge: .top, spacing: 0) { unassignedVINWarningInset }
        }
    }

    /// ホームと車両画面の上端に重ねる未登録車両の警告と、車両を特定できなかったログの警告(別枠)です。
    /// 識別・登録・編集の最中は表示しません。
    @ViewBuilder
    private var unassignedVINWarningInset: some View {
        let showsVINWarning = IOSUnassignedObservedVINWarningVisibility.isVisible(
            warning: unassignedVINWarning,
            vehiclePhase: vehicleManagementState.phase
        )
        let showsUnknownSessionWarning = IOSVehicleUnknownSessionWarningVisibility.isVisible(
            warning: vehicleUnknownSessionWarning,
            vehiclePhase: vehicleManagementState.phase
        )
        if showsVINWarning || showsUnknownSessionWarning {
            VStack(spacing: 0) {
                if showsVINWarning {
                    IOSUnassignedObservedVINWarningCard(warning: unassignedVINWarning, send: sendUnassignedVINWarningAction)
                        .padding(.horizontal, IOSUnassignedObservedVINWarningMetrics.horizontalInset)
                        .padding(.top, IOSUnassignedObservedVINWarningMetrics.topInset)
                }
                if showsUnknownSessionWarning {
                    IOSVehicleUnknownSessionWarningCard(warning: vehicleUnknownSessionWarning, send: sendVehicleUnknownSessionWarningAction)
                        .padding(.horizontal, IOSVehicleUnknownSessionMetrics.horizontalInset)
                        .padding(.top, IOSVehicleUnknownSessionMetrics.topInset)
                }
            }
        }
    }
}
#endif
