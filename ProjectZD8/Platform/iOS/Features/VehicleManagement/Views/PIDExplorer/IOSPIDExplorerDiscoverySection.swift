#if os(iOS)
import SwiftUI
import ZD8Domain

/// Screen #28 案A のライブ探索・変化ありフィルタ・固定値折りたたみ・個別選択・セッション Hex 抽出を描画する専用セクションです。
struct IOSPIDExplorerDiscoverySection: View {
    /// 現在の独自 PID 探索画面全体状態です。
    let state: PIDExplorerState
    /// セッション Hex 抽出で選択可能な接続セッション一覧です。
    let availableSessions: [ConnectionSession]
    /// 候補または生 Hex を数式ラボへ転記した際の展開コールバックです。
    let onApplyToFormulaLab: () -> Void
    /// 型付き操作の送出先です。
    let send: (PIDExplorerAction) -> Void

    /// 現在適用中のロケールです。
    @Environment(\.locale) private var locale

    /// 固定値（変化なし）候補の折りたたみ展開状態です。
    @State private var isFixedGroupExpanded = false
    /// 手入力サンプリング対象追加フォームの展開状態です。
    @State private var isManualTargetExpanded = false
    /// 手入力対象の Service 番号です。
    @State private var manualService: UInt8 = 0x22
    /// 手入力対象の PID（16進文字列）です。
    @State private var manualPIDText = ""
    /// 手入力対象の送信 CAN ヘッダー（16進文字列）です。
    @State private var manualHeaderText = ""
    /// 手入力対象の受信 CAN ヘッダー（16進文字列）です。
    @State private var manualResponseHeaderText = ""

    /// 探索モードに応じてライブ探索またはセッション Hex 抽出セクション群を描画します。
    ///
    /// 責務: 変化ありフィルタ・固定値折りたたみ・16件上限個別選択・数式ラボへの引き継ぎを一貫提供します。
    var body: some View {
        switch state.mode {
        case .liveDiscovery:
            liveControlSection
            liveCandidatesSection
        case .sessionHexLab:
            sessionControlSection
            sessionHexResultsSection
        }
    }

    /// ライブ探索の操作・フィルタ・個別選択サマリー・手入力ターゲット追加セクションです。
    ///
    /// 責務: 探索開始／停止・リセット・変化ありフィルタ・最大16件選択状況を操作可能に表示します。
    private var liveControlSection: some View {
        Section {
            selectionSummaryRow
            discoveryActionRow
            changedOnlyToggleRow
            manualTargetDisclosure
        } header: {
            Text(LocalizedStringKey("pid_explorer.mode.live_discovery"))
        }
        .accessibilityIdentifier("ios-pid-explorer-live-controls")
    }

    /// 個別選択サンプリング対象件数（最大 16 件）と全解除ボタンの行です。
    private var selectionSummaryRow: some View {
        HStack(spacing: IOSPIDExplorerPresentation.Layout.compactSpacing) {
            Text(LocalizedStringKey("pid_explorer.row.sampling_selected"))
                .font(DesignTypographyTokens.subheadline)
            Spacer()
            Text(verbatim: "\(state.selectedSamplingTargets.count) / \(PIDDiscoveryObservationPolicy.maxConcurrentSelections)")
                .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(
                    state.canAddMoreSamplingTargets
                        ? DesignColorTokens.accentCyan
                        : DesignColorTokens.warningPeakOrange
                )
            if !state.selectedSamplingTargets.isEmpty {
                Button(LocalizedStringKey("pid_explorer.action.clear_targets")) {
                    send(.clearSamplingTargets)
                }
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .tint(DesignColorTokens.textSecondary)
                .disabled(state.isDiscoveryActive)
            }
        }
    }

    /// ライブ探索の開始／停止および観測リセットボタン行です。
    private var discoveryActionRow: some View {
        HStack(spacing: IOSPIDExplorerPresentation.Layout.compactSpacing) {
            Button {
                send(state.isDiscoveryActive ? .stopDiscovery : .startDiscovery)
            } label: {
                Label(
                    LocalizedStringKey(
                        state.isDiscoveryActive
                            ? "pid_explorer.toolbar.stop_discovery"
                            : "pid_explorer.toolbar.start_discovery"
                    ),
                    systemImage: state.isDiscoveryActive ? "stop.fill" : "play.fill"
                )
                .frame(maxWidth: .infinity, minHeight: IOSPIDExplorerPresentation.Layout.minimumTapTargetHeight)
            }
            .buttonStyle(.borderedProminent)
            .tint(state.isDiscoveryActive ? DesignColorTokens.destructiveRed : DesignColorTokens.accentCyan)
            .accessibilityIdentifier("ios-pid-explorer-discovery-toggle-button")

            Button {
                send(.resetDiscoveryObservations)
            } label: {
                Label(
                    LocalizedStringKey("pid_explorer.toolbar.reset"),
                    systemImage: "arrow.counterclockwise"
                )
                .frame(minHeight: IOSPIDExplorerPresentation.Layout.minimumTapTargetHeight)
            }
            .buttonStyle(.bordered)
            .tint(DesignColorTokens.textSecondary)
            .disabled(state.isDiscoveryActive || state.candidates.isEmpty)
        }
    }

