#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 版独自 PID 探索・ログ Hex 数式ラボ（Screen #28 `NavigationSplitView` 2 ペイン）の画面ルートです。
struct MacOSPIDExplorerView: View {
    /// 現在の探索・数式ラボ・コミュニティ同期状態です。
    let state: PIDExplorerState
    /// セッション Hex ラボで選択できる記録済みセッション一覧です。
    let availableSessions: [ConnectionSession]
    /// 操作送出先です。
    let send: (PIDExplorerAction) -> Void

    @State private var selection: MacOSPIDExplorerPresentation.SidebarSelection?
    @State private var searchQuery = ""
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.locale) private var locale

    /// macOS 独自 PID 探索画面を生成します。
    ///
    /// 責務: `PIDExplorerState` と型付き操作ハンドラ、任意のセッション一覧を受け取って画面を初期化します。
    init(
        state: PIDExplorerState,
        availableSessions: [ConnectionSession] = [],
        send: @escaping (PIDExplorerAction) -> Void
    ) {
        self.state = state
        self.availableSessions = availableSessions
        self.send = send
    }

    /// 常時表示 `experimental` 警告バナー・`NavigationSplitView` 2 ペイン・統合ツールバー・Screen #29 シートを構成します。
    ///
    /// 責務: 画面表示・`scenePhase` バックグラウンド遷移・画面離脱時の探索停止と選択状態の整合管理を統括します。
    var body: some View {
        VStack(spacing: 0) {
            topBannerStrip
            NavigationSplitView {
                MacOSPIDExplorerSidebarPane(
                    state: state,
                    selection: $selection,
                    searchQuery: $searchQuery,
                    availableSessions: availableSessions,
                    send: send
                )
            } detail: {
                MacOSPIDExplorerFormulaPane(
                    state: state,
                    selection: selection,
                    send: send
                )
            }
        }
        .toolbar { explorerToolbar }
        .onAppear { handleAppear() }
        .onChange(of: state) { _, nextState in
            selection = MacOSPIDExplorerPresentation.resolvedSelection(current: selection, in: nextState)
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background, state.isDiscoveryActive {
                send(.stopDiscovery)
            }
        }
        .onDisappear {
            if state.isDiscoveryActive {
                send(.stopDiscovery)
            }
        }
        .sheet(isPresented: submissionSheetBinding) { submissionSheet }
        .sheet(isPresented: reliabilitySheetBinding) { reliabilitySheet }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-pid-explorer-screen")
    }

    /// 画面上部に常時配置する `experimental` オレンジ警告バナーとインライン通知バーです。
    private var topBannerStrip: some View {
        VStack(spacing: DesignSpacingTokens.xs) {
            MacOSPIDExplorerOriginBadge(
                variant: .experimentalBanner(MacOSPIDExplorerPresentation.experimentalWarningBanner(for: state))
            )
            if let banner = MacOSPIDExplorerPresentation.mainInlineBanner(for: state) {
                MacOSPIDExplorerOriginBadge(
                    variant: .inlineBanner(banner, dismissAction: { send(.clearInlineMessages) })
                )
            }
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundPrimary)
    }

    /// 統合ツールバーの操作項目群を構築します。
    @ToolbarContentBuilder
    private var explorerToolbar: some ToolbarContent {
        let toolbarState = MacOSPIDExplorerPresentation.ToolbarState(
            state: state,
            selectedCatalogEntry: selectedCatalogEntry
        )
        ToolbarItemGroup(placement: .primaryAction) {
            ForEach(toolbarState.allItems) { item in
                toolbarButton(for: item)
            }
        }
    }

    /// 1 件のツールバー項目仕様をスタイル・ヘルプ・識別子付きのボタンへ変換します。
    ///
    /// 責務: 主要操作のシアン強調、無効状態、ツールチップを `MacOSPIDExplorerPresentation` に従って描画します。
    @ViewBuilder
    private func toolbarButton(for item: MacOSPIDExplorerPresentation.ToolbarItemContent) -> some View {
        let button = Button {
            handleToolbarAction(item.action)
        } label: {
            Label(LocalizedStringKey(item.titleKey), systemImage: item.symbolName)
        }
        .help(LocalizedStringKey(item.helpKey))
        .disabled(!item.isEnabled)
        .accessibilityIdentifier(item.accessibilityIdentifier)

        if item.isProminent {
            button
                .buttonStyle(.borderedProminent)
                .tint(DesignColorTokens.accentCyan)
        } else {
            button
        }
    }

    /// ツールバーボタン操作を対応する `PIDExplorerAction` へ変換して送出します。
    ///
    /// 責務: ライブ探索開始/停止・リセット・コミュニティ同期・新規ドラフト・投稿シート起動を処理します。
    private func handleToolbarAction(_ action: MacOSPIDExplorerPresentation.ToolbarItemContent.Action) {
        switch action {
        case let .toggleDiscovery(isActive):
            send(isActive ? .stopDiscovery : .startDiscovery)
        case .resetObservations:
            send(.resetDiscoveryObservations)
        case .refreshCommunity:
            send(.refreshCommunityCatalog(forceRefresh: true))
        case .beginNewDraft:
            selection = .newDraft
            send(.beginNewDraft)
        case let .submitSelectedCustomPID(customID):
            send(.presentSubmissionSheet(customPIDID: customID))
        }
    }

    /// 現在左ペインで選択中のカタログ項目を解決します。
    private var selectedCatalogEntry: PIDExplorerState.CatalogEntryItem? {
        guard case let .catalogEntry(id) = selection else { return nil }
        return state.catalogEntries.first { $0.id == id }
    }

    /// コミュニティ投稿シート（Screen #29）の表示バインディングです。
    private var submissionSheetBinding: Binding<Bool> {
        Binding(
            get: { state.submissionSheet.isPresented },
            set: { if !$0 { send(.dismissSubmissionSheet) } }
        )
    }

    /// 信頼性報告シート（Screen #29）の表示バインディングです。
    private var reliabilitySheetBinding: Binding<Bool> {
        Binding(
            get: { state.reliabilityReportSheet.isPresented },
            set: { if !$0 { send(.dismissReliabilityReportSheet) } }
        )
    }

    /// コミュニティ投稿 2 カラムシートを構築します。
    private var submissionSheet: some View {
        let targetCustom = state.customDefinitions.first { $0.id == state.submissionSheet.targetCustomPIDID }
        let score = targetCustom.flatMap { state.reliabilityScoresByDefinitionKey[$0.definition.definitionKey] }
        return MacOSPIDExplorerSubmissionSheet(
            mode: .submission(state.submissionSheet),
            customDefinition: targetCustom,
            reliabilityScore: score,
            send: send
        )
        .environment(\.locale, locale)
    }

    /// 信頼性報告 2 カラムシートを構築します。
    private var reliabilitySheet: some View {
        let score = state.reliabilityReportSheet.targetDefinition
            .flatMap { state.reliabilityScoresByDefinitionKey[$0.definitionKey] }
        return MacOSPIDExplorerSubmissionSheet(
            mode: .reliabilityReport(state.reliabilityReportSheet),
            customDefinition: nil,
            reliabilityScore: score,
            send: send
        )
        .environment(\.locale, locale)
    }

    /// 画面初期表示時のデータ読込と左ペイン選択同期を行います。
    ///
    /// 責務: 初期状態スナップショットとローカル定義・コミュニティカタログを読み込みます。
    private func handleAppear() {
        selection = MacOSPIDExplorerPresentation.resolvedSelection(current: selection, in: state)
        send(.loadInitialData)
    }
}
#endif
