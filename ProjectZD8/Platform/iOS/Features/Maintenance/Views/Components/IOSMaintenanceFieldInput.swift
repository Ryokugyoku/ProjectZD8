#if os(iOS)
import SwiftUI
import ZD8Domain

/// 整備明細の項目1つの入力欄です。項目の種類に応じた入力部品を出します。
struct IOSMaintenanceFieldInput: View {
    /// 入力する項目の定義です。
    let definition: MaintenanceFieldDefinition
    /// 現在の値です。未入力なら nil です。
    let value: MaintenanceFieldValue?
    /// 値が変わった時に新しい値を渡す処理です。nil は項目を消します。
    let onChange: (MaintenanceFieldValue?) -> Void

    /// 項目の種類ごとの入力欄を返します。
    ///
    /// 責務: `MaintenanceFieldKind` を対応する入力部品へ振り分けます。
    var body: some View {
        switch definition.kind {
        case .text:
            LabeledContent(LocalizedStringKey(definition.localizationKey)) {
                TextField("", text: textBinding)
                    .multilineTextAlignment(.trailing)
            }
        case let .number(unitSymbol):
            LabeledContent(LocalizedStringKey(definition.localizationKey)) {
                numberField(unitSymbol: unitSymbol)
            }
        case let .choice(options):
            choicePicker(options: options)
        case let .multiChoice(options):
            IOSMaintenanceMultiChoiceInput(
                titleKey: definition.localizationKey,
                options: options,
                selectedIDs: MaintenanceFieldValueEditing.choices(value),
                onChange: { onChange(MaintenanceFieldValueEditing.choicesValue($0)) }
            )
        case .flag:
            Toggle(LocalizedStringKey(definition.localizationKey), isOn: flagBinding)
        }
    }

    /// 数値と単位を横に並べた入力欄です。
    ///
    /// 責務: 数値欄(小数キーパッド)と、あれば単位を並べます。
    /// - Parameter unitSymbol: 単位の記号。
    /// - Returns: 数値入力View。
    private func numberField(unitSymbol: String?) -> some View {
        HStack(spacing: 4) {
            TextField("", value: numberBinding, format: .number)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
            if let unitSymbol {
                Text(unitSymbol)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: IOSMaintenanceMetrics.unitMinWidth, alignment: .leading)
            }
        }
    }

    /// 選択肢から1つを選ぶ入力欄です。
    ///
    /// 責務: 未選択を含む選択肢の Picker を作ります。
    /// - Parameter options: 選択肢。
    /// - Returns: 選択View。
    private func choicePicker(options: [MaintenanceFieldOption]) -> some View {
        Picker(LocalizedStringKey(definition.localizationKey), selection: choiceBinding) {
            Text("maintenance.field.choice.none").tag(String?.none)
            ForEach(options, id: \.id) { option in
                Text(LocalizedStringKey(option.localizationKey)).tag(Optional(option.id))
            }
        }
    }

    /// 文字列の値を読み書きする Binding です。
    private var textBinding: Binding<String> {
        Binding(
            get: { MaintenanceFieldValueEditing.text(value) },
            set: { onChange(MaintenanceFieldValueEditing.textValue($0)) }
        )
    }

    /// 数値の値を読み書きする Binding です。
    private var numberBinding: Binding<Double?> {
        Binding(
            get: { MaintenanceFieldValueEditing.number(value) },
            set: { onChange(MaintenanceFieldValueEditing.numberValue($0)) }
        )
    }

    /// 選択肢 ID を読み書きする Binding です。
    private var choiceBinding: Binding<String?> {
        Binding(
            get: { MaintenanceFieldValueEditing.choice(value) },
            set: { onChange(MaintenanceFieldValueEditing.choiceValue($0)) }
        )
    }

    /// 真偽の値を読み書きする Binding です。
    private var flagBinding: Binding<Bool> {
        Binding(
            get: { MaintenanceFieldValueEditing.flag(value) },
            set: { onChange(MaintenanceFieldValueEditing.flagValue($0)) }
        )
    }
}
#endif
