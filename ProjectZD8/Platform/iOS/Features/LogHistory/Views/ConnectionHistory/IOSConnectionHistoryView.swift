#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone向けにサマリー・バナー・進行中セッション・車両別履歴一覧を描画します。
struct IOSConnectionHistoryView: View {
    /// LogHistoryが提供する現在の履歴状態です。
    let state: ConnectionHistoryState
    /// 履歴の型付き操作をApplicationへ通知します。
    let send: (ConnectionHistoryAction) -> Void
    /// ナビゲーションパス管理状態です。
    @Binding var navigationState: IOSConnectionHistoryNavigationState
    /// 車両未紐付けログの警告状態です。
    let vehicleUnknownSessionWarning: VehicleUnknownSessionWarning
    /// 車両未紐付け警告からの操作通知先です。
    let sendVehicleUnknownSessionWarningAction: (VehicleUnknownSessionWarningPrimaryAction) -> Void

    /// 現在表示中のPID時系列解析状態です。
    let analysisState: SessionLogAnalysisState
    /// PID時系列解析操作をApplicationへ通知します。
    let sendAnalysis: (SessionLogAnalysisAction) -> Void
    /// 車両コンディション・性能総括の公開状態です。
    let vehicleConditionSummaryState: VehicleConditionSummaryState
    /// 車両コンディション・性能総括操作をApplicationへ通知します。
    let sendVehicleConditionSummary: (VehicleConditionSummaryAction) -> Void
    /// セッション詳細の走行ルート(地図)の表示状態です。
    let drivingRouteState: DrivingRouteDetailState
    /// 走行ルートの操作をApplicationへ通知します。
    let sendDrivingRoute: (DrivingRouteDetailAction) -> Void
    /// PID解析画面の走行ルート(色分けとグラフ連動)の表示状態です。
    let routeAnalysisState: RouteAnalysisState
    /// 解析画面の走行ルートの操作をApplicationへ通知します。
    let sendRouteAnalysis: (RouteAnalysisAction) -> Void
    /// PID解析画面の交通規制の照合の表示状態です。
    let roadRegulationReviewState: SessionRoadRegulationReviewState
    /// 解析画面の交通規制の照合の操作をApplicationへ通知します。
    let sendRoadRegulationReview: (SessionRoadRegulationReviewAction) -> Void
    /// セッション詳細の走行KPIの表示状態です。
    var drivingKPIState: ConnectionSessionDrivingKPIState = ConnectionSessionDrivingKPIState()
    /// 走行KPIの操作をApplicationへ通知します。
    var sendDrivingKPI: (ConnectionSessionDrivingKPIAction) -> Void = { _ in }

    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 検索バーに入力中の絞り込み語句です。
    @State private var searchQuery = ""
    /// iOSの alert 構成です。アップロード失敗には再試行ボタンを置きます。
    private let alertFactory = ConnectionHistoryAlertFactory()
    /// alert 本文のRaw件数と容量を整形します。
    private var rawSummaryFormatter: ConnectionHistoryRawSummaryMessageFormatter {
        .localized(locale)
    }