    /// 変化あり候補のみを表示するフィルタトグル行です。
    private var changedOnlyToggleRow: some View {
        Toggle(
            isOn: Binding(
                get: { state.changedOnlyFilter },
                set: { send(.changedOnlyFilterChanged($0)) }
            )
        ) {
            Text(LocalizedStringKey("pid_explorer.filter.changed_only"))
                .font(DesignTypographyTokens.subheadline)
        }
        .tint(DesignColorTokens.accentCyan)
        .accessibilityIdentifier("ios-pid-explorer-changed-only-toggle")
    }

    /// 任意の Service / PID / CAN ヘッダーをサンプリング対象へ手入力追加する折りたたみ欄です。
    private var manualTargetDisclosure: some View {
        DisclosureGroup(isExpanded: $isManualTargetExpanded) {
            Picker(LocalizedStringKey("pid_explorer.formula_lab.field.service"), selection: $manualService) {
                Text(verbatim: "0x01").tag(UInt8(0x01))
                Text(verbatim: "0x21").tag(UInt8(0x21))
                Text(verbatim: "0x22").tag(UInt8(0x22))
            }
            .pickerStyle(.segmented)
            HStack(spacing: IOSPIDExplorerPresentation.Layout.compactSpacing) {
                TextField(LocalizedStringKey("pid_explorer.formula_lab.field.pid_hex"), text: $manualPIDText)
                    .designNumericFont(DesignTypographyTokens.body.monospaced())
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                TextField(LocalizedStringKey("pid_explorer.formula_lab.field.tx_header_prompt"), text: $manualHeaderText)
                    .designNumericFont(DesignTypographyTokens.body.monospaced())
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                TextField(LocalizedStringKey("pid_explorer.formula_lab.field.rx_header_prompt"), text: $manualResponseHeaderText)
                    .designNumericFont(DesignTypographyTokens.body.monospaced())
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
            }
            Button {
                submitManualTarget()
            } label: {
                Label(LocalizedStringKey("pid_explorer.action.add_target"), systemImage: "plus.circle.fill")
                    .frame(maxWidth: .infinity, minHeight: IOSPIDExplorerPresentation.Layout.minimumTapTargetHeight)
            }
            .buttonStyle(.bordered)
            .tint(DesignColorTokens.accentCyan)
            .disabled(state.isDiscoveryActive)
        } label: {
            Text(LocalizedStringKey("pid_explorer.discovery.manual_target_header"))
                .font(DesignTypographyTokens.subheadline.weight(.medium))
        }
    }

    /// ライブ探索候補（変化あり一覧と固定値折りたたみ）セクションです。
    ///
    /// 責務: 変化候補を前面へ並べ、変化なし候補は折りたたみグループへ隔離して見通しを保ちます。
    @ViewBuilder
    private var liveCandidatesSection: some View {
        let primaryCandidates = state.filteredCandidates
        let fixedCandidates = state.changedOnlyFilter
            ? state.candidates.filter { !$0.hasChangedValues }
            : []

        Section {
            if primaryCandidates.isEmpty {
                ContentUnavailableView(
                    LocalizedStringKey("pid_explorer.row.live_candidate"),
                    systemImage: "waveform.path.ecg"
                )
            } else {
                ForEach(primaryCandidates) { candidate in
                    candidateRow(candidate)
                }
            }
            if !fixedCandidates.isEmpty {
                DisclosureGroup(isExpanded: $isFixedGroupExpanded) {
                    ForEach(fixedCandidates) { candidate in
                        candidateRow(candidate)
                    }
                } label: {
                    HStack {
                        Text(LocalizedStringKey("pid_explorer.section.unchanged"))
                            .font(DesignTypographyTokens.subheadline.weight(.medium))
                        Spacer()
                        Text("\(fixedCandidates.count)")
                            .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                            .foregroundStyle(DesignColorTokens.textSecondary)
                    }
                }
            }
        } header: {
            Text(LocalizedStringKey("pid_explorer.row.live_candidate"))
        }
    }

