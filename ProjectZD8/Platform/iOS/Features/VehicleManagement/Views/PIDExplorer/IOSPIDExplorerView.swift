#if os(iOS)
import SwiftUI
import ZD8Domain

/// Screen #28 案A（王道 Apple HIG クリーン）の iOS 独自 PID 探索・数式ラボ・コミュニティ共有ルート画面です。
struct IOSPIDExplorerView: View {
    /// 探索・独自 PID 管理・コミュニティ同期を制御するモデルです。
    let model: PIDExplorerModel
    /// セッション Hex 抽出で参照可能な接続セッション一覧です。
    let availableSessions: [ConnectionSession]
    /// シート等で閉じる操作を受け取る場合の任意コールバックです。
    let onClose: (() -> Void)?

    /// 折りたたみ式数式ラボカードの展開状態です。
    @State private var isFormulaLabExpanded = false
    /// 初回表示の初期読込を 1 回に限定し、復帰時の意図しない上書き再同期を防ぐフラグです。
    @State private var hasLoadedInitialData = false
    /// アプリのフォアグラウンド／バックグラウンド遷移を監視する環境値です。
    @Environment(\.scenePhase) private var scenePhase

    /// iOS 独自 PID 探索画面を生成します。
    ///
    /// 責務: アプリ状態モデル・利用可能セッション一覧・任意閉じる導線を受け取ります。
    init(
        model: PIDExplorerModel,
        availableSessions: [ConnectionSession] = [],
        onClose: (() -> Void)? = nil
    ) {
        self.model = model
        self.availableSessions = availableSessions
        self.onClose = onClose
    }

