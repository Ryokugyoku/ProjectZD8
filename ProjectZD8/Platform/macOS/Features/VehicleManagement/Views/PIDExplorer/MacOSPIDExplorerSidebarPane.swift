#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 独自 PID 探索画面（Screen #28）の左ペイン（検索・フィルタ・サンプリング選択・固定値折りたたみ・3 種バッジ）を描画します。
struct MacOSPIDExplorerSidebarPane: View {
    /// 現在の探索・ラボ状態です。
    let state: PIDExplorerState
    /// 選択中の左ペイン行識別子です。
    @Binding var selection: MacOSPIDExplorerPresentation.SidebarSelection?
    /// 検索フィールドの入力文字列です。
    @Binding var searchQuery: String
    /// セッション Hex ラボで選択可能な記録済みセッション一覧です。
    let availableSessions: [ConnectionSession]
    /// 操作送出先です。
    let send: (PIDExplorerAction) -> Void

    /// 現在適用中のロケールです。
    @Environment(\.locale) private var locale

    @State private var isConstantValuesExpanded = false
    @State private var isManualTargetExpanded = false
    @State private var manualService: UInt8 = 0x22
    @State private var manualPIDText = ""
    @State private var manualHeaderText = ""
    @State private var manualResponseHeaderText = ""

    /// 左ペインの上部操作群と探索・抽出・カタログ一覧を構築します。
    ///
    /// 責務: モード切替・検索・変化ありフィルタ・16 件サンプリング選択・固定値折りたたみ・3 種データ元バッジを統括します。
    var body: some View {
        VStack(spacing: 0) {
            headerControls
            hairlineDivider
            if state.mode == .liveDiscovery {
                samplingSelectionBar
                hairlineDivider
            } else if !availableSessions.isEmpty {
                sessionPickerBar
                hairlineDivider
            }
            listContent
        }
        .frame(minWidth: 320, idealWidth: 360)
        .background(DesignColorTokens.backgroundElevated)
        .accessibilityIdentifier("macos-pid-explorer-sidebar")
    }