    /// 1 件のライブ探索候補行（個別選択トグル・Hex表示・統計・数式ラボ転記）を描画します。
    ///
    /// 責務: サンプリング対象の選択切替と数式ラボへの生バイト列プリフィルを 44pt 以上の操作面で提供します。
    private func candidateRow(_ candidate: PIDDiscoveryCandidate) -> some View {
        let isSelected = state.selectedSamplingTargets.contains { $0.request == candidate.request }
        let target = PIDDiscoverySamplingTarget(
            service: candidate.service,
            pid: candidate.pid,
            header: candidate.header,
            responseHeader: candidate.responseHeader
        )
        return HStack(spacing: IOSPIDExplorerPresentation.Layout.elementSpacing) {
            Button {
                send(.toggleSamplingTarget(target))
            } label: {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? DesignColorTokens.accentCyan : DesignColorTokens.textSecondary)
                    .frame(
                        minWidth: IOSPIDExplorerPresentation.Layout.minimumTapTargetHeight,
                        minHeight: IOSPIDExplorerPresentation.Layout.minimumTapTargetHeight
                    )
            }
            .buttonStyle(.plain)
            .disabled(state.isDiscoveryActive)

            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                HStack(spacing: IOSPIDExplorerPresentation.Layout.compactSpacing) {
                    Text(verbatim: candidate.request.formattedCode)
                        .designNumericFont(DesignTypographyTokens.subheadline.monospaced().weight(.semibold))
                    if let badge = originBadgeForRequest(candidate.request) {
                        IOSPIDExplorerOriginBadge(.single(badge))
                    }
                }
                Text(verbatim: candidate.latestHexString.isEmpty ? "--" : candidate.latestHexString)
                    .designNumericFont(DesignTypographyTokens.caption.monospaced())
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(verbatim: "N=\(candidate.sampleCount)  Δ=\(candidate.changeCount)  U=\(candidate.distinctValueCount)")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }

            Spacer(minLength: DesignSpacingTokens.xs)

            Button {
                send(.applyCandidateToEditor(candidate))
                onApplyToFormulaLab()
            } label: {
                Image(systemName: "function")
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .frame(
                        minWidth: IOSPIDExplorerPresentation.Layout.minimumTapTargetHeight,
                        minHeight: IOSPIDExplorerPresentation.Layout.minimumTapTargetHeight
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(LocalizedStringKey("pid_explorer.formula_lab.expand"))
        }
    }

