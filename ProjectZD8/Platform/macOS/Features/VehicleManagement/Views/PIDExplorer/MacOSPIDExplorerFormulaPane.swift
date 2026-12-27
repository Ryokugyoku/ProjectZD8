#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 独自 PID 探索画面（Screen #28）の右ペイン（生 Hex サンプル表・バイトチップ・数式エディタ・即時プレビュー・保存/投稿）を描画します。
struct MacOSPIDExplorerFormulaPane: View {
    /// 現在の探索・ラボ状態です。
    let state: PIDExplorerState
    /// 左ペインで現在選択されている行識別子です。
    let selection: MacOSPIDExplorerPresentation.SidebarSelection?
    /// 操作送出先です。
    let send: (PIDExplorerAction) -> Void

    /// 右ペイン全体のスクロールレイアウト（選択要約・生 Hex サンプル表＆チップ・数式エディタ・即時プレビュー＆操作群）を描画します。
    ///
    /// 責務: 観測データのバイト構造確認から制限付き数式編集・プレビュー評価・保存/投稿操作までを一画面内で完結させます。
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
                if let row = MacOSPIDExplorerPresentation.selectedRowPresentation(for: selection, in: state) {
                    selectedHeaderCard(row)
                }
                rawHexTableCard
                formulaEditorCard
                previewAndActionsCard
            }
            .padding(DesignSpacingTokens.lg)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DesignColorTokens.backgroundPrimary)
        .accessibilityIdentifier("macos-pid-explorer-formula-pane")
    }

    /// 選択中アイテムの識別コード・由来バッジ・観測統計・信頼性スコアと報告導線を表示するカードです。
    ///
    /// 責務: 編集対象 PID のメタ情報と現在信頼性をヘッダーとして一覧表示します。
    private func selectedHeaderCard(_ row: MacOSPIDExplorerPresentation.SelectedRowPresentation) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text(row.formattedCode)
                    .designNumericFont(DesignTypographyTokens.sectionTitle.monospaced())
                    .foregroundStyle(DesignColorTokens.textPrimary)
                if let titleText = row.titleText, !titleText.isEmpty {
                    Text(verbatim: titleText).font(DesignTypographyTokens.cardTitle)
                } else {
                    Text(LocalizedStringKey(row.titleFallbackKey)).font(DesignTypographyTokens.cardTitle)
                }
                Spacer(minLength: DesignSpacingTokens.sm)
                if let origin = row.originBadge { MacOSPIDExplorerOriginBadge(variant: .origin(origin)) }
                if row.isExperimental { MacOSPIDExplorerOriginBadge(variant: .experimentalPill) }
            }
            headerMetricsRow(row)
        }
        .padding(DesignSpacingTokens.md)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
    }

    /// 選択行カード下段のサンプル数・ユニーク値数・信頼性報告アクションを表示します。
    ///
    /// 責務: 数値統計を等幅数字で並べ、カタログ項目選択時は信頼性報告シートを開くボタンを提供します。
    private func headerMetricsRow(_ row: MacOSPIDExplorerPresentation.SelectedRowPresentation) -> some View {
        HStack(spacing: DesignSpacingTokens.md) {
            if let sampleCount = row.sampleCount {
                Text(verbatim: "n=\(sampleCount)")
                    .designNumericFont(DesignTypographyTokens.caption.monospaced())
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            if let distinct = row.distinctValueCount {
                Text(verbatim: "Δ\(distinct)")
                    .designNumericFont(DesignTypographyTokens.caption.monospaced())
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            if let statusKey = row.statusKey {
                DesignStatusCapsuleBadge(
                    titleKey: statusKey,
                    foregroundColor: DesignColorTokens.accentCyan,
                    backgroundColor: DesignColorTokens.accentCyan.opacity(0.12)
                )
            }
            Spacer(minLength: 0)
            if case let .catalogEntry(id) = selection,
               let entry = state.catalogEntries.first(where: { $0.id == id }) {
                Button("pid_explorer.report.submit") {
                    send(.presentReliabilityReportSheet(entry.definition))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("macos-pid-explorer-open-report")
            }
        }
    }

    /// ログ生 Hex サンプル表および `A`〜`H` バイトチップ列を描画するカードです。
    private var rawHexTableCard: some View {
        let chips = state.formulaPreview.byteChips
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack {
                Text("pid_explorer.hex_table.column.hex")
                    .font(DesignTypographyTokens.cardTitle)
                Spacer(minLength: 0)
                Text(verbatim: state.formulaDraft.sampleHexText.isEmpty ? "—" : state.formulaDraft.sampleHexText)
                    .designNumericFont(DesignTypographyTokens.caption.monospaced())
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            if chips.isEmpty {
                Text("pid_explorer.formula.error.empty_hex")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            } else {
                byteChipsRow(chips)
                rawHexTable(chips)
            }
        }
        .padding(DesignSpacingTokens.md)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
        .accessibilityIdentifier("macos-pid-explorer-hex-table")
    }

    /// 数式変数 `A`〜`H` と HEX/DEC 値を示す横並びバイトチップ列を描画します。
    ///
    /// 責務: 必要バイト数に含まれる参照対象バイトをシアン強調で可視化します。
    private func byteChipsRow(_ chips: [PIDFormulaEditorPresentation.ByteChip]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DesignSpacingTokens.xs) {
                ForEach(chips) { chip in
                    let border = chip.isReferenced ? DesignColorTokens.accentCyan : DesignColorTokens.separatorSubtle
                    let bg = chip.isReferenced ? DesignColorTokens.accentCyan.opacity(0.12) : DesignColorTokens.backgroundSecondary
                    VStack(spacing: 2) {
                        Text(chip.variableName)
                            .font(DesignTypographyTokens.caption.weight(.bold))
                            .foregroundStyle(chip.isReferenced ? DesignColorTokens.accentCyan : DesignColorTokens.textSecondary)
                        Text(chip.hexText)
                            .designNumericFont(DesignTypographyTokens.subheadline.monospaced().weight(.semibold))
                        Text("\(chip.decimalValue)")
                            .designNumericFont(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                    }
                    .padding(.horizontal, DesignSpacingTokens.sm)
                    .padding(.vertical, 6)
                    .background(bg, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
                    .overlay {
                        DesignRadiusTokens.shape(DesignRadiusTokens.standard).strokeBorder(border, lineWidth: 1)
                    }
                }
            }
        }
    }

    /// 生バイト位置・HEX・DEC・参照状態を表形式で整列表示します。
    ///
    /// 責務: 各バイト位置の数値を等幅数字で比較しやすく提示します。
    private func rawHexTable(_ chips: [PIDFormulaEditorPresentation.ByteChip]) -> some View {
        Grid(alignment: .leading, horizontalSpacing: DesignSpacingTokens.lg, verticalSpacing: DesignSpacingTokens.xs) {
            GridRow {
                Text("pid_explorer.hex_table.column.var").font(DesignTypographyTokens.caption.weight(.semibold))
                Text("pid_explorer.hex_table.column.byte").font(DesignTypographyTokens.caption.weight(.semibold))
                Text("pid_explorer.hex_table.column.hex").font(DesignTypographyTokens.caption.weight(.semibold))
                Text("pid_explorer.hex_table.column.dec").font(DesignTypographyTokens.caption.weight(.semibold))
                Text("pid_explorer.hex_table.column.referenced").font(DesignTypographyTokens.caption.weight(.semibold))
            }
            .foregroundStyle(DesignColorTokens.textSecondary)
            Divider()
            ForEach(chips) { chip in
                GridRow {
                    Text(verbatim: chip.variableName)
                        .font(DesignTypographyTokens.caption.monospaced().weight(.bold))
                        .foregroundStyle(chip.isReferenced ? DesignColorTokens.accentCyan : DesignColorTokens.textPrimary)
                    Text(verbatim: "#\(chip.id)")
                        .designNumericFont(DesignTypographyTokens.caption.monospaced())
                    Text(verbatim: "0x\(chip.hexText)")
                        .designNumericFont(DesignTypographyTokens.caption.monospaced())
                    Text(verbatim: "\(chip.decimalValue)")
                        .designNumericFont(DesignTypographyTokens.caption.monospaced())
                    Image(systemName: chip.isReferenced ? "checkmark.circle.fill" : "minus")
                        .foregroundStyle(chip.isReferenced ? DesignColorTokens.accentCyan : DesignColorTokens.textTertiary)
                        .font(DesignTypographyTokens.caption)
                }
            }
        }
        .padding(.top, DesignSpacingTokens.xs)
    }

    /// モノスペース数式エディタおよび定義メタデータ入力カードを描画します。
    private var formulaEditorCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text("pid_explorer.formula_lab.title")
                    .font(DesignTypographyTokens.cardTitle)
                if state.hasUnsavedDraft {
                    DesignStatusCapsuleBadge(
                        titleKey: "pid_explorer.formula_lab.unsaved_badge",
                        foregroundColor: DesignColorTokens.warningPeakOrange,
                        backgroundColor: DesignColorTokens.warningPeakOrange.opacity(0.15)
                    )
                }
                Spacer(minLength: 0)
            }
            identityFieldsRow
            formulaInputFields
            metadataFieldsRow
        }
        .padding(DesignSpacingTokens.md)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
    }

    /// Service・PID・CAN TX/RX ヘッダー・車種型式の入力行です。
    private var identityFieldsRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text("pid_explorer.formula_lab.field.service").font(DesignTypographyTokens.caption).foregroundStyle(DesignColorTokens.textSecondary)
                Picker("", selection: draftBinding(\.service)) {
                    Text(verbatim: "0x01").tag(UInt8(0x01))
                    Text(verbatim: "0x21").tag(UInt8(0x21))
                    Text(verbatim: "0x22").tag(UInt8(0x22))
                }
                .labelsHidden()
                .frame(width: 84)
            }
            labeledMonoField("pid_explorer.formula_lab.field.pid_hex", text: draftBinding(\.pidText), width: 92)
            labeledMonoField("pid_explorer.formula_lab.field.can_tx", text: draftBinding(\.headerText), width: 84)
            labeledMonoField("pid_explorer.formula_lab.field.can_rx", text: draftBinding(\.responseHeaderText), width: 84)
            labeledMonoField("pid_explorer.formula_lab.field.model_code", text: draftBinding(\.vehicleModelCode), width: 96)
            Spacer(minLength: 0)
        }
    }

    /// モノスペース数式入力・代表サンプル Hex・必要バイト数・単位の入力欄です。
    private var formulaInputFields: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.md) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("pid_explorer.formula_lab.field.formula")
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    TextField("", text: draftBinding(\.formula), prompt: Text(verbatim: "((A*256)+B)/10"))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                        .accessibilityIdentifier("macos-pid-explorer-formula-field")
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("pid_explorer.formula_lab.field.bytes_count \(state.formulaDraft.requiredByteCount)")
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    Stepper("", value: draftBinding(\.requiredByteCount), in: 1...8)
                        .labelsHidden()
                }
                labeledMonoField("pid_explorer.formula_lab.field.unit", text: draftBinding(\.unit), width: 80)
            }
            HStack(spacing: DesignSpacingTokens.md) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("pid_explorer.submission.field.sample_hex")
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    TextField("", text: draftBinding(\.sampleHexText), prompt: Text(verbatim: "0F A0"))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                        .accessibilityIdentifier("macos-pid-explorer-sample-hex-field")
                }
                labeledMonoField("pid_explorer.formula_lab.field.min", text: draftBinding(\.minimumValueText), width: 80)
                labeledMonoField("pid_explorer.formula_lab.field.max", text: draftBinding(\.maximumValueText), width: 80)
            }
        }
    }

    /// 表示名・カテゴリ・取得頻度・メモ・出典 URI 入力欄です。
    private var metadataFieldsRow: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.md) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("pid_explorer.submission.field.display_name")
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    TextField("", text: draftBinding(\.displayName))
                        .textFieldStyle(.roundedBorder)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("pid_explorer.submission.field.category")
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    Picker("", selection: draftBinding(\.category)) {
                        Text(verbatim: "—").tag(Optional<OBDPIDCategory>.none)
                        ForEach(OBDPIDCategory.allCases, id: \.self) { cat in
                            Text(LocalizedStringKey(cat.nameKey)).tag(Optional(cat))
                        }
                    }
                    .labelsHidden()
                    .frame(width: 170)
                }
                pollingTierPicker
            }
            HStack(spacing: DesignSpacingTokens.md) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("pid_explorer.submission.field.notes")
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    TextField("", text: draftBinding(\.notes))
                        .textFieldStyle(.roundedBorder)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("pid_explorer.submission.field.source_uri")
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    TextField("", text: draftBinding(\.sourceURI), prompt: Text(verbatim: "https://..."))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.callout, design: .monospaced))
                }
            }
        }
    }

    /// 応答駆動ポーリングの取得頻度階層を選択するセグメントピッカーです。
    private var pollingTierPicker: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("pid_explorer.formula_lab.field.polling_tier")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Picker("", selection: draftBinding(\.pollingTier)) {
                ForEach(OBDPIDPollingTier.allCases, id: \.self) { tier in
                    Text(LocalizedStringKey(PIDExplorerDisplayFormatting.pollingTierTitleKey(for: tier)))
                        .tag(tier)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(minWidth: 180)
            .accessibilityIdentifier("macos-pid-explorer-polling-tier-picker")
        }
    }

    /// 即時プレビュー結果・インラインエラー・保存/投稿/削除アクション行を描画します。
    private var previewAndActionsCard: some View {
        let preview = state.formulaPreview
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.md) {
                Text(verbatim: preview.formattedValueText ?? "—")
                    .font(DesignTypographyTokens.kpiValue)
                    .foregroundStyle(
                        preview.isOutOfRangeWarning
                            ? DesignColorTokens.warningPeakOrange
                            : DesignColorTokens.accentCyan
                    )
                    .accessibilityIdentifier("macos-pid-explorer-preview-value")
                Spacer(minLength: 0)
            }
            if let banner = MacOSPIDExplorerPresentation.formulaPreviewBanner(for: preview) {
                MacOSPIDExplorerOriginBadge(variant: .inlineBanner(banner))
            }
            actionButtonsRow
        }
        .padding(DesignSpacingTokens.md)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
    }

    /// 破棄・下書き保存・確定保存・投稿・削除のアクションボタン群です。
    private var actionButtonsRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Button("pid_explorer.common.cancel") { send(.discardDraft) }
                .buttonStyle(.bordered)
                .disabled(!state.hasUnsavedDraft && state.formulaDraft.editingCustomID == nil)
            if let editingID = state.formulaDraft.editingCustomID {
                Button("pid_explorer.action.delete_custom", role: .destructive) { send(.deleteCustomPID(editingID)) }
                    .buttonStyle(.bordered)
                    .disabled(state.isSavingCustomPID)
            }
            Spacer(minLength: 0)
            if let editingID = state.formulaDraft.editingCustomID, !state.formulaDraft.isDraft {
                Button("pid_explorer.submission.submit") {
                    send(.presentSubmissionSheet(customPIDID: editingID))
                }
                .buttonStyle(.bordered)
                .disabled(state.nonEmptyAccountIdentifier == nil || state.submissionSheet.isSubmitting)
            }
            Button("pid_explorer.action.save_draft") { send(.saveCustomPID(asDraft: true)) }
                .buttonStyle(.bordered)
                .disabled(state.isSavingCustomPID)
            Button("pid_explorer.action.save") { send(.saveCustomPID(asDraft: false)) }
                .buttonStyle(.borderedProminent)
                .tint(DesignColorTokens.accentCyan)
                .disabled(state.isSavingCustomPID)
                .accessibilityIdentifier("macos-pid-explorer-save-button")
        }
    }

    /// 等幅入力用の小見出し付きテキストフィールドを構築します。
    ///
    /// 責務: Hex・数値・型式入力欄の等幅スタイルと幅制約を一貫適用します。
    private func labeledMonoField(_ titleKey: String, text: Binding<String>, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            TextField("", text: text)
                .textFieldStyle(.roundedBorder)
                .font(.system(.callout, design: .monospaced))
                .frame(width: width)
        }
    }

    /// ドラフト任意フィールドへの変更を `isDirty = true` 付きで `updateDraft` アクションへ流す `Binding` を生成します。
    ///
    /// 責務: 全編集フィールドから一貫して即時プレビュー更新と未保存保護フラグを発火させます。
    private func draftBinding<Value>(
        _ keyPath: WritableKeyPath<PIDExplorerState.FormulaDraft, Value>
    ) -> Binding<Value> {
        Binding(
            get: { state.formulaDraft[keyPath: keyPath] },
            set: { newValue in
                var next = state.formulaDraft
                next[keyPath: keyPath] = newValue
                next.isDirty = true
                send(.updateDraft(next))
            }
        )
    }
}
#endif