    /// モード切替・検索欄・変化ありフィルタ・データ元 3 種サマリーバッジ群です。
    private var headerControls: some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Picker("", selection: Binding(get: { state.mode }, set: { send(.modeChanged($0)) })) {
                ForEach(PIDExplorerState.Mode.allCases, id: \.self) { mode in
                    Text(LocalizedStringKey(MacOSPIDExplorerPresentation.modeTitleKey(for: mode))).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityIdentifier("macos-pid-explorer-mode-picker")

            HStack(spacing: DesignSpacingTokens.sm) {
                Image(systemName: "magnifyingglass").font(DesignTypographyTokens.footnote).foregroundStyle(DesignColorTokens.textSecondary)
                TextField("pid_explorer.sidebar.search", text: $searchQuery).textFieldStyle(.plain).font(DesignTypographyTokens.subheadline)
                if !searchQuery.isEmpty {
                    Button { searchQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(DesignColorTokens.textTertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, DesignSpacingTokens.sm)
            .padding(.vertical, 6)
            .background(DesignColorTokens.backgroundSecondary, in: shape)
            .overlay { shape.strokeBorder(DesignColorTokens.separatorSubtle, lineWidth: 1) }

            Toggle(isOn: Binding(get: { state.changedOnlyFilter }, set: { send(.changedOnlyFilterChanged($0)) })) {
                Text("pid_explorer.filter.changed_only").font(DesignTypographyTokens.caption.weight(.medium))
            }
            .toggleStyle(.checkbox)
            .tint(DesignColorTokens.accentCyan)
            .accessibilityIdentifier("macos-pid-explorer-changed-filter")

            HStack(spacing: DesignSpacingTokens.xs) {
                ForEach(MacOSPIDExplorerPresentation.originBadges(from: state.dataOriginSummary)) { badge in
                    MacOSPIDExplorerOriginBadge(variant: .origin(badge, showCount: true))
                }
                Spacer(minLength: 0)
            }
            .accessibilityIdentifier("macos-pid-explorer-origin-summary")
        }
        .padding(DesignSpacingTokens.md)
    }

    /// ライブ探索時の選択サンプリング件数（最大 16 件）と手動ターゲット追加欄です。
    private var samplingSelectionBar: some View {
        let count = state.selectedSamplingTargets.count
        let limit = PIDDiscoveryObservationPolicy.maxConcurrentSelections
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text("pid_explorer.row.sampling_selected")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Text(verbatim: "\(count) / \(limit)")
                    .designNumericFont(DesignTypographyTokens.caption.weight(.bold))
                    .foregroundStyle(count >= limit ? DesignColorTokens.warningPeakOrange : DesignColorTokens.accentCyan)
                Spacer(minLength: 0)
                if count > 0 {
                    Button("pid_explorer.action.clear_targets") { send(.clearSamplingTargets) }
                        .buttonStyle(.borderless)
                        .font(DesignTypographyTokens.caption)
                }
            }
            if !state.selectedSamplingTargets.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DesignSpacingTokens.xs) {
                        ForEach(state.selectedSamplingTargets, id: \.request) { targetChip($0) }
                    }
                }
            }
            manualTargetDisclosure
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.sm)
    }

    /// 選択中サンプリング対象 1 件を解除ボタン付きチップで描画します。
    ///
    /// 責務: 選択中の Service/PID/Header を等幅テキストで示し、個別解除を提供します。
    private func targetChip(_ target: PIDDiscoverySamplingTarget) -> some View {
        Button { send(.removeSamplingTarget(target.request)) } label: {
            HStack(spacing: 4) {
                Text(verbatim: target.request.formattedCode).designNumericFont(DesignTypographyTokens.caption.monospaced())
                Image(systemName: "xmark").font(.caption2)
            }
            .padding(.horizontal, DesignSpacingTokens.sm)
            .padding(.vertical, 3)
            .foregroundStyle(DesignColorTokens.accentCyan)
            .background(DesignColorTokens.accentCyan.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    /// Service/PID/CAN ヘッダーを手入力でサンプリング対象に追加する折りたたみ欄です。
    private var manualTargetDisclosure: some View {
        DisclosureGroup(isExpanded: $isManualTargetExpanded) {
            HStack(spacing: DesignSpacingTokens.xs) {
                Picker("", selection: $manualService) {
                    Text(verbatim: "01").tag(UInt8(0x01))
                    Text(verbatim: "21").tag(UInt8(0x21))
                    Text(verbatim: "22").tag(UInt8(0x22))
                }
                .labelsHidden().frame(width: 60)
                TextField("", text: $manualPIDText, prompt: Text("pid_explorer.field.pid_short"))
                    .textFieldStyle(.roundedBorder).font(.system(.caption, design: .monospaced))
                TextField("", text: $manualHeaderText, prompt: Text("pid_explorer.field.tx_short"))
                    .textFieldStyle(.roundedBorder).font(.system(.caption, design: .monospaced)).frame(width: 56)
                TextField("", text: $manualResponseHeaderText, prompt: Text("pid_explorer.field.rx_short"))
                    .textFieldStyle(.roundedBorder).font(.system(.caption, design: .monospaced)).frame(width: 56)
                Button { submitManualTarget() } label: {
                    Image(systemName: "plus.circle.fill").foregroundStyle(DesignColorTokens.accentCyan)
                }
                .buttonStyle(.plain).disabled(!state.canAddMoreSamplingTargets)
            }
            .padding(.top, DesignSpacingTokens.xs)
        } label: {
            Text("pid_explorer.discovery.manual_target_header")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }

    /// セッション Hex ラボ用の過去セッション選択バーです。
    private var sessionPickerBar: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Picker("", selection: Binding(
                get: { state.selectedSessionID ?? availableSessions.first?.id },
                set: { if let nextID = $0 { send(.extractSessionHex(sessionID: nextID)) } }
            )) {
                ForEach(availableSessions) { session in
                    Text(verbatim: Self.formattedSessionDate(session.startedAt, locale: locale))
                        .designNumericFont(DesignTypographyTokens.caption)
                        .tag(Optional(session.id))
                }
            }
            .labelsHidden()
            if state.isExtractingSessionHex { ProgressView().controlSize(.small) }
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.sm)
    }

    /// モード別の探索・抽出候補テーブルと登録カタログ一覧を縦スクロール描画します。
    private var listContent: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
                if state.mode == .liveDiscovery {
                    let changing = filterItems(
                        state.candidates.filter(\.hasChangedValues),
                        code: { $0.request.formattedCode },
                        hex: \.latestHexString
                    )
                    let constant = filterItems(
                        state.candidates.filter { !$0.hasChangedValues },
                        code: { $0.request.formattedCode },
                        hex: \.latestHexString
                    )
                    collapsibleListSection(changing: changing, constant: constant) { candidateRow($0) }
                } else {
                    let changing = filterItems(
                        state.sessionHexEntries.filter { $0.distinctValueCount > 1 },
                        code: { $0.request.formattedCode },
                        hex: \.latestHexString
                    )
                    let constant = filterItems(
                        state.sessionHexEntries.filter { $0.distinctValueCount <= 1 },
                        code: { $0.request.formattedCode },
                        hex: \.latestHexString
                    )
                    collapsibleListSection(changing: changing, constant: constant) { sessionHexRow($0) }
                }
                if !filteredCatalogEntries.isEmpty {
                    hairlineDivider.padding(.vertical, DesignSpacingTokens.xs)
                    catalogSection
                }
            }
            .padding(DesignSpacingTokens.sm)
        }
    }

    /// 変化あり一覧と固定値折りたたみ `DisclosureGroup` を共通描画します。
    ///
    /// 責務: ライブ探索候補とセッション Hex 抽出結果の変化／固定値グループ構造を一元化します。
    @ViewBuilder
    private func collapsibleListSection<Item: Identifiable, Row: View>(
        changing: [Item],
        constant: [Item],
        @ViewBuilder rowBuilder: @escaping (Item) -> Row
    ) -> some View {
        if changing.isEmpty && (state.changedOnlyFilter || constant.isEmpty) {
            Text(LocalizedStringKey(searchQuery.isEmpty ? "pid_explorer.sidebar.empty" : "pid_explorer.sidebar.no_results"))
                .font(DesignTypographyTokens.caption).foregroundStyle(DesignColorTokens.textSecondary).padding(DesignSpacingTokens.sm)
        } else {
            ForEach(changing) { rowBuilder($0) }
            if !state.changedOnlyFilter && !constant.isEmpty {
                DisclosureGroup(isExpanded: $isConstantValuesExpanded) {
                    VStack(spacing: DesignSpacingTokens.xs) { ForEach(constant) { rowBuilder($0) } }
                        .padding(.top, DesignSpacingTokens.xs)
                } label: {
                    HStack(spacing: DesignSpacingTokens.xs) {
                        Text("pid_explorer.section.unchanged").font(DesignTypographyTokens.caption.weight(.semibold))
                        Text(verbatim: "(\(constant.count))").designNumericFont(DesignTypographyTokens.caption).foregroundStyle(DesignColorTokens.textSecondary)
                    }
                }
                .padding(.horizontal, DesignSpacingTokens.xs)
            }
        }
    }

    /// データ元 3 種別のカタログ一覧セクションを描画します。
    private var catalogSection: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text("pid_explorer.catalog.title")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .padding(.horizontal, DesignSpacingTokens.xs)
            ForEach(filteredCatalogEntries) { catalogRow($0) }
        }
    }

    /// ライブ探索候補 1 行を描画します。
    ///
    /// 責務: サンプリング対象トグル・等幅コード・最新 Hex・変化統計を表示し、行選択でエディタへ読み込みます。
    private func candidateRow(_ item: PIDDiscoveryCandidate) -> some View {
        let isSampling = state.selectedSamplingTargets.contains { $0.request == item.request }
        let target = PIDDiscoverySamplingTarget(service: item.service, pid: item.pid, header: item.header, responseHeader: item.responseHeader)
        return HStack(spacing: DesignSpacingTokens.sm) {
            Button { send(.toggleSamplingTarget(target)) } label: {
                Image(systemName: isSampling ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSampling ? DesignColorTokens.accentCyan : DesignColorTokens.textTertiary)
            }
            .buttonStyle(.plain)
            Button {
                selection = .candidate(item.id)
                send(.applyCandidateToEditor(item))
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(verbatim: item.request.formattedCode)
                            .designNumericFont(DesignTypographyTokens.subheadline.monospaced().weight(.semibold))
                        Spacer(minLength: DesignSpacingTokens.xs)
                        Text(verbatim: "Δ\(item.distinctValueCount) · n=\(item.sampleCount)")
                            .designNumericFont(DesignTypographyTokens.caption).foregroundStyle(DesignColorTokens.textSecondary)
                    }
                    Text(verbatim: item.latestHexString.isEmpty ? "—" : item.latestHexString)
                        .designNumericFont(DesignTypographyTokens.caption.monospaced())
                        .foregroundStyle(DesignColorTokens.textSecondary).lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, DesignSpacingTokens.sm).padding(.vertical, 6)
        .background(selectionBackground(isSelected: selection == .candidate(item.id)))
    }

    /// 過去セッション生 Hex 抽出行 1 件を描画します。
    ///
    /// 責務: 未登録/データ元バッジ・等幅コード・最新 Hex・サンプル数を表示し、選択で数式ラボへ転送します。
    private func sessionHexRow(_ item: PIDDiscoverySessionRawHexEntry) -> some View {
        Button {
            selection = .sessionHex(item.id)
            send(.applySessionHexEntryToEditor(item))
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text(verbatim: item.request.formattedCode)
                        .designNumericFont(DesignTypographyTokens.subheadline.monospaced().weight(.semibold))
                    if let kind = item.originKind {
                        MacOSPIDExplorerOriginBadge(variant: .origin(MacOSPIDExplorerPresentation.originBadge(for: .init(originKind: kind))))
                    } else if item.isUnregistered {
                        DesignStatusCapsuleBadge(
                            titleKey: "pid_explorer.row.unregistered_badge",
                            foregroundColor: DesignColorTokens.warningPeakOrange,
                            backgroundColor: DesignColorTokens.warningPeakOrange.opacity(0.14)
                        )
                    }
                    Spacer(minLength: 0)
                    Text(verbatim: "Δ\(item.distinctValueCount) · n=\(item.sampleCount)")
                        .designNumericFont(DesignTypographyTokens.caption).foregroundStyle(DesignColorTokens.textSecondary)
                }
                Text(verbatim: item.latestHexString)
                    .designNumericFont(DesignTypographyTokens.caption.monospaced())
                    .foregroundStyle(DesignColorTokens.textSecondary).lineLimit(1)
            }
            .padding(.horizontal, DesignSpacingTokens.sm).padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selectionBackground(isSelected: selection == .sessionHex(item.id)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// データ元 3 種別の統合カタログ行 1 件を描画します。
    ///
    /// 責務: 由来バッジ・実験バッジ・審査状態・信頼性スコアを表示し、編集/報告/削除操作を提供します。
    private func catalogRow(_ entry: PIDExplorerState.CatalogEntryItem) -> some View {
        Button {
            selection = .catalogEntry(entry.id)
            if let custom = entry.customDefinition { send(.editCustomDefinition(custom)) }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text(verbatim: entry.formattedCode)
                        .designNumericFont(DesignTypographyTokens.subheadline.monospaced().weight(.semibold))
                    MacOSPIDExplorerOriginBadge(variant: .origin(MacOSPIDExplorerPresentation.originBadge(for: entry.originBadge)))
                    if entry.isExperimental { MacOSPIDExplorerOriginBadge(variant: .experimentalPill) }
                    Spacer(minLength: 0)
                }
                catalogTitleText(entry).font(DesignTypographyTokens.caption).foregroundStyle(DesignColorTokens.textSecondary).lineLimit(1)
                HStack(spacing: DesignSpacingTokens.sm) {
                    if let status = entry.communitySubmissionStatus {
                        Text(LocalizedStringKey(MacOSPIDExplorerPresentation.submissionStatusKey(for: status)))
                            .font(DesignTypographyTokens.caption).foregroundStyle(DesignColorTokens.textTertiary)
                    }
                    if let score = entry.reliabilityScore {
                        let summary = PIDExplorerDisplayFormatting.reliabilityMetricsSummary(for: score)
                        Text(verbatim: summary.scorePercentText)
                            .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                            .foregroundStyle(reliabilityGradeColor(for: summary.tone))
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, DesignSpacingTokens.sm).padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selectionBackground(isSelected: selection == .catalogEntry(entry.id)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("pid_explorer.report.submit") { send(.presentReliabilityReportSheet(entry.definition)) }
            if let custom = entry.customDefinition {
                if custom.isDraft { Button("pid_explorer.action.save") { send(.finalizeDraft(custom.id)) } }
                Button("pid_explorer.action.delete_custom", role: .destructive) { send(.deleteCustomPID(custom.id)) }
            }
        }
    }

    /// 信頼性トーンに対応する表示色を返します。
    ///
    /// 責務: iOS 版基準に準拠した 4 段階の信頼性評価色をカタログ行スコアへ適用します。
    private func reliabilityGradeColor(for tone: PIDExplorerDisplayFormatting.ReliabilityTone) -> Color {
        switch tone {
        case .healthyGreen: DesignColorTokens.connectedGreen
        case .accentCyan: DesignColorTokens.accentCyan
        case .warningOrange: DesignColorTokens.warningPeakOrange
        case .neutral: DesignColorTokens.textSecondary
        }
    }

    /// カタログ行のタイトル文字列またはローカライズキーを返します。
    ///
    /// 責務: ユーザー定義名があればそのまま表示し、なければ定義の安定キーをロケール解決します。
    private func catalogTitleText(_ entry: PIDExplorerState.CatalogEntryItem) -> Text {
        if let title = entry.displayTitle, !title.isEmpty { return Text(verbatim: title) }
        return Text(LocalizedStringKey(entry.definition.nameKey))
    }

    /// 行の選択背景と輪郭を返します。
    ///
    /// 責務: シアン強調の選択行スタイルを全行種別で統一します。
    private func selectionBackground(isSelected: Bool) -> some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        return shape.fill(isSelected ? DesignColorTokens.accentCyan.opacity(0.14) : Color.clear)
            .overlay { if isSelected { shape.strokeBorder(DesignColorTokens.accentCyan.opacity(0.35), lineWidth: 1) } }
    }

    /// 手入力された 16 進文字列を検証してサンプリングターゲット追加アクションを送出します。
    ///
    /// 責務: PID/Header の 16 進パースを行い、有効時のみ `addSamplingTarget` を発火します。
    private func submitManualTarget() {
        let cleanHex: (String) -> UInt16? = { raw in
            let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "0x", with: "", options: [.caseInsensitive])
            return s.isEmpty ? nil : UInt16(s, radix: 16)
        }
        guard let pid = cleanHex(manualPIDText) else { return }
        let header = manualService == 0x01 ? nil : cleanHex(manualHeaderText)
        let response = manualService == 0x01 ? nil : cleanHex(manualResponseHeaderText)
        send(.addSamplingTarget(service: manualService, pid: pid, header: header, responseHeader: response))
        manualPIDText = ""
    }

    /// 検索文字列で探索候補またはセッション Hex 一覧を絞り込みます。
    ///
    /// 責務: コード表記・最新 Hex 文字列に対する大文字小文字不問検索を共通提供します。
    private func filterItems<Item>(_ items: [Item], code: (Item) -> String, hex: (Item) -> String) -> [Item] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return items }
        return items.filter { code($0).lowercased().contains(q) || hex($0).lowercased().contains(q) }
    }

    /// 検索文字列でカタログエントリを絞り込みます。
    private var filteredCatalogEntries: [PIDExplorerState.CatalogEntryItem] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return state.catalogEntries }
        return state.catalogEntries.filter {
            $0.formattedCode.lowercased().contains(q) || ($0.displayTitle?.lowercased().contains(q) ?? false)
        }
    }

    /// 1pt の水平区切り線です。
    private var hairlineDivider: some View {
        Rectangle().fill(DesignColorTokens.separator).frame(height: 1)
    }

    /// セッション開始日時を指定ロケールの短縮書式で文字列化します。
    ///
    /// 責務: 過去セッション選択ピッカーに表示する開始日時を、指定ロケールの書式に合わせて整形します。
    /// - Parameters:
    ///   - date: 整形対象のセッション開始日時。
    ///   - locale: 日時書式に適用するロケール。
    /// - Returns: ロケールに応じた短縮日付・時刻文字列。
    nonisolated static func formattedSessionDate(_ date: Date, locale: Locale) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale))
    }
}
#endif