    /// 過去セッションの生 Hex 抽出コントロールセクションです。
    ///
    /// 責務: 対象セッション選択・抽出実行・変化ありフィルタを切り替えます。
    private var sessionControlSection: some View {
        Section {
            if availableSessions.isEmpty {
                ContentUnavailableView(
                    LocalizedStringKey("pid_explorer.mode.session_hex_lab"),
                    systemImage: "clock.arrow.circlepath"
                )
            } else {
                Picker(LocalizedStringKey("pid_explorer.section.session"), selection: sessionSelectionBinding) {
                    Text(verbatim: "-").tag(ConnectionSessionID?.none)
                    ForEach(availableSessions) { session in
                        Text(Self.sessionLabel(session, locale: locale)).tag(Optional(session.id))
                    }
                }
                .designNumericFont(DesignTypographyTokens.subheadline)
                if state.isExtractingSessionHex {
                    HStack(spacing: DesignSpacingTokens.sm) {
                        ProgressView()
                        Text(LocalizedStringKey("pid_explorer.mode.session_hex_lab"))
                            .font(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                    }
                }
            }
            changedOnlyToggleRow
        } header: {
            Text(LocalizedStringKey("pid_explorer.mode.session_hex_lab"))
        }
    }

    /// 抽出済みセッション Hex エントリ一覧（未登録バッジ・データ元バッジ・固定値折りたたみ）です。
    ///
    /// 責務: 過去ログから抽出した未定義／実験 PID 応答を数式ラボへワンタップで引き継ぎます。
    private var sessionHexResultsSection: some View {
        let primaryEntries = state.filteredSessionHexEntries
        let fixedEntries = state.changedOnlyFilter
            ? state.sessionHexEntries.filter { $0.distinctValueCount <= 1 }
            : []

        return Section {
            if primaryEntries.isEmpty {
                ContentUnavailableView(
                    LocalizedStringKey("pid_explorer.row.unregistered_hex"),
                    systemImage: "tray"
                )
            } else {
                ForEach(primaryEntries) { entry in
                    sessionHexRow(entry)
                }
            }
            if !fixedEntries.isEmpty {
                DisclosureGroup(isExpanded: $isFixedGroupExpanded) {
                    ForEach(fixedEntries) { entry in
                        sessionHexRow(entry)
                    }
                } label: {
                    HStack {
                        Text(LocalizedStringKey("pid_explorer.section.unchanged"))
                            .font(DesignTypographyTokens.subheadline.weight(.medium))
                        Spacer()
                        Text("\(fixedEntries.count)")
                            .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                            .foregroundStyle(DesignColorTokens.textSecondary)
                    }
                }
            }
        } header: {
            Text(LocalizedStringKey("pid_explorer.row.unregistered_hex"))
        }
    }

    /// 1 件のセッション生 Hex エントリ行を描画します。
    ///
    /// 責務: 要求コード・未登録／データ元バッジ・生バイト列・数式ラボ適用ボタンを整列表示します。
    private func sessionHexRow(_ entry: PIDDiscoverySessionRawHexEntry) -> some View {
        HStack(spacing: IOSPIDExplorerPresentation.Layout.elementSpacing) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                HStack(spacing: IOSPIDExplorerPresentation.Layout.compactSpacing) {
                    Text(verbatim: entry.request.formattedCode)
                        .designNumericFont(DesignTypographyTokens.subheadline.monospaced().weight(.semibold))
                    if entry.isUnregistered {
                        DesignStatusCapsuleBadge(
                            titleKey: "pid_explorer.row.unregistered_badge",
                            foregroundColor: DesignColorTokens.warningPeakOrange,
                            backgroundColor: DesignColorTokens.warningPeakOrange.opacity(0.16)
                        )
                    } else if let originKind = entry.originKind {
                        let badge = IOSPIDExplorerPresentation.originBadge(
                            for: PIDExplorerState.OriginBadgeKind(originKind: originKind)
                        )
                        IOSPIDExplorerOriginBadge(.single(badge))
                    }
                }
                Text(verbatim: entry.latestHexString.isEmpty ? "--" : entry.latestHexString)
                    .designNumericFont(DesignTypographyTokens.caption.monospaced())
                Text(verbatim: "N=\(entry.sampleCount)  Δ=\(entry.changeCount)  U=\(entry.distinctValueCount)")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Spacer(minLength: DesignSpacingTokens.xs)
            Button {
                send(.applySessionHexEntryToEditor(entry))
                onApplyToFormulaLab()
            } label: {
                Image(systemName: "function")
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .frame(
                        minWidth: IOSPIDExplorerPresentation.Layout.minimumTapTargetHeight,
                        minHeight: IOSPIDExplorerPresentation.Layout.minimumTapTargetHeight
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(LocalizedStringKey("pid_explorer.formula_lab.expand"))
        }
    }

    /// セッション選択変更を `.extractSessionHex` へ接続するバインディングです。
    private var sessionSelectionBinding: Binding<ConnectionSessionID?> {
        Binding(
            get: { state.selectedSessionID },
            set: { newID in
                if let newID {
                    send(.extractSessionHex(sessionID: newID))
                }
            }
        )
    }

    /// 手入力フォームを 16 進パースし、サンプリング対象追加アクションを送出します。
    ///
    /// 責務: 空文字を弾き、16進値変換できた項目だけを `addSamplingTarget` へ渡します。
    private func submitManualTarget() {
        guard let pid = parseHexUInt16(manualPIDText) else {
            send(.addSamplingTarget(service: 0xFF, pid: 0, header: nil, responseHeader: nil))
            return
        }
        let header = parseHexUInt16(manualHeaderText)
        let responseHeader = parseHexUInt16(manualResponseHeaderText)
        send(.addSamplingTarget(
            service: manualService,
            pid: pid,
            header: header,
            responseHeader: responseHeader
        ))
    }

    /// 16 進文字列を `UInt16` へ変換します（`0x` 接頭辞許容）。
    ///
    /// 責務: 手入力された PID・CAN ヘッダーの16進表記を数値へ変換します。
    private func parseHexUInt16(_ raw: String) -> UInt16? {
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "0x", with: "", options: [.caseInsensitive])
        return cleaned.isEmpty ? nil : UInt16(cleaned, radix: 16)
    }

    /// カタログに一致する要求のデータ元バッジ仕様を返します。
    ///
    /// 責務: ライブ探索候補に対応する既存カタログ定義のデータ元種別を解決します。
    private func originBadgeForRequest(_ request: OBDPIDRequest) -> IOSPIDExplorerPresentation.OriginBadge? {
        guard let entry = state.catalogEntries.first(where: { $0.definition.request == request }) else {
            return nil
        }
        return IOSPIDExplorerPresentation.originBadge(for: entry.originBadge)
    }

    /// セッション選択行に表示する日時・車両名のラベルを構築します。
    ///
    /// 責務: 指定ロケールの書式を用いて、過去の接続セッションを日時と車両名称で識別できる表示文言に整えます。
    /// - Parameters:
    ///   - session: ラベルを生成する接続セッション。
    ///   - locale: 日時書式に適用するロケール。
    /// - Returns: ロケール準拠の日時と任意の車両名を結合した文字列。
    nonisolated static func sessionLabel(_ session: ConnectionSession, locale: Locale) -> String {
        let dateText = session.startedAt.formatted(Date.FormatStyle(date: .numeric, time: .shortened).locale(locale))
        if let name = session.vehicle?.name, !name.isEmpty {
            return "\(dateText) · \(name)"
        }
        return dateText
    }
}
#endif
