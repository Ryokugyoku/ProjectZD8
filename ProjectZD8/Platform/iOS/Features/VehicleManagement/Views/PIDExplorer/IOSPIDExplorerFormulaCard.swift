#if os(iOS)
import SwiftUI
import ZD8Domain

/// Screen #28 案A の折りたたみ式数式ラボカード（バイトチップ・即時プレビュー・インラインエラー・保存／投稿）です。
struct IOSPIDExplorerFormulaCard: View {
    /// アクセシビリティ設定で動きを抑える必要があるかどうかです。
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    /// 現在の独自 PID 探索画面全体状態です。
    let state: PIDExplorerState
    /// カードの展開状態です。
    @Binding var isExpanded: Bool
    /// 型付き操作の送出先です。
    let send: (PIDExplorerAction) -> Void

    /// 折りたたみヘッダー、バイトチップ可視化、即時数式プレビュー、入力フォーム、保存／投稿操作を描画します。
    ///
    /// 責務: 片手操作向けの折りたたみカードとして編集ドラフトの更新と即時デコード評価を提供します。
    var body: some View {
        let disclosure = IOSPIDExplorerPresentation.formulaLabDisclosure(
            for: state,
            isExpanded: isExpanded
        )
        Section {
            disclosureHeader(disclosure)
            if isExpanded {
                previewAndChipsBlock
                identityFieldsBlock
                formulaFieldsBlock
                actionButtonsBlock
            }
        }
        .accessibilityIdentifier("ios-pid-explorer-formula-card")
    }

    /// 折りたたみ／展開を切り替えるヘッダー行です。
    ///
    /// 責務: 要約コード・編集中／未保存バッジと 44pt 以上のタップ領域を確保した開閉操作を提供します。
    private func disclosureHeader(
        _ disclosure: IOSPIDExplorerPresentation.FormulaLabDisclosure
    ) -> some View {
        Button {
            if accessibilityReduceMotion {
                isExpanded.toggle()
            } else {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isExpanded.toggle()
                }
            }
        } label: {
            HStack(spacing: IOSPIDExplorerPresentation.Layout.compactSpacing) {
                Image(systemName: "function")
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .accessibilityHidden(true)
                Text(LocalizedStringKey(disclosure.titleKey))
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                if let summaryCode = disclosure.summaryCode {
                    Text(verbatim: summaryCode)
                        .designNumericFont(DesignTypographyTokens.caption.monospaced().weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
                Spacer(minLength: DesignSpacingTokens.xs)
                if let badgeKey = disclosure.statusBadgeKey {
                    let badgeTint = disclosure.hasUnsavedDraft
                        ? DesignColorTokens.warningPeakOrange
                        : DesignColorTokens.accentCyan
                    DesignStatusCapsuleBadge(
                        titleKey: badgeKey,
                        foregroundColor: badgeTint,
                        backgroundColor: badgeTint.opacity(0.14)
                    )
                }
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: IOSPIDExplorerPresentation.Layout.minimumTapTargetHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(LocalizedStringKey(disclosure.toggleHintKey))
        .accessibilityIdentifier("ios-pid-explorer-formula-toggle")
    }

    /// バイトチップ列・リアルタイムプレビュー数値・インラインエラーバナーを描画します。
    ///
    /// 責務: `A`〜`H` の参照範囲と `OBDPIDPayloadDecoder.previewDecode` 結果を等幅数字で即時表示します。
    @ViewBuilder
    private var previewAndChipsBlock: some View {
        if !state.formulaPreview.byteChips.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: IOSPIDExplorerPresentation.Layout.compactSpacing) {
                    ForEach(state.formulaPreview.byteChips) { chip in
                        byteChipPill(chip)
                    }
                }
                .padding(.vertical, DesignSpacingTokens.xs)
            }
        }
        if let valueText = state.formulaPreview.formattedValueText {
            let valueTint = state.formulaPreview.isOutOfRangeWarning
                ? DesignColorTokens.warningPeakOrange
                : DesignColorTokens.accentCyan
            HStack {
                Text(LocalizedStringKey("pid_explorer.submission.field.definition_summary"))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Spacer()
                Text(verbatim: valueText)
                    .designNumericFont(DesignTypographyTokens.kpiValue)
                    .foregroundStyle(valueTint)
            }
        }
        if let banner = IOSPIDExplorerPresentation.formulaPreviewBanner(for: state.formulaPreview) {
            IOSPIDExplorerOriginBadge(.inlineBanner(banner))
        }
    }

