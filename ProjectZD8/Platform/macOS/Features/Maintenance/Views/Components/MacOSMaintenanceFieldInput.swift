#if os(macOS)
import SwiftUI
import ZD8Domain

/// カタログの入力項目1つを、入力形式に合った欄で編集します。
struct MacOSMaintenanceFieldInput: View {
    /// 項目の定義です。
    let definition: MaintenanceFieldDefinition
    /// 現在の値です。nil は未入力です。
    let value: MaintenanceFieldValue?
    /// 値の変更を通知する処理です。nil は未入力へ戻します。
    let onChange: (MaintenanceFieldValue?) -> Void

    /// ラベルと入力欄を1行に並べます。
    ///
    /// 責務: 項目名と、入力形式ごとの欄を配置します。
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.md) {
            label.frame(width: MacOSMaintenanceMetrics.fieldLabelWidth, alignment: .leading)
            control
            Spacer(minLength: 0)
        }
    }

    /// 項目名です。必須項目には印を付けます。
    private var label: some View {
        HStack(spacing: 2) {
            Text(LocalizedStringKey(definition.localizationKey))
            if definition.isRequired { Text(verbatim: "*").foregroundStyle(.red) }
        }
    }

    /// 入力形式ごとの欄です。
    @ViewBuilder
    private var control: some View {
        switch definition.kind {
        case .text: textControl
        case let .number(unitSymbol): numberControl(unitSymbol: unitSymbol)
        case let .choice(options): choiceControl(options: options)
        case let .multiChoice(options): multiChoiceControl(options: options)
        case .flag: flagControl
        }
    }

    /// 文字列の欄です。
    private var textControl: some View {
        TextField("", text: Binding(
            get: { MaintenanceFieldValueEditing.text(value) },
            set: { onChange(MaintenanceFieldValueEditing.textValue($0)) }
        ))
        .labelsHidden()
    }

    /// 数値の欄です。単位があれば右に添えます。
    private func numberControl(unitSymbol: String?) -> some View {
        HStack(spacing: 6) {
            TextField("", value: Binding(
                get: { MaintenanceFieldValueEditing.number(value) },
                set: { onChange(MaintenanceFieldValueEditing.numberValue($0)) }
            ), format: .number)
            .labelsHidden()
            .multilineTextAlignment(.trailing)
            .frame(width: MacOSMaintenanceMetrics.numberFieldWidth)
            if let unitSymbol { Text(unitSymbol).foregroundStyle(DesignColorTokens.textSecondary) }
        }
    }

    /// 1つ選ぶ欄です。
    private func choiceControl(options: [MaintenanceFieldOption]) -> some View {
        Picker("", selection: Binding(
            get: { MaintenanceFieldValueEditing.choice(value) },
            set: { onChange(MaintenanceFieldValueEditing.choiceValue($0)) }
        )) {
            Text(verbatim: "-").tag(String?.none)
            ForEach(options, id: \.id) { option in
                Text(LocalizedStringKey(option.localizationKey)).tag(Optional(option.id))
            }
        }
        .labelsHidden()
        .fixedSize()
    }

    /// 複数選ぶ欄です。
    private func multiChoiceControl(options: [MaintenanceFieldOption]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(options, id: \.id) { option in
                Toggle(LocalizedStringKey(option.localizationKey), isOn: choiceToggle(optionID: option.id))
                    .toggleStyle(.checkbox)
            }
        }
    }

    /// 複数選択の1つの選択肢の入り切りを、選択済みIDの並びへ接続します。
    private func choiceToggle(optionID: String) -> Binding<Bool> {
        Binding(
            get: { MaintenanceFieldValueEditing.choices(value).contains(optionID) },
            set: { isOn in
                let current = MaintenanceFieldValueEditing.choices(value)
                let next = isOn ? current + [optionID] : current.filter { $0 != optionID }
                onChange(MaintenanceFieldValueEditing.choicesValue(next))
            }
        )
    }

    /// オン/オフの欄です。
    private var flagControl: some View {
        Toggle("", isOn: Binding(
            get: { MaintenanceFieldValueEditing.flag(value) },
            set: { onChange(MaintenanceFieldValueEditing.flagValue($0)) }
        ))
        .labelsHidden()
    }
}
#endif