    /// `.insetGrouped` リスト、ナビバー、モード切替、探索／数式ラボ／カタログ、投稿・報告シートを統括します。
    ///
    /// 責務: `.background` 遷移時および `.onDisappear` 時にライブ探索を確実に停止・占有解放します。
    var body: some View {
        List {
            headerAndModeSection
            IOSPIDExplorerFormulaCard(
                state: model.state,
                isExpanded: $isFormulaLabExpanded,
                send: model.send
            )
            IOSPIDExplorerDiscoverySection(
                state: model.state,
                availableSessions: availableSessions,
                onApplyToFormulaLab: { isFormulaLabExpanded = true },
                send: model.send
            )
            catalogSection
        }
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(LocalizedStringKey("pid_explorer.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { explorerToolbar }
        .sheet(item: activeSheetBinding) { sheetMode in
            IOSPIDExplorerSubmissionSheet(
                mode: sheetMode,
                state: model.state,
                send: model.send
            )
        }
        .onAppear { handleInitialAppear() }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background && model.isPIDDiscoveryActive {
                model.send(.stopDiscovery)
            }
        }
        .onChange(of: model.state.formulaDraft.editingCustomID) { _, _ in
            if IOSPIDExplorerPresentation.shouldAutoExpandFormulaLab(for: model.state) {
                isFormulaLabExpanded = true
            }
        }
        .onDisappear {
            if model.isPIDDiscoveryActive {
                Task { await model.stopDiscoveryAndWait() }
            }
        }
        .accessibilityIdentifier("ios-pid-explorer-view")
    }

    /// 上部 `experimental` オレンジ警告バナー・インライン通知・データ元 3 種バッジ・モード切替セクションです。
    ///
    /// 責務: 隔離警告を最上部へ常時配置し、モード切替と由来サマリーを片手操作しやすく提示します。
    private var headerAndModeSection: some View {
        Section {
            IOSPIDExplorerOriginBadge(
                .experimentalBanner(IOSPIDExplorerPresentation.experimentalWarningBanner(for: model.state))
            )
            .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
            if let banner = IOSPIDExplorerPresentation.mainInlineBanner(for: model.state) {
                IOSPIDExplorerOriginBadge(
                    .inlineBanner(banner) { model.send(.clearInlineMessages) }
                )
            }
            IOSPIDExplorerOriginBadge(.summary(model.state.dataOriginSummary))
            Picker(
                LocalizedStringKey("pid_explorer.mode.live_discovery"),
                selection: Binding(
                    get: { model.state.mode },
                    set: { model.send(.modeChanged($0)) }
                )
            ) {
                ForEach(PIDExplorerState.Mode.allCases, id: \.self) { mode in
                    Text(LocalizedStringKey(IOSPIDExplorerPresentation.modeTitleKey(for: mode))).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("ios-pid-explorer-mode-picker")
        }
    }

    /// 重複解決済み PID カタログ（公式・コミュニティ承認済み・端末独自）一覧セクションです。
    ///
    /// 責務: 由来バッジ・信頼性スコア・編集／確定／削除／コミュニティ投稿／信頼性報告の導線を一覧表示します。
    private var catalogSection: some View {
        Section {
            if model.state.catalogEntries.isEmpty {
                ContentUnavailableView(
                    LocalizedStringKey("pid_explorer.catalog.empty"),
                    systemImage: "list.bullet.rectangle"
                )
            } else {
                ForEach(model.state.catalogEntries) { entry in
                    catalogEntryRow(entry)
                }
            }
        } header: {
            HStack {
                Text(LocalizedStringKey("pid_explorer.catalog.title"))
                Spacer()
                Text("\(model.state.catalogEntries.count)")
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
            }
        }
        .accessibilityIdentifier("ios-pid-explorer-catalog-section")
    }

    /// カタログ 1 件分の表示と編集・投稿・信頼性報告アクションを描画します。
    ///
    /// 責務: データ元バッジ・`experimental` バッジ・信頼性スコア・投稿審査状態を等幅数字と色分けで提示します。
    private func catalogEntryRow(_ entry: PIDExplorerState.CatalogEntryItem) -> some View {
        VStack(alignment: .leading, spacing: IOSPIDExplorerPresentation.Layout.compactSpacing) {
            catalogEntryHeader(entry)
            catalogEntryDetails(entry)
            catalogEntryActions(entry)
        }
        .padding(.vertical, DesignSpacingTokens.xs)
    }

    /// カタログ行の見出し（名称・16進コード・データ元／実験バッジ）です。
    private func catalogEntryHeader(_ entry: PIDExplorerState.CatalogEntryItem) -> some View {
        HStack(spacing: IOSPIDExplorerPresentation.Layout.compactSpacing) {
            if let displayTitle = entry.displayTitle, !displayTitle.isEmpty {
                Text(verbatim: displayTitle)
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
            } else {
                Text(LocalizedStringKey(entry.definition.nameKey))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
            }
            Spacer(minLength: DesignSpacingTokens.xs)
            Text(verbatim: entry.formattedCode)
                .designNumericFont(DesignTypographyTokens.caption.monospaced().weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }

    /// データ元バッジ・`experimental` バッジ・投稿審査状態・信頼性スコアの補助行です。
    private func catalogEntryDetails(_ entry: PIDExplorerState.CatalogEntryItem) -> some View {
        let originBadge = IOSPIDExplorerPresentation.originBadge(for: entry.originBadge)
        return HStack(spacing: IOSPIDExplorerPresentation.Layout.compactSpacing) {
            IOSPIDExplorerOriginBadge(.single(originBadge))
            if entry.isExperimental {
                IOSPIDExplorerOriginBadge(.experimentalPill)
            }
            if let status = entry.communitySubmissionStatus, status != .notSubmitted {
                DesignStatusCapsuleBadge(
                    titleKey: IOSPIDExplorerPresentation.submissionStatusKey(for: status),
                    foregroundColor: DesignColorTokens.accentCyan,
                    backgroundColor: DesignColorTokens.accentCyan.opacity(0.12)
                )
            }
            Spacer(minLength: DesignSpacingTokens.xs)
            if let score = entry.reliabilityScore {
                let pct = Int((score.normalizedScore * 100).rounded())
                Text(verbatim: "\(pct)%")
                    .designNumericFont(DesignTypographyTokens.caption.weight(.bold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
                Text(LocalizedStringKey(IOSPIDExplorerPresentation.reliabilityGradeKey(for: score.grade)))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
    }

    /// 独自定義の編集・確定・投稿・削除および信頼性報告ボタン群です。
    ///
    /// 責務: 狭い iOS リスト行幅でも文字が縦潰れしないよう、主要操作と補助操作を役割ごとに段分けして配置します。
    private func catalogEntryActions(_ entry: PIDExplorerState.CatalogEntryItem) -> some View {
        VStack(alignment: .leading, spacing: IOSPIDExplorerPresentation.Layout.compactSpacing) {
            if let custom = entry.customDefinition {
                customPrimaryActions(custom)
                customSecondaryActions(custom, definition: entry.definition)
            } else {
                reliabilityReportButton(for: entry.definition)
            }
        }
        .font(DesignTypographyTokens.caption.weight(.semibold))
    }

    /// 端末独自 PID に対する主要操作（編集および保存／コミュニティ投稿）ボタン行です。
    ///
    /// 責務: 主要操作を 1 段目にまとめて配置し、幅不足時は縦並びへ自動切替します。
    private func customPrimaryActions(_ custom: CustomOBDPIDDefinition) -> some View {
        adaptiveActionRow {
            Button(LocalizedStringKey("garage.edit")) {
                model.send(.editCustomDefinition(custom))
                isFormulaLabExpanded = true
            }
            .buttonStyle(.bordered)
            .tint(DesignColorTokens.accentCyan)

            if custom.isDraft {
                Button(LocalizedStringKey("pid_explorer.action.save")) {
                    model.send(.finalizeDraft(custom.id))
                }
                .buttonStyle(.bordered)
                .tint(DesignColorTokens.accentCyan)
            } else {
                Button(LocalizedStringKey("pid_explorer.toolbar.submit_community")) {
                    model.send(.presentSubmissionSheet(customPIDID: custom.id))
                }
                .buttonStyle(.bordered)
                .tint(DesignColorTokens.accentCyan)
            }
        }
    }

    /// 端末独自 PID に対する補助・管理操作（信頼性報告および削除）ボタン行です。
    ///
    /// 責務: 信頼性報告（確定済み時のみ）と削除を 2 段目へ分離し、4 ボタン横並びによる文字潰れを防止します。
    private func customSecondaryActions(
        _ custom: CustomOBDPIDDefinition,
        definition: OBDPIDDefinition
    ) -> some View {
        adaptiveActionRow {
            if !custom.isDraft {
                reliabilityReportButton(for: definition)
            }
            Button(LocalizedStringKey("pid_explorer.action.delete_custom"), role: .destructive) {
                model.send(.deleteCustomPID(custom.id))
            }
            .buttonStyle(.bordered)
        }
    }

    /// カタログ定義に対する信頼性報告ボタンです。
    ///
    /// 責務: 該当定義の信頼性報告シートを開く操作を提供します。
    private func reliabilityReportButton(for definition: OBDPIDDefinition) -> some View {
        Button(LocalizedStringKey("pid_explorer.report.submit")) {
            model.send(.presentReliabilityReportSheet(definition))
        }
        .buttonStyle(.bordered)
        .tint(DesignColorTokens.textSecondary)
    }

    /// 横幅に収まる場合は横並び、収まらない場合は縦並びにフォールバックするアクション行コンテナです。
    ///
    /// 責務: 狭い画面幅や文字拡大時でもボタンラベルが 1 文字単位で縦潰れしないようレイアウトを適応させます。
    @ViewBuilder
    private func adaptiveActionRow<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: IOSPIDExplorerPresentation.Layout.compactSpacing) {
                content()
            }
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)

            VStack(alignment: .leading, spacing: IOSPIDExplorerPresentation.Layout.compactSpacing) {
                content()
            }
        }
    }

    /// ナビゲーションバーの同期・新規ドラフト・閉じるボタン群です。
    @ToolbarContentBuilder
    private var explorerToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                model.send(.refreshCommunityCatalog(forceRefresh: true))
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
            }
            .disabled(model.state.isSyncingCommunity || model.state.nonEmptyAccountIdentifier == nil)
            .accessibilityLabel(LocalizedStringKey("pid_explorer.toolbar.sync"))

            Button {
                model.send(.beginNewDraft)
                isFormulaLabExpanded = true
            } label: {
                Image(systemName: "plus")
            }
            .accessibilityLabel(LocalizedStringKey("pid_explorer.toolbar.new_draft"))
        }
        if let onClose {
            ToolbarItem(placement: .cancellationAction) {
                Button("common.close", action: onClose)
                    .accessibilityIdentifier("ios-pid-explorer-close")
            }
        }
    }

    /// コミュニティ投稿・信頼性報告シートの単一表示制御バインディングです。
    private var activeSheetBinding: Binding<IOSPIDExplorerSubmissionSheet.Mode?> {
        Binding(
            get: {
                if model.state.submissionSheet.isPresented { return .communitySubmission }
                if model.state.reliabilityReportSheet.isPresented { return .reliabilityReport }
                return nil
            },
            set: { newValue in
                guard newValue == nil else { return }
                if model.state.submissionSheet.isPresented {
                    model.send(.dismissSubmissionSheet)
                }
                if model.state.reliabilityReportSheet.isPresented {
                    model.send(.dismissReliabilityReportSheet)
                }
            }
        )
    }

    /// 初回表示時に 1 回だけ初期データ読込と数式ラボ展開判定を実行します。
    ///
    /// 責務: ピッカー復帰や画面再描画時の意図しないドラフト上書きや重複同期を防止します。
    private func handleInitialAppear() {
        guard !hasLoadedInitialData else { return }
        hasLoadedInitialData = true
        isFormulaLabExpanded = IOSPIDExplorerPresentation.shouldAutoExpandFormulaLab(for: model.state)
        model.send(.loadInitialData)
    }
}
#endif