    /// iPhone向けの階層化された接続履歴と詳細導線を提供します。
    ///
    /// 責務: `.insetGrouped` 一覧、検索、再読込、経路同期（`reconcile`）、alert をルート画面へ接続します。
    var body: some View {
        List {
            errorBannerSection
            if state.phase == .failed {
                Section {
                    IOSConnectionHistoryFailureState { send(.refreshRequested) }
                }
            } else if state.sessions.isEmpty {
                Section {
                    IOSConnectionHistoryEmptyState()
                }
            } else {
                loadedSections
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(DesignColorTokens.backgroundGrouped.ignoresSafeArea())
        .navigationTitle("history.title")
        .navigationBarTitleDisplayMode(.large)
        .searchable(text: $searchQuery, prompt: Text("history.search.prompt"))
        .refreshable {
            send(.refreshRequested)
            sendVehicleUnknownSessionWarningAction(.retryLoading)
        }
        .navigationDestination(for: IOSConnectionHistoryRoute.self, destination: destinationView)
        .onChange(of: Set(state.sessions.map(\.id))) { _, _ in reconcileNavigation() }
        .onChange(of: Set(state.vehicleGroups.map(\.id))) { _, _ in reconcileNavigation() }
        .accessibilityIdentifier("ios-connection-history")
        .actionAlerts(
            ConnectionHistoryAlertKind.allCases.map { alertFactory.alert($0, in: state) },
            send: send,
            message: alertMessage
        )
    }

    /// 読込成功時のサマリー・警告・進行中・車両別セクション群です。
    @ViewBuilder
    private var loadedSections: some View {
        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let isSearching = !trimmedQuery.isEmpty
        let filteredActive = ConnectionHistorySummaryMetrics.filter(state.activeSessions, matchingQuery: searchQuery)
        let filteredGroups = ConnectionHistorySummaryMetrics.filterGroups(state.vehicleGroups, matchingQuery: searchQuery)

        if !isSearching {
            Section("history.summary.monthly_title") {
                IOSConnectionHistorySummaryCard(
                    metrics: ConnectionHistorySummaryMetrics.currentMonth(from: state.sessions)
                )
            }
            unassignedBannerSection
        }

        if isSearching && filteredActive.isEmpty && filteredGroups.isEmpty {
            Section {
                ContentUnavailableView(
                    "history.search.empty",
                    systemImage: "magnifyingglass",
                    description: Text("history.search.empty.body")
                )
                .frame(maxWidth: .infinity)
                .padding(.vertical, DesignSpacingTokens.lg)
            }
        } else {
            IOSConnectionHistoryActiveSection(sessions: filteredActive)
            ForEach(filteredGroups) { group in
                IOSConnectionHistoryVehicleSection(
                    group: group,
                    isSearching: isSearching,
                    onOpenVehicleCondition: { navigationState.openVehicleCondition(for: $0) }
                )
            }
        }
    }

    /// 同期・Raw削除・自動退避の非破壊エラーバナーセクションです。
    @ViewBuilder
    private var errorBannerSection: some View {
        let banners = ConnectionHistoryErrorBanner.banners(in: state)
        if !banners.isEmpty {
            Section {
                ForEach(banners) { banner in
                    IOSConnectionHistoryErrorBanner(banner: banner, send: send)
                }
            }
        }
    }

    /// 車両未紐付けログの通知バナーセクションです。
    @ViewBuilder
    private var unassignedBannerSection: some View {
        if vehicleUnknownSessionWarning.isVisible {
            Section {
                IOSConnectionHistoryUnassignedBanner(
                    warning: vehicleUnknownSessionWarning,
                    onAction: sendVehicleUnknownSessionWarningAction
                )
            }
        }
    }

    /// `IOSConnectionHistoryRoute` に対応する遷移先画面を返します。
    ///
    /// 責務: 車両別絞り込み一覧、セッション詳細、車両コンディション総括の遷移先を解決します。
    /// - Parameter route: 選択された履歴遷移ルート。
    /// - Returns: 対応する遷移先ビュー。
    @ViewBuilder
    private func destinationView(for route: IOSConnectionHistoryRoute) -> some View {
        switch route {
        case let .vehicleSessions(groupID):
            IOSConnectionHistoryVehicleSessionsView(groupID: groupID, state: state, send: send)
        case let .sessionDetail(sessionID):
            sessionDetail(sessionID)
        case let .vehicleCondition(vehicleID):
            IOSVehicleConditionSummaryView(
                vehicleID: vehicleID,
                state: vehicleConditionSummaryState,
                send: sendVehicleConditionSummary
            )
        }
    }

    /// セッション詳細の遷移先画面を返します。
    ///
    /// 責務: 1件のセッションIDを、該当するセッションの詳細画面へ変換します。
    /// - Parameter id: 表示するセッションの識別子。
    /// - Returns: セッション詳細画面。対象セッションが見つからない場合は空。
    @ViewBuilder
    private func sessionDetail(_ id: ConnectionSessionID) -> some View {
        if let session = state.sessions.first(where: { $0.id == id }) {
            IOSConnectionSessionDetailView(
                session: session,
                send: send,
                analysisState: analysisState,
                sendAnalysis: sendAnalysis,
                drivingRouteState: drivingRouteState,
                sendDrivingRoute: sendDrivingRoute,
                routeAnalysisState: routeAnalysisState,
                sendRouteAnalysis: sendRouteAnalysis,
                roadRegulationReviewState: roadRegulationReviewState,
                sendRoadRegulationReview: sendRoadRegulationReview,
                isDeleting: state.deletingSessionID == session.id,
                drivingKPIState: drivingKPIState,
                sendDrivingKPI: sendDrivingKPI
            )
        }
    }

    /// 最新のセッション集合と車両グループ集合へナビゲーションパスを整合させます。
    ///
    /// 責務: 削除や車両変更によって存在しなくなった遷移先を安全にポップし、総括画面が閉じた場合は `.dismissed` を送出します。
    private func reconcileNavigation() {
        let previousConditionVehicleID = navigationState.activeVehicleConditionID
        navigationState.reconcile(
            availableSessionIDs: Set(state.sessions.map(\.id)),
            availableGroupIDs: Set(state.vehicleGroups.map(\.id))
        )
        if let previousConditionVehicleID,
           navigationState.activeVehicleConditionID != previousConditionVehicleID,
           vehicleConditionSummaryState.selectedVehicleID == previousConditionVehicleID {
            sendVehicleConditionSummary(.dismissed)
        }
    }

    /// alert 本文の表示元を `Text` へ変換します。
    ///
    /// 責務: 1件の alert 本文をローカライズ文言またはRaw集計入りの警告文へ変換します。
    /// - Parameter message: Applicationが準備した alert 本文。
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