    /// 1 バイト分の変数名・Hex・10進値チップを描画します。
    ///
    /// 責務: 数式で参照中のバイトをシアン枠で強調し、参照外バイトと視覚的に区別します。
    private func byteChipPill(_ chip: PIDFormulaEditorPresentation.ByteChip) -> some View {
        let tint = chip.isReferenced ? DesignColorTokens.accentCyan : DesignColorTokens.textSecondary
        let shape = DesignRadiusTokens.shape(IOSPIDExplorerPresentation.Layout.badgeCornerRadius)
        return VStack(spacing: 2) {
            Text(verbatim: chip.variableName)
                .font(DesignTypographyTokens.caption.monospaced().weight(.bold))
                .foregroundStyle(tint)
            Text(verbatim: chip.hexText)
                .designNumericFont(DesignTypographyTokens.subheadline.monospaced().weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
            Text(verbatim: "\(chip.decimalValue)")
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .padding(.horizontal, DesignSpacingTokens.sm)
        .padding(.vertical, DesignSpacingTokens.xs)
        .background(
            chip.isReferenced ? tint.opacity(0.10) : DesignColorTokens.backgroundSecondary,
            in: shape
        )
        .overlay {
            shape.strokeBorder(tint.opacity(chip.isReferenced ? 0.55 : 0.2), lineWidth: 1)
        }
    }

    /// Service・PID・ヘッダー・型式・名称・代表 Hex 入力群です。
    ///
    /// 責務: ドラフトの識別情報と代表ペイロード入力を型付き更新アクションへ繋ぎます。
    @ViewBuilder
    private var identityFieldsBlock: some View {
        Picker(LocalizedStringKey("pid_explorer.formula_lab.field.service"), selection: draftBinding(\.service)) {
            Text(verbatim: "0x01").tag(UInt8(0x01))
            Text(verbatim: "0x21").tag(UInt8(0x21))
            Text(verbatim: "0x22").tag(UInt8(0x22))
        }
        .pickerStyle(.segmented)

        HStack(spacing: IOSPIDExplorerPresentation.Layout.compactSpacing) {
            TextField(LocalizedStringKey("pid_explorer.formula_lab.field.pid_hex"), text: draftBinding(\.pidText))
                .designNumericFont(DesignTypographyTokens.body.monospaced())
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            TextField(LocalizedStringKey("pid_explorer.formula_lab.field.tx_header_prompt"), text: draftBinding(\.headerText))
                .designNumericFont(DesignTypographyTokens.body.monospaced())
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            TextField(LocalizedStringKey("pid_explorer.formula_lab.field.rx_header_prompt"), text: draftBinding(\.responseHeaderText))
                .designNumericFont(DesignTypographyTokens.body.monospaced())
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
        }

        HStack(spacing: IOSPIDExplorerPresentation.Layout.compactSpacing) {
            TextField(LocalizedStringKey("garage.field.model_code.placeholder"), text: draftBinding(\.vehicleModelCode))
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            TextField(LocalizedStringKey("pid_explorer.submission.field.display_name"), text: draftBinding(\.displayName))
        }

        TextField(LocalizedStringKey("pid_explorer.submission.field.sample_hex"), text: draftBinding(\.sampleHexText))
            .designNumericFont(DesignTypographyTokens.body.monospaced())
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
    }

    /// 必要バイト数・数式・単位・最小/最大・カテゴリ・頻度入力群です。
    ///
    /// 責務: 数式パラメータ変更のたびに `FormulaDraft` を更新し即時プレビューを再評価させます。
    @ViewBuilder
    private var formulaFieldsBlock: some View {
        Stepper(value: draftBinding(\.requiredByteCount), in: 1...8) {
            HStack {
                Text(LocalizedStringKey("pid_explorer.formula_lab.field.bytes_ah"))
                    .font(DesignTypographyTokens.subheadline)
                Spacer()
                Text("\(state.formulaDraft.requiredByteCount)")
                    .designNumericFont(DesignTypographyTokens.body.weight(.semibold))
            }
        }
        TextField(LocalizedStringKey("pid_explorer.formula_lab.field.formula_placeholder"), text: draftBinding(\.formula))
            .designNumericFont(DesignTypographyTokens.body.monospaced())
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        HStack(spacing: IOSPIDExplorerPresentation.Layout.compactSpacing) {
            TextField(LocalizedStringKey("pid_explorer.formula_lab.field.unit"), text: draftBinding(\.unit))
                .autocorrectionDisabled()
            TextField(LocalizedStringKey("pid_explorer.formula_lab.field.min"), text: draftBinding(\.minimumValueText))
                .designNumericFont(DesignTypographyTokens.body)
                .keyboardType(.numbersAndPunctuation)
            TextField(LocalizedStringKey("pid_explorer.formula_lab.field.max"), text: draftBinding(\.maximumValueText))
                .designNumericFont(DesignTypographyTokens.body)
                .keyboardType(.numbersAndPunctuation)
        }
        Picker(LocalizedStringKey("pid_explorer.submission.field.category"), selection: draftBinding(\.category)) {
            Text(verbatim: "-").tag(OBDPIDCategory?.none)
            ForEach(OBDPIDCategory.allCases, id: \.self) { category in
                Text(LocalizedStringKey(category.titleKey)).tag(Optional(category))
            }
        }
        Picker(LocalizedStringKey("pid_explorer.formula_lab.field.polling_tier"), selection: draftBinding(\.pollingTier)) {
            ForEach(OBDPIDPollingTier.allCases, id: \.self) { tier in
                Text(LocalizedStringKey(PIDExplorerDisplayFormatting.pollingTierTitleKey(for: tier)))
                    .tag(tier)
            }
        }
        .pickerStyle(.segmented)
    }

    /// 下書き保存・確定保存・コミュニティ投稿・破棄・削除操作ボタン群です。
    ///
    /// 責務: ドラフト状態および保存済み独自 PID の種別に応じて適切な保存・投稿・削除操作を提示します。
    @ViewBuilder
    private var actionButtonsBlock: some View {
        HStack(spacing: IOSPIDExplorerPresentation.Layout.compactSpacing) {
            Button {
                send(.saveCustomPID(asDraft: true))
            } label: {
                Text(LocalizedStringKey("pid_explorer.action.save_draft"))
                    .frame(maxWidth: .infinity, minHeight: IOSPIDExplorerPresentation.Layout.minimumTapTargetHeight)
            }
            .buttonStyle(.bordered)
            .tint(DesignColorTokens.accentCyan)
            .disabled(state.isSavingCustomPID)

            Button {
                send(.saveCustomPID(asDraft: false))
            } label: {
                Text(LocalizedStringKey("pid_explorer.action.save"))
                    .frame(maxWidth: .infinity, minHeight: IOSPIDExplorerPresentation.Layout.minimumTapTargetHeight)
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .disabled(state.isSavingCustomPID)
        }

        if let editingID = state.formulaDraft.editingCustomID {
            HStack(spacing: IOSPIDExplorerPresentation.Layout.compactSpacing) {
                if !state.formulaDraft.isDraft && !state.hasUnsavedDraft {
                    Button {
                        send(.presentSubmissionSheet(customPIDID: editingID))
                    } label: {
                        Label(
                            LocalizedStringKey("pid_explorer.toolbar.submit_community"),
                            systemImage: "arrow.up.doc"
                        )
                        .frame(maxWidth: .infinity, minHeight: IOSPIDExplorerPresentation.Layout.minimumTapTargetHeight)
                    }
                    .buttonStyle(.bordered)
                    .tint(DesignColorTokens.accentCyan)
                }
                Button(role: .destructive) {
                    send(.deleteCustomPID(editingID))
                } label: {
                    Label(LocalizedStringKey("pid_explorer.action.delete_custom"), systemImage: "trash")
                        .frame(maxWidth: .infinity, minHeight: IOSPIDExplorerPresentation.Layout.minimumTapTargetHeight)
                }
                .buttonStyle(.bordered)
            }
        }
        if state.hasUnsavedDraft || state.formulaDraft.editingCustomID != nil {
            Button(LocalizedStringKey("pid_explorer.common.cancel"), role: .cancel) {
                send(.discardDraft)
            }
            .frame(maxWidth: .infinity, minHeight: IOSPIDExplorerPresentation.Layout.minimumTapTargetHeight)
        }
    }

    /// `FormulaDraft` の任意フィールドを `isDirty = true` 付きで更新するバインディングを生成します。
    ///
    /// 責務: 入力変更時に未保存保護フラグを立てつつ `.updateDraft` アクションを送出します。
    private func draftBinding<Value>(
        _ keyPath: WritableKeyPath<PIDExplorerState.FormulaDraft, Value>
    ) -> Binding<Value> {
        Binding(
            get: { state.formulaDraft[keyPath: keyPath] },
            set: { newValue in
                var updated = state.formulaDraft
                updated[keyPath: keyPath] = newValue
                updated.isDirty = true
                send(.updateDraft(updated))
            }
        )
    }
}
#endif
