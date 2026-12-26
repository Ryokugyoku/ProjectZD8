#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 向けに左一覧ペインと右詳細ペインからなる 2 カラム接続履歴を描画します。
struct MacOSConnectionHistoryView: View {
    /// 接続履歴内の 2 ペイン選択状態と階層遷移経路です。
    @State private var navigationState = MacOSConnectionHistoryNavigationState()
    /// 左ペインの検索入力文字列です。
    @State private var searchQuery = ""

    /// LogHistory が提供する現在の履歴状態です。
    let state: ConnectionHistoryState
    /// 履歴の型付き操作を Application へ通知します。
    let send: (ConnectionHistoryAction) -> Void
    /// 現在表示中の PID 時系列解析状態です。
    let analysisState: SessionLogAnalysisState
    /// PID 時系列解析操作を Application へ通知します。
    let sendAnalysis: (SessionLogAnalysisAction) -> Void
    /// セッション詳細の走行ルート（地図）の表示状態です。
    let drivingRouteState: DrivingRouteDetailState
    /// 走行ルートの操作を Application へ通知します。
    let sendDrivingRoute: (DrivingRouteDetailAction) -> Void
    /// セッション詳細の走行KPIの表示状態です。
    let drivingKPIState: ConnectionSessionDrivingKPIState
    /// 走行KPIの操作を Application へ通知します。
    let sendDrivingKPI: (ConnectionSessionDrivingKPIAction) -> Void
    /// セッション詳細の取得負荷要約の表示状態です。
    let acquisitionLoadState: ConnectionSessionAcquisitionLoadState
    /// 取得負荷要約の操作を Application へ通知します。
    let sendAcquisitionLoad: (ConnectionSessionAcquisitionLoadAction) -> Void
    /// PID 解析画面の走行ルート（色分けとグラフ連動）の表示状態です。
    let routeAnalysisState: RouteAnalysisState
    /// 解析画面の走行ルートの操作を Application へ通知します。
    let sendRouteAnalysis: (RouteAnalysisAction) -> Void
    /// PID 解析画面の交通規制の照合の表示状態です。
    let roadRegulationReviewState: SessionRoadRegulationReviewState
    /// PID 解析画面の交通規制の照合の操作を Application へ通知します。
    let sendRoadRegulationReview: (SessionRoadRegulationReviewAction) -> Void
    /// 指定車両の全体解析ハブを開くコールバックです。
    let openAnalysisHub: (VehicleID) -> Void
    /// 指定車両の PID 設定シートを開くコールバックです。
    var openVehiclePIDSettings: ((VehicleID) -> Void)? = nil
    /// 互換用のウインドウ表示寸法です。
    let metrics: MacOSAppShellMetrics
    /// 実験的 PID（検証用）を表示するかどうかです。
    var showsExperimentalPIDs: Bool = false

    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// macOS の alert 構成です。
    private let alertFactory = ConnectionHistoryAlertFactory()
    /// alert 本文の Raw 件数と容量を整形します。
    private var rawSummaryFormatter: ConnectionHistoryRawSummaryMessageFormatter {
        .localized(locale)
    }

    /// macOS 向けの 2 ペイン接続履歴と車両別一覧・詳細への遷移を提供します。
    ///
    /// 責務: 外側 `NavigationSplitView` と二重ネストしない `HSplitView` 構成で 2 ペインを描画し、選択整合と alert を管理します。
    var body: some View {
        let activeSessions = MacOSConnectionHistoryNavigationState.filteredActiveSessions(
            in: state,
            query: searchQuery
        )
        let vehicleGroups = MacOSConnectionHistoryNavigationState.filteredVehicleGroups(
            in: state,
            query: searchQuery
        )
        let visibleSessions = MacOSConnectionHistoryNavigationState.visibleSessions(
            activeSessions: activeSessions,
            vehicleGroups: vehicleGroups
        )
        let selectedSession = navigationState.resolvedSelectedSession(in: visibleSessions)

        NavigationStack(path: $navigationState.path) {
            splitWorkspace(
                activeSessions: activeSessions,
                vehicleGroups: vehicleGroups,
                selectedSession: selectedSession
            )
            .navigationTitle("history.title")
            .toolbar { historyToolbar }
            .navigationDestination(for: MacOSConnectionHistoryRoute.self, destination: destination)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("macos-connection-history")
        }
        .onAppear {
            send(.refreshRequested)
            synchronizeSelection()
        }
        .onChange(of: state.sessions) { _, _ in synchronizeSelection() }
        .onChange(of: Set(state.vehicleGroups.map(\.id))) { _, _ in synchronizeSelection() }
        .onChange(of: searchQuery) { _, _ in synchronizeSelection() }
        .actionAlerts(
            ConnectionHistoryAlertKind.allCases.map { alertFactory.alert($0, in: state) },
            send: send,
            message: alertMessage
        )
    }

