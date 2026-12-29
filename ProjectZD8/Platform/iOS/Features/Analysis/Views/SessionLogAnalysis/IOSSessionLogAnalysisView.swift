#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone 向けに保存済み PID ログを概要・推移・相関・ルート（地図＋交通規制照合）へ整理して表示します。
struct IOSSessionLogAnalysisView: View {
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
    /// 実験的 PID（検証用）を表示するかどうかです。
    var showsExperimentalPIDs: Bool = false
    /// 独自 PID 探索・数式ラボモデルです（未注入時は環境値から解決します）。
    var pidExplorer: PIDExplorerModel? = nil

    /// 環境から受け取る独自 PID 探索モデルです。
    @Environment(PIDExplorerModel.self) private var environmentPIDExplorer: PIDExplorerModel?
    /// 独自 PID 探索シートの表示状態です。
    @State private var isPIDExplorerPresented = false

    /// 現在選択中の解析表示モードです（初期表示は `.overview`）。
    @State private var mode: SessionLogAnalysisMode = .overview
    /// 定義リビジョン `ⓘ` シート表示用アイテムです。
    @State private var selectedInspectorItem: DesignCalculationInspectorItem?
    /// 折れ線グラフへ表示する PID です。
    @State private var selectedSeriesID: OBDPIDRequest?
    /// 折れ線グラフ上で強調・選択する時刻です。
    @State private var selectedTrendDate: Date?
    /// 散布図へ表示する PID 組です。
    @State private var selectedRelationshipID: String?
    /// 交通規制の照合の行を選ぶたびに増やし、走行ルートの表示へのスクロールを要求する番号です。
    @State private var routeScrollRequest = 0
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// ユーザーの動きを減らす設定です。
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    /// スクロールで戻る先の、走行ルートの表示の識別子です。
    private static let routeScrollID = "ios-analysis-route-scroll-target"
    /// 読込段階から本文の内容を決める判定です。
    private let contentPolicy = SessionLogAnalysisContentPolicy()
    /// 走行ルートと解析の読込段階から、交通規制の照合を始められるかを決める判定です。
    private let reviewReadinessResolver = SessionRoadRegulationReviewReadinessResolver()

