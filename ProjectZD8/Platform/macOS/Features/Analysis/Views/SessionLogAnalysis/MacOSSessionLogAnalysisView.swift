#if os(macOS)
import SwiftUI

/// macOS 向けに保存済み PID ログを統合ツールバー・メイン解析領域・右 Inspector（300pt）の構成で描画します。
///
/// ライフサイクル開始は `.task(id: session.id)` に一本化し、`.onDisappear` で 3 モデルへ
/// `.sessionHidden(session.id)` を送出して遷移レースおよびリソース残留を防止します。
struct MacOSSessionLogAnalysisView: View {
    /// 表示するセッションです。
    let session: ConnectionSession
    /// Analysis が提供する時系列解析状態です。
    let state: SessionLogAnalysisState
    /// Analysis の型付き操作を Application へ通知します。
    let send: (SessionLogAnalysisAction) -> Void
    /// 走行ルート（色分けとグラフ連動）の表示状態です。
    let routeAnalysisState: RouteAnalysisState
    /// 走行ルートの型付き操作を Application へ通知します。
    let sendRouteAnalysis: (RouteAnalysisAction) -> Void
    /// 交通規制の照合の表示状態です。
    let roadRegulationReviewState: SessionRoadRegulationReviewState
    /// 交通規制の照合の型付き操作を Application へ通知します。
    let sendRoadRegulationReview: (SessionRoadRegulationReviewAction) -> Void

    /// 現在選択中の解析表示モードです（初期表示は `.overview`）。
    @State private var mode: SessionLogAnalysisMode = .overview
    /// 右 Inspector ペインの表示状態です（初期展開は `true`）。
    @State private var isInspectorPresented = true
    /// 折れ線グラフへ表示する PID です。
    @State private var selectedSeriesID: OBDPIDRequest?
    /// 散布図へ表示する PID 組です。
    @State private var selectedRelationshipID: String?
    /// 遷移前画面へ戻す環境操作です。
    @Environment(\.dismiss) private var dismiss

    /// 読込段階から本文の内容を決める判定です。
    private let contentPolicy = SessionLogAnalysisContentPolicy()
    /// 走行ルートと解析の読込段階から交通規制照合の準備状態を決める判定です。
    private let reviewReadinessResolver = SessionRoadRegulationReviewReadinessResolver()

    /// 統合ヘッダーバー・メイン解析領域・右 Inspector の 3 領域を描画します。
    ///
    /// 責務: 1 件のセッション解析状態を、二重 `NavigationSplitView` を使わない統合ワークスペースへ変換します。
    var body: some View {
        VStack(spacing: 0) {
            MacOSSessionLogAnalysisToolbar(
                session: session,
                mode: $mode,
                isInspectorPresented: $isInspectorPresented,
                onBack: { dismiss() }
            )
            Rectangle()
                .fill(DesignColorTokens.separator)
                .frame(height: 1)
            workspaceBody
        }
        .background(DesignColorTokens.backgroundGrouped)
        .navigationTitle("analysis.title")
        .navigationBarBackButtonHidden(true)
        .task(id: session.id) { startSession() }
        .onDisappear { cleanupAnalysis() }
        .onChange(of: state.phase) { _, _ in reportLoadedTimeline() }
        .onChange(of: reviewReadiness, initial: true) { _, readiness in
            sendRoadRegulationReview(.readinessChanged(session.id, readiness))
        }
        .onChange(of: roadRegulationReviewState.overlays) { _, overlays in
            sendRouteAnalysis(.overlaysChanged(overlays))
        }
        .onChange(of: state.pidSeries.map(\.id)) { _, _ in selectDefaults() }
        .onChange(of: state.relationships.map(\.id)) { _, _ in selectDefaults() }
        .accessibilityIdentifier("macos-session-log-analysis")
    }