    /// 左ペインと右詳細ペインを並べる `HSplitView` ワークスペースです。
    ///
    /// 責務: 検索結果と選択セッションを左一覧ペイン・右詳細ペインへ割り当て、ペイン幅制約を設定します。
    private func splitWorkspace(
        activeSessions: [ConnectionSession],
        vehicleGroups: [ConnectionHistoryVehicleGroup],
        selectedSession: ConnectionSession?
    ) -> some View {
        HSplitView {
            MacOSConnectionHistorySidebarPane(
                state: state,
                filteredActiveSessions: activeSessions,
                filteredGroups: vehicleGroups,
                selectedSessionID: selectedSession?.id,
                searchQuery: $searchQuery,
                send: send,
                onSelectSession: { navigationState.selectSession($0) },
                onOpenAnalysisHub: openAnalysisHub
            )
            .frame(
                minWidth: MacOSConnectionHistoryMetrics.sidebarMinWidth,
                idealWidth: MacOSConnectionHistoryMetrics.sidebarIdealWidth,
                maxWidth: MacOSConnectionHistoryMetrics.sidebarMaxWidth
            )

            MacOSConnectionHistoryDetailPane(
                selectedSession: selectedSession,
                state: state,
                send: send,
                analysisState: analysisState,
                sendAnalysis: sendAnalysis,
                drivingRouteState: drivingRouteState,
                sendDrivingRoute: sendDrivingRoute,
                drivingKPIState: drivingKPIState,
                sendDrivingKPI: sendDrivingKPI,
                acquisitionLoadState: acquisitionLoadState,
                sendAcquisitionLoad: sendAcquisitionLoad,
                routeAnalysisState: routeAnalysisState,
                sendRouteAnalysis: sendRouteAnalysis,
                roadRegulationReviewState: roadRegulationReviewState,
                sendRoadRegulationReview: sendRoadRegulationReview,
                metrics: metrics,
                openVehiclePIDSettings: openVehiclePIDSettings,
                showsExperimentalPIDs: showsExperimentalPIDs
            )
            .frame(
                minWidth: MacOSConnectionHistoryMetrics.detailMinWidth,
                maxWidth: .infinity,
                maxHeight: .infinity
            )
        }
    }

    /// 統合ツールバーに配置する履歴更新操作です。
    @ToolbarContentBuilder
    private var historyToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                send(.refreshRequested)
            } label: {
                if state.syncPhase == .syncing {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Label("history.refresh", systemImage: "arrow.clockwise")
                }
            }
            .disabled(state.syncPhase == .syncing)
            .accessibilityLabel(Text("history.refresh"))
            .accessibilityIdentifier("macos-history-refresh")
        }
    }

    /// 現在の表示中セッション列と存在 ID 集合に基づいて選択状態と遷移スタックを同期します。
    ///
    /// 責務: 絞り込み結果と最新のセッション・車両グループ集合を `navigationState.reconcile` へ渡して状態を整合させます。
    private func synchronizeSelection() {
        let activeSessions = MacOSConnectionHistoryNavigationState.filteredActiveSessions(
            in: state,
            query: searchQuery
        )
        let vehicleGroups = MacOSConnectionHistoryNavigationState.filteredVehicleGroups(
            in: state,
            query: searchQuery
        )
        let visibleIDs = MacOSConnectionHistoryNavigationState.visibleSessions(
            activeSessions: activeSessions,
            vehicleGroups: vehicleGroups
        ).map(\.id)
        navigationState.reconcile(
            visibleSessionIDs: visibleIDs,
            availableSessionIDs: Set(state.sessions.map(\.id)),
            availableGroupIDs: Set(state.vehicleGroups.map(\.id))
        )
    }

    /// 接続履歴内の遷移先画面を返します。
    ///
    /// 責務: 1 件の遷移経路を車両別セッション一覧またはセッション詳細の画面へ変換します。
    /// - Parameter route: 表示する遷移経路。
    /// - Returns: 遷移先の画面。対象セッションが見つからない場合は空。
    @ViewBuilder
    private func destination(_ route: MacOSConnectionHistoryRoute) -> some View {
        switch route {
        case let .vehicleSessions(id):
            MacOSConnectionHistoryVehicleSessionsView(
                groupID: id,
                state: state,
                send: send,
                back: { navigationState.returnToVehicleArchive() },
                onOpenAnalysisHub: openAnalysisHub
            )
        case let .sessionDetail(id):
            if let session = state.sessions.first(where: { $0.id == id }) {
                MacOSConnectionSessionDetailView(
                    session: session,
                    metrics: metrics,
                    send: send,
                    analysisState: analysisState,
                    sendAnalysis: sendAnalysis,
                    drivingRouteState: drivingRouteState,
                    sendDrivingRoute: sendDrivingRoute,
                    drivingKPIState: drivingKPIState,
                    sendDrivingKPI: sendDrivingKPI,
                    acquisitionLoadState: acquisitionLoadState,
                    sendAcquisitionLoad: sendAcquisitionLoad,
                    routeAnalysisState: routeAnalysisState,
                    sendRouteAnalysis: sendRouteAnalysis,
                    roadRegulationReviewState: roadRegulationReviewState,
                    sendRoadRegulationReview: sendRoadRegulationReview,
                    isDeleting: state.deletingSessionID == session.id,
                    showsExperimentalPIDs: showsExperimentalPIDs,
                    showsBackButton: true,
                    openVehiclePIDSettings: openVehiclePIDSettings,
                    back: { navigationState.returnToVehicleSessionList() }
                )
                // 押し込み表示のときだけ詳細タイトルにし、2 ペイン表示ではウインドウタイトルを「接続履歴」のまま保つ。
                .navigationTitle("history.detail.title")
            }
        }
    }

    /// alert 本文の表示元を `Text` へ変換します。
    ///
    /// 責務: 1 件の alert 本文をローカライズ文言または Raw 集計入りの警告文へ変換します。
    /// - Parameter message: Application が準備した alert 本文。
    /// - Returns: alert に表示する本文。
    private func alertMessage(_ message: ConnectionHistoryAlertMessage) -> Text {
        switch message {
        case let .localized(key):
            Text(LocalizedStringKey(key))
        case let .rawSummary(formatKey, recordCount, byteCount):
            Text(rawSummaryFormatter.text(formatKey: formatKey, recordCount: recordCount, byteCount: byteCount))
        }
    }
}
#endif