    /// 4 モードの解析コンテンツ、上部固定 Liquid Glass ピッカー、3 モデルのライフサイクル配線を構築します。
    ///
    /// 責務: `.task(id: session.id)` での読込開始と `.onDisappear` での ID 一致クリーンアップを一元管理します。
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                    IOSSessionLogAnalysisHeaderCard(
                        session: session,
                        sampleCount: state.timeline.count,
                        decodedCount: state.decodedSampleCount,
                        rawOnlyCount: state.rawOnlySampleCount,
                        appliedInspector: state.appliedInspectorPresentation,
                        onOpenInspector: openAppliedDefinitionInspector
                    )
                    selectedContent
                }
                .padding(.horizontal, DesignSpacingTokens.margin)
                .padding(.vertical, DesignSpacingTokens.md)
            }
            .onChange(of: routeScrollRequest) { _, _ in
                scrollToRouteSection(proxy: proxy)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            modePickerBar
        }
        .background(DesignColorTokens.backgroundGrouped.ignoresSafeArea())
        .navigationTitle("analysis.title")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: session.id) {
            startSessionAnalysis()
        }
        .onChange(of: state.phase) { _, _ in reportLoadedTimeline() }
        .onChange(of: reviewReadiness, initial: true) { _, readiness in
            sendRoadRegulationReview(.readinessChanged(session.id, readiness))
        }
        .onChange(of: roadRegulationReviewState.overlays) { _, overlays in
            sendRouteAnalysis(.overlaysChanged(overlays))
        }
        .onDisappear { cleanupAnalysis() }
        .onChange(of: state.pidSeries.map(\.id)) { _, _ in selectDefaults() }
        .onChange(of: state.relationships.map(\.id)) { _, _ in selectDefaults() }
        .sheet(item: $selectedInspectorItem) { item in
            DesignCalculationInspectorSheet(item: item)
        }
        .sheet(isPresented: $isPIDExplorerPresented) {
            if let explorer = pidExplorer ?? environmentPIDExplorer {
                NavigationStack {
                    IOSPIDExplorerView(
                        model: explorer,
                        availableSessions: [session],
                        onClose: { isPIDExplorerPresented = false }
                    )
                }
                .environment(\.locale, locale)
            }
        }
        .accessibilityIdentifier("ios-session-log-analysis")
    }

    /// 上部固定の 4 セグメント Liquid Glass モードピッカーです。
    private var modePickerBar: some View {
        Picker("analysis.mode.title", selection: $mode) {
            ForEach(SessionLogAnalysisMode.allCases) { item in
                Text(LocalizedStringKey(item.titleKey)).tag(item)
            }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .tint(DesignColorTokens.accentCyan)
        .designSurface(.controlGlass(cornerRadius: DesignRadiusTokens.capsule, isInteractive: true))
        .padding(.horizontal, DesignSpacingTokens.margin)
        .padding(.vertical, DesignSpacingTokens.sm)
        .accessibilityIdentifier("ios-analysis-mode")
    }

    /// 選択中の表示モードと読込段階に対応する本文を描画します。
    @ViewBuilder
    private var selectedContent: some View {
        let content = contentPolicy.content(for: state)
        if mode == .route {
            routeContent(for: content)
        } else {
            timelineContent(for: content)
        }
    }

    /// ルート表示モードの本文（必要時のインライン警告＋地図＋交通規制照合）です。
    ///
    /// 責務: `SessionLogAnalysisContentPolicy` の判定に応じてコンパクトな警告または取得確認を添え、ルートと規制照合を描画します。
    /// - Parameter content: 解析状態の判定済み本文内容。
    @ViewBuilder
    private func routeContent(for content: SessionLogAnalysisContent) -> some View {
        errorOrConfirmationView(for: content, isCompact: true)
        IOSSessionLogAnalysisRouteSection(
            state: routeAnalysisState,
            distanceText: routeDistanceText,
            send: sendRouteAnalysis
        )
        .id(Self.routeScrollID)
        IOSSessionLogAnalysisRoadRegulationSection(
            state: roadRegulationReviewState,
            onFilterChanged: { sendRoadRegulationReview(.filterChanged($0)) },
            onRowSelected: selectRoadRegulationRow,
            onRetry: { sendRoadRegulationReview(.retryRequested) },
            onBatchImport: { sendRoadRegulationReview(.batchImportRequested) },
            onBatchRetry: { sendRoadRegulationReview(.batchRetryRequested) },
            onBatchCancel: { sendRoadRegulationReview(.batchCancelRequested) },
            onBatchDismiss: { sendRoadRegulationReview(.batchResultDismissed) }
        )
    }

    /// 時系列の読込段階に対応する本文を描画します。
    ///
    /// 責務: `SessionLogAnalysisContent` の各段階に応じて取得確認・進捗・空状態・エラー・解析結果へ分岐します。
    /// - Parameter content: 解析状態の判定済み本文内容。
    @ViewBuilder
    private func timelineContent(for content: SessionLogAnalysisContent) -> some View {
        switch content {
        case .awaitingDownloadConfirmation, .failed, .partialFailure:
            errorOrConfirmationView(for: content, isCompact: false)
        case .downloading(let progress):
            IOSSessionLogAnalysisDownloadProgress(progress: progress)
        case .initialLoading:
            ProgressView("analysis.loading")
                .tint(DesignColorTokens.accentCyan)
                .frame(maxWidth: .infinity)
                .padding(DesignSpacingTokens.xl)
        case .empty:
            ContentUnavailableView(
                "analysis.empty.title",
                systemImage: "waveform.slash",
                description: Text("analysis.empty.body")
            )
            .padding(DesignSpacingTokens.lg)
            .designSurface(.contentCard)
        case .results(let showsProgress):
            if showsProgress {
                IOSSessionLogAnalysisLoadingProgress(
                    loadedCount: state.timeline.count,
                    totalCount: state.totalSampleCount
                )
            }
            modeContent
            experimentalPIDSection
        }
    }

    /// `showsExperimentalPIDs == true` かつ実験的サンプル存在時に表示する検証用セクションです。
    @ViewBuilder
    private var experimentalPIDSection: some View {
        let experimental = SessionExperimentalPIDSectionPresentation.build(
            from: state.timeline,
            showsExperimentalPIDs: showsExperimentalPIDs,
            locale: locale
        )
        let activeExplorer = pidExplorer ?? environmentPIDExplorer
        if !experimental.isEmpty {
            IOSSessionLogAnalysisExperimentalSection(
                presentation: experimental,
                onTryFormula: activeExplorer.map { explorer in
                    { entry in openPIDExplorer(with: entry, using: explorer) }
                }
            )
        }
    }

    /// 実験的 PID の生 Hex と受信ヘッダーを `PIDExplorerModel` へ引き継ぎ、探索シートを開きます。
    ///
    /// 責務: 対象セッションの車両コンテキストを同期した上で `applyExternalHexToEditor` を送出し、数式ラボを起動します。
    /// - Parameters:
    ///   - entry: 「この Hex で数式を試す」が押された実験的 PID 表示エントリ。
    ///   - explorer: 引き継ぎ先の独自 PID 探索モデル。
    private func openPIDExplorer(
        with entry: SessionExperimentalPIDSectionPresentation.Entry,
        using explorer: PIDExplorerModel
    ) {
        let vehicle = session.vehicle
        let modelCode = explorer.state.selectedVehicleID == vehicle?.id ? explorer.state.selectedVehicleModelCode : nil
        explorer.send(.vehicleContextChanged(vehicleID: vehicle?.id, modelCode: modelCode))
        explorer.send(.applyExternalHexToEditor(
            service: entry.id.service,
            pid: entry.id.pid,
            header: entry.id.header,
            responseHeader: entry.responseHeader,
            rawBytes: entry.rawHexBytes
        ))
        isPIDExplorerPresented = true
    }

    /// 適用 PID 定義リビジョン・採用ソースの `ⓘ` インスペクターシートを開きます。
    ///
    /// 責務: `SessionLogAnalysisState.appliedInspectorPresentation` を `IOSAnalysisInspectorAdapter` 経由で提示します。
    private func openAppliedDefinitionInspector() {
        guard let inspector = state.appliedInspectorPresentation else { return }
        selectedInspectorItem = IOSAnalysisInspectorAdapter.makeItem(
            from: inspector,
            id: "session-applied-definitions"
        )
    }

    /// 失敗・部分失敗・取得確認待ちのカードまたはコンパクトバナーを構築します。
    ///
    /// 責務: 該当状態だけをエラー／取得確認 View へ変換し、ルートモードと時系列モードで共通利用します。
    /// - Parameters:
    ///   - content: 解析状態の判定済み本文内容。
    ///   - isCompact: ルートモード上部のコンパクト表示なら `true`。
    @ViewBuilder
    private func errorOrConfirmationView(for content: SessionLogAnalysisContent, isCompact: Bool) -> some View {
        switch content {
        case .failed(let failureKey):
            IOSSessionLogAnalysisErrorCard(
                kind: .failed(failureKey: failureKey),
                isCompact: isCompact,
                onRetry: { send(.retryRequested) }
            )
        case .partialFailure(let failureKey, let loadedCount, let totalCount):
            IOSSessionLogAnalysisErrorCard(
                kind: .partialFailure(failureKey: failureKey, loadedCount: loadedCount, totalCount: totalCount),
                isCompact: isCompact,
                onRetry: { send(.retryRequested) }
            )
        case .awaitingDownloadConfirmation(let byteCount):
            IOSSessionLogAnalysisDownloadConfirmationCard(
                byteCount: byteCount,
                onConfirm: { send(.downloadConfirmed) }
            )
        case .downloading, .initialLoading, .empty, .results:
            EmptyView()
        }
    }

    /// 選択中の表示モードの解析結果を描画します。
    @ViewBuilder
    private var modeContent: some View {
        switch mode {
        case .overview:
            IOSSessionLogAnalysisOverview(
                session: session,
                summary: state.performanceSummary,
                componentInsights: state.componentInsights,
                observation: state.observation,
                narrativePhase: state.narrativePhase,
                onRequestNarrative: { send(.narrativeRequested) },
                onJumpToTimestamp: jumpToTimestamp
            )
        case .trends:
            IOSSessionLogAnalysisTrendCard(
                seriesList: state.pidSeries,
                selectedSeriesID: $selectedSeriesID,
                selectedDate: $selectedTrendDate
            )
        case .relationships:
            IOSSessionLogAnalysisRelationshipCard(
                relationships: state.relationships,
                selectedRelationshipID: $selectedRelationshipID
            )
        case .route:
            EmptyView()
        }
    }

    /// 走行ルート地図の右上ピルに表示する確定または推定距離です。未確定時は `nil` です。
    private var routeDistanceText: String? {
        SessionLogAnalysisTextFormatter(locale: locale)
            .availableDistanceText(session: session, summary: state.performanceSummary)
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

    /// 画面表示時に 3 モデルへ現在セッションの開始・同期通知を行います。
    ///
    /// 責務: 未選択時のみ `sessionSelected` を送り、ルート読込・規制照合準備・初期選択・時系列連携を同期します。
    private func startSessionAnalysis() {
        if state.sessionID != session.id {
            selectedSeriesID = nil
            selectedRelationshipID = nil
            selectedTrendDate = nil
            send(.sessionSelected(session))
        }
        sendRouteAnalysis(.sessionShown(session))
        sendRoadRegulationReview(.readinessChanged(session.id, reviewReadiness))
        selectDefaults()
        reportLoadedTimeline()
    }

    /// 画面離脱時に 3 モデルへセッション ID 一致ガード付きクリーンアップを送出します。
    ///
    /// 責務: 遅延離脱による他セッション状態の誤消去を防ぎつつ、進行中タスクと保持状態を片付けます。
    private func cleanupAnalysis() {
        selectedTrendDate = nil
        send(.sessionHidden(session.id))
        sendRouteAnalysis(.sessionHidden(session.id))
        sendRoadRegulationReview(.sessionHidden(session.id))
    }

    /// 時系列を読み終えていれば、走行ルートのモデルへ渡します。
    ///
    /// 責務: 表示中のセッションの時系列が `loaded` の時だけ、`timelineLoaded` を走行ルートの操作として送出します。
    private func reportLoadedTimeline() {
        guard state.phase == .loaded, state.sessionID == session.id else { return }
        sendRouteAnalysis(.timelineLoaded(session.id, state.timeline))
    }

    /// 交通規制の照合の行の選択を送出し、その区間を走行ルートの表示で示します。
    ///
    /// 責務: 行選択を送出し、解除でなければ対象規制オーバーレイへ色分けを切り替えて走行ルート位置へスクロールします。
    /// - Parameter row: 選ばれた行。
    private func selectRoadRegulationRow(_ row: SessionRoadRegulationReviewRow) {
        let isDeselecting = roadRegulationReviewState.selectedRowID == row.id
        sendRoadRegulationReview(.rowSelected(row.id))
        guard !isDeselecting else { return }
        sendRouteAnalysis(.colorSourceSelected(.overlay(id: row.overlayID)))
        routeScrollRequest += 1
    }

    /// 読込済み系列から未選択の折れ線と散布図へ初期値を設定します。
    ///
    /// 責務: 現在の解析系列を未選択 Picker の先頭選択へ反映します。
    private func selectDefaults() {
        if selectedSeriesID == nil { selectedSeriesID = state.pidSeries.first?.id }
        if selectedRelationshipID == nil { selectedRelationshipID = state.relationships.first?.id }
    }

    /// 注目イベント時刻のワンタップジャンプを処理します。
    ///
    /// 責務: ルート解析と連動グラフが利用可能ならルートへ遷移・時刻同期・スクロールし、ルート不在時は推移タブの対象 PID・時刻へ同期します。
    /// - Parameters:
    ///   - date: ジャンプ対象の実測時刻。
    ///   - request: 根拠となる OBD PID 要求。
    private func jumpToTimestamp(_ date: Date, request: OBDPIDRequest?) {
        if canJumpToRoute {
            let resolvedDate = clampedRouteTimestamp(for: date)
            mode = .route
            sendRouteAnalysis(.timeSelected(resolvedDate))
            Task { @MainActor in
                await Task.yield()
                routeScrollRequest += 1
            }
            return
        }
        if let request, state.pidSeries.contains(where: { $0.id == request }) {
            selectedSeriesID = request
        } else if selectedSeriesID == nil {
            selectedSeriesID = state.pidSeries.first?.id
        }
        selectedTrendDate = date
        mode = .trends
    }

    /// ルート画面への時刻ジャンプが有効かを判定します。
    private var canJumpToRoute: Bool {
        routeAnalysisState.phase == .ready
            && (routeAnalysisState.metricChart != nil || routeAnalysisState.elevationChart != nil)
    }

    /// ルート連動チャートの共通時間軸範囲へイベント時刻を収めます。
    ///
    /// 責務: 時計合わせや境界時刻のわずかなズレでカーソル解決が範囲外にならないよう `xDomain` 内にクランプします。
    private func clampedRouteTimestamp(for date: Date) -> Date {
        let layout = RouteAnalysisLinkedChartLayout(
            metricChart: routeAnalysisState.metricChart,
            elevationChart: routeAnalysisState.elevationChart
        )
        guard let domain = layout.xDomain else { return date }
        if date < domain.lowerBound { return domain.lowerBound }
        if date > domain.upperBound { return domain.upperBound }
        return date
    }

    /// 走行ルート領域へスクロールします。
    ///
    /// 責務: `accessibilityReduceMotion` に配慮してルート先頭へスクロールします。
    /// - Parameter proxy: `ScrollViewReader` のプロキシ。
    private func scrollToRouteSection(proxy: ScrollViewProxy) {
        if accessibilityReduceMotion {
            proxy.scrollTo(Self.routeScrollID, anchor: .top)
        } else {
            withAnimation { proxy.scrollTo(Self.routeScrollID, anchor: .top) }
        }
    }
}
#endif