    /// 左メイン解析領域と右 Inspector ペインを水平配置するワークスペース本体です。
    private var workspaceBody: some View {
        HStack(spacing: 0) {
            ScrollView {
                selectedContent
                    .padding(DesignSpacingTokens.xl)
                    .frame(maxWidth: MacOSRouteAnalysisMetrics.mainContentMaxWidth, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .top)
            }
            .frame(minWidth: MacOSRouteAnalysisMetrics.mainMinWidth, maxWidth: .infinity, maxHeight: .infinity)
            .background(DesignColorTokens.backgroundGrouped)

            if isInspectorPresented {
                Rectangle()
                    .fill(DesignColorTokens.separator)
                    .frame(width: 1)
                MacOSSessionLogAnalysisInspector(
                    analysisState: state,
                    roadRegulationReviewState: roadRegulationReviewState,
                    sendRoadRegulationReview: sendRoadRegulationReview,
                    onSelectRoadRegulationRow: selectRoadRegulationRow
                )
            }
        }
    }

    /// 選択中の表示モードと読込段階に対応する本文を描画します。
    ///
    /// 責務: `.route` 時は Raw 読込失敗バナーを添えつつルート表示を独立描画し、
    /// 他モードは `SessionLogAnalysisContent` の各段階に応じて描画します。
    @ViewBuilder
    private var selectedContent: some View {
        let content = contentPolicy.content(for: state)
        if mode == .route {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
                errorOrConfirmationCard(for: content, isCompact: true)
                MacOSSessionLogAnalysisRouteSection(
                    session: session,
                    state: routeAnalysisState,
                    performanceSummary: state.performanceSummary,
                    send: sendRouteAnalysis
                )
            }
        } else {
            timelineContent(for: content)
        }
    }

    /// 時系列の読込段階に対応する本文を描画します。
    ///
    /// 責務: `SessionLogAnalysisContent` の各段階に応じてエラー・ダウンロード進捗・空状態・解析結果を描画します。
    @ViewBuilder
    private func timelineContent(for content: SessionLogAnalysisContent) -> some View {
        switch content {
        case .awaitingDownloadConfirmation, .failed, .partialFailure:
            errorOrConfirmationCard(for: content, isCompact: false)
        case .downloading(let progress):
            MacOSSessionLogAnalysisDownloadProgress(progress: progress)
        case .initialLoading:
            ProgressView("analysis.loading")
                .frame(maxWidth: .infinity)
                .padding(DesignSpacingTokens.xl)
        case .empty:
            ContentUnavailableView(
                "analysis.empty.title",
                systemImage: "waveform.slash",
                description: Text("analysis.empty.body")
            )
        case .results(let showsProgress):
            VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                if showsProgress {
                    MacOSSessionLogAnalysisLoadingProgress(
                        loadedCount: state.timeline.count,
                        totalCount: state.totalSampleCount
                    )
                }
                modeContent
            }
        }
    }

    /// 失敗・途中失敗・取得確認待ちのカードまたはコンパクトバナーを構築します。
    ///
    /// 責務: 解析本文内容から該当する場合のみ `MacOSSessionLogAnalysisErrorCard` を生成し、通常/コンパクト表示で共通利用します。
    @ViewBuilder
    private func errorOrConfirmationCard(for content: SessionLogAnalysisContent, isCompact: Bool) -> some View {
        switch content {
        case .failed(let failureKey):
            MacOSSessionLogAnalysisErrorCard(
                kind: .failed(failureKey: failureKey),
                isCompact: isCompact,
                onAction: { send(.retryRequested) }
            )
        case let .partialFailure(failureKey, loadedCount, totalCount):
            MacOSSessionLogAnalysisErrorCard(
                kind: .partialFailure(failureKey: failureKey, loadedCount: loadedCount, totalCount: totalCount),
                isCompact: isCompact,
                onAction: { send(.retryRequested) }
            )
        case .awaitingDownloadConfirmation(let byteCount):
            MacOSSessionLogAnalysisErrorCard(
                kind: .awaitingDownloadConfirmation(byteCount: byteCount),
                isCompact: isCompact,
                onAction: { send(.downloadConfirmed) }
            )
        case .downloading, .initialLoading, .empty, .results:
            EmptyView()
        }
    }

    /// `.overview` / `.trends` / `.relationships` の各モード内容を描画します。
    @ViewBuilder
    private var modeContent: some View {
        switch mode {
        case .overview:
            MacOSSessionLogAnalysisOverview(
                session: session,
                sampleCount: state.timeline.count,
                decodedCount: state.decodedSampleCount,
                rawOnlyCount: state.rawOnlySampleCount,
                summary: state.performanceSummary,
                componentInsights: state.componentInsights
            )
        case .trends:
            MacOSSessionLogAnalysisTrendCard(
                seriesList: state.pidSeries,
                selectedSeriesID: $selectedSeriesID
            )
        case .relationships:
            MacOSSessionLogAnalysisRelationshipCard(
                relationships: state.relationships,
                selectedRelationshipID: $selectedRelationshipID
            )
        case .route:
            EmptyView()
        }
    }

    /// セッション表示開始時に 3 モデルへ初期アクションを送出します。
    ///
    /// 責務: Raw 解析・走行ルート・交通規制照合の準備状態を同期起動し、初期選択項目と読込済み時系列を反映します。
    private func startSession() {
        if state.sessionID != session.id {
            send(.sessionSelected(session))
        }
        sendRouteAnalysis(.sessionShown(session))
        sendRoadRegulationReview(.readinessChanged(session.id, reviewReadiness))
        selectDefaults()
        reportLoadedTimeline()
    }

    /// 画面離脱時に 3 モデルへセッション ID 一致ガード付きクリーンアップを送出します。
    ///
    /// 責務: 遅延離脱や別セッション切替による誤消去を防ぎつつ、解析・ルート・規制照合の状態を解放します。
    private func cleanupAnalysis() {
        send(.sessionHidden(session.id))
        sendRouteAnalysis(.sessionHidden(session.id))
        sendRoadRegulationReview(.sessionHidden(session.id))
    }

    /// 交通規制の一覧行を選んだ操作を送出し、必要に応じてルートモードへ切り替えます。
    ///
    /// 責務: 行選択を送り、解除でなければ対象規制オーバーレイへ色分けを切り替えて `.route` モードを表示します。
    /// - Parameter row: 選択された交通規制行。
    private func selectRoadRegulationRow(_ row: SessionRoadRegulationReviewRow) {
        let isDeselecting = roadRegulationReviewState.selectedRowID == row.id
        sendRoadRegulationReview(.rowSelected(row.id))
        guard !isDeselecting else { return }
        sendRouteAnalysis(.colorSourceSelected(.overlay(id: row.overlayID)))
        if mode != .route {
            mode = .route
        }
    }

    /// 走行ルートと解析の読込段階から決めた、交通規制の照合を始められるかの段階です。
    private var reviewReadiness: SessionRoadRegulationReviewReadiness {
        reviewReadinessResolver.readiness(
            for: session.id,
            routeSessionID: routeAnalysisState.sessionID,
            routePhase: routeAnalysisState.phase,
            analysisSessionID: state.sessionID,
            analysisPhase: state.phase
        )
    }

    /// 時系列を読み終えていれば、走行ルートのモデルへ渡します。
    ///
    /// 責務: 表示中のセッションの時系列が `.loaded` の時だけ `timelineLoaded` を送出します。
    private func reportLoadedTimeline() {
        guard state.phase == .loaded, state.sessionID == session.id else { return }
        sendRouteAnalysis(.timelineLoaded(session.id, state.timeline))
    }

    /// 読込済み系列から未選択の折れ線と散布図へ初期値を設定します。
    ///
    /// 責務: 現在の解析系列を未選択 Picker の先頭選択へ反映します。
    private func selectDefaults() {
        if selectedSeriesID == nil { selectedSeriesID = state.pidSeries.first?.id }
        if selectedRelationshipID == nil { selectedRelationshipID = state.relationships.first?.id }
    }
}
#endif
