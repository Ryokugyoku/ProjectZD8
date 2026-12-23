#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 車両エディタの右側入力セクション群（基本情報・動力・諸元）を描画します。
struct MacOSVehicleEditorFormSections: View {
    /// 車両プロフィールの編集ドラフトバインディングです。
    @Binding var draft: VehicleEditorDraft
    /// VIN 入力を許可するかどうかです。
    let isVINEditable: Bool
    /// 動力区分のバインディングです。
    let powertrain: Binding<VehiclePowertrainKind>
    /// エネルギー種別のバインディングです。
    let energySource: Binding<VehicleEnergySource>
    /// 利用可能なエネルギー種別一覧です。
    let availableEnergySources: [VehicleEnergySource]
    /// 国別法定検査名称の解決に追従する環境のロケールです。
    @Environment(\.locale) private var locale

    /// 基本情報・動力/エネルギー・諸元の 3 セクションカードを縦に並べます。
    ///
    /// 責務: `.grouped` Form に準じた macOS 標準入力行と 1pt 区切り線の視覚階層を提供します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
            identitySection
            energySection
            specificationsSection
        }
    }

    /// 基本情報セクション（車両名称・メーカー・型式・エンジン型式・VIN）です。
    private var identitySection: some View {
        let identifierKey = GaragePresentationContent.identifierFieldLabelKey(
            for: draft.profile,
            isVINEditable: isVINEditable
        )
        return sectionGroup(
            titleKey: "garage.section.identity",
            footerKey: isVINEditable ? "garage.field.vin.manual_hint" : nil
        ) {
            textFieldRow(titleKey: "garage.field.name", text: $draft.profile.name)
            hairlineDivider
            textFieldRow(titleKey: "garage.field.manufacturer", text: $draft.profile.manufacturer)
            hairlineDivider
            modelCodeRow
            hairlineDivider
            textFieldRow(titleKey: "garage.field.engine_model", text: $draft.profile.engineModel)
            hairlineDivider
            identifierRow(labelKey: LocalizedStringKey(identifierKey))
        }
    }

    /// 車両型式コードの入力行です。
    private var modelCodeRow: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Text("garage.field.model_code")
                .font(DesignTypographyTokens.body)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .frame(width: 130, alignment: .leading)
            TextField("garage.field.model_code.placeholder", text: $draft.modelCodeInput)
                .textFieldStyle(.roundedBorder)
                .designNumericFont(DesignTypographyTokens.body.monospaced())
                .accessibilityIdentifier("macos-vehicle-editor-model-code")
        }
        .padding(.horizontal, DesignSpacingTokens.lg)
        .padding(.vertical, DesignSpacingTokens.md)
    }

    /// 動力・エネルギーセクションです。
    private var energySection: some View {
        sectionGroup(titleKey: "garage.section.energy") {
            HStack {
                Text("garage.field.powertrain")
                    .font(DesignTypographyTokens.body)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer()
                Picker("garage.field.powertrain", selection: powertrain) {
                    ForEach(VehiclePowertrainKind.allCases, id: \.self) { kind in
                        Text(LocalizedStringKey(GaragePresentationContent.powertrainLabelKey(for: kind)))
                            .tag(kind)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 240, alignment: .trailing)
            }
            .padding(.horizontal, DesignSpacingTokens.lg)
            .padding(.vertical, DesignSpacingTokens.md)

            hairlineDivider

            HStack {
                Text("garage.field.energy")
                    .font(DesignTypographyTokens.body)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer()
                Picker("garage.field.energy", selection: energySource) {
                    ForEach(availableEnergySources, id: \.self) { source in
                        Text(LocalizedStringKey(GaragePresentationContent.energyLabelKey(for: source)))
                            .tag(source)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 240, alignment: .trailing)
            }
            .padding(.horizontal, DesignSpacingTokens.lg)
            .padding(.vertical, DesignSpacingTokens.md)
        }
    }

    /// 年式・タンク容量・法定検査期限・メモセクションです。
    private var specificationsSection: some View {
        sectionGroup(titleKey: "garage.section.other") {
            modelYearRow
            hairlineDivider
            tankCapacityRow
            hairlineDivider
            inspectionToggleRow
            if draft.hasInspectionDueDate {
                hairlineDivider
                inspectionDatePickerRow
            }
            hairlineDivider
            noteRow
        }
    }

    /// 年式入力行です。
    private var modelYearRow: some View {
        HStack {
            Text("garage.field.model_year")
                .font(DesignTypographyTokens.body)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer()
            TextField(
                "garage.field.model_year",
                value: $draft.profile.modelYear,
                format: .number.grouping(.never)
            )
            .textFieldStyle(.roundedBorder)
            .designNumericFont()
            .multilineTextAlignment(.trailing)
            .frame(width: 140)
        }
        .padding(.horizontal, DesignSpacingTokens.lg)
        .padding(.vertical, DesignSpacingTokens.md)
    }

    /// タンク容量入力行です。
    private var tankCapacityRow: some View {
        HStack {
            Text("garage.field.tank")
                .font(DesignTypographyTokens.body)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer()
            TextField(
                "garage.field.tank",
                value: $draft.profile.tankCapacityLiters,
                format: .number.precision(.fractionLength(0...1))
            )
            .textFieldStyle(.roundedBorder)
            .designNumericFont()
            .multilineTextAlignment(.trailing)
            .frame(width: 140)
        }
        .padding(.horizontal, DesignSpacingTokens.lg)
        .padding(.vertical, DesignSpacingTokens.md)
    }

    /// 法定検査期限の設定有無を切り替える行です。
    private var inspectionToggleRow: some View {
        let inspectionLabelKey = VehicleInspectionDeadlineStatus.inspectionLabelKey(for: locale)
        return HStack {
            Text(LocalizedStringKey(inspectionLabelKey))
                .font(DesignTypographyTokens.body)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer()
            Toggle(LocalizedStringKey(inspectionLabelKey), isOn: $draft.hasInspectionDueDate)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(DesignColorTokens.accentCyan)
                .accessibilityIdentifier("macos-vehicle-editor-inspection-toggle")
        }
        .padding(.horizontal, DesignSpacingTokens.lg)
        .padding(.vertical, DesignSpacingTokens.md)
    }

    /// 法定検査満了日を選択する日付ピッカー行です。
    private var inspectionDatePickerRow: some View {
        HStack {
            Text("garage.field.inspection_due_date")
                .font(DesignTypographyTokens.body)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer()
            DatePicker(
                "garage.field.inspection_due_date",
                selection: $draft.inspectionPickerDate,
                displayedComponents: .date
            )
            .labelsHidden()
            .accessibilityIdentifier("macos-vehicle-editor-inspection-picker")
        }
        .padding(.horizontal, DesignSpacingTokens.lg)
        .padding(.vertical, DesignSpacingTokens.md)
    }

    /// メモ入力行です。
    private var noteRow: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text("garage.field.note")
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textSecondary)
            TextField("garage.field.note", text: $draft.profile.note, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(3...7)
        }
        .padding(.horizontal, DesignSpacingTokens.lg)
        .padding(.vertical, DesignSpacingTokens.md)
    }

    /// 1 行分の文字列テキスト入力を構築します。
    ///
    /// 責務: 左にラベル、右に `roundedBorder` の入力欄を配置します。
    /// - Parameters:
    ///   - titleKey: フィールド名のローカライズキー。
    ///   - text: 編集対象文字列バインディング。
    /// - Returns: テキスト入力行ビュー。
    private func textFieldRow(titleKey: LocalizedStringKey, text: Binding<String>) -> some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Text(titleKey)
                .font(DesignTypographyTokens.body)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .frame(width: 130, alignment: .leading)
            TextField(titleKey, text: text)
                .textFieldStyle(.roundedBorder)
        }
        .padding(.horizontal, DesignSpacingTokens.lg)
        .padding(.vertical, DesignSpacingTokens.md)
    }

    /// VIN 入力欄または読み取り専用識別子行を構築します。
    ///
    /// 責務: 手動新規登録時は編集可能な VIN 欄、それ以外は読み取り専用表示を行います。
    /// - Parameter labelKey: 項目名のローカライズキー。
    /// - Returns: 識別子行ビュー。
    @ViewBuilder
    private func identifierRow(labelKey: LocalizedStringKey) -> some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Text(labelKey)
                .font(DesignTypographyTokens.body)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .frame(width: 130, alignment: .leading)
            if isVINEditable {
                TextField("garage.field.vin.placeholder", text: $draft.vinInput)
                    .textFieldStyle(.roundedBorder)
                    .designNumericFont(DesignTypographyTokens.body.monospaced())
            } else {
                Spacer(minLength: 0)
                Text(GaragePresentationContent.displayIdentifierText(for: draft.profile))
                    .designNumericFont(DesignTypographyTokens.callout.monospaced())
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .textSelection(.enabled)
            }
        }
        .padding(.horizontal, DesignSpacingTokens.lg)
        .padding(.vertical, DesignSpacingTokens.md)
    }

    /// 見出し・フッター付きのセクションカードを構築します。
    ///
    /// 責務: セクション見出しと 1pt 境界線付きカードコンテナの体裁を統一します。
    /// - Parameters:
    ///   - titleKey: セクション見出しのローカライズキー。
    ///   - footerKey: フッター説明のローカライズキー。
    ///   - content: セクション内に配置する入力行群。
    /// - Returns: セクションカードビュー。
    private func sectionGroup<Content: View>(
        titleKey: LocalizedStringKey,
        footerKey: LocalizedStringKey? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text(titleKey)
                .font(DesignTypographyTokens.footnote.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .padding(.horizontal, DesignSpacingTokens.xs)
            VStack(spacing: 0) {
                content()
            }
            .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
            if let footerKey {
                Text(footerKey)
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .padding(.horizontal, DesignSpacingTokens.xs)
            }
        }
    }

    /// 1pt の水平区切り線です。
    private var hairlineDivider: some View {
        Rectangle()
            .fill(DesignColorTokens.separator)
            .frame(height: 1)
    }
}
#endif
