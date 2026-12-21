#if os(macOS)
import SwiftUI
import ZD8Domain

/// 部品別履歴の入力値 1 項目です。項目名と値を並べます。
struct MacOSMaintenancePartHistoryValue: View {
    /// 表示する項目の要約です。
    let entry: MaintenanceFieldValueSummaryEntry

    /// 項目名と値を 1 行に並べます。
    ///
    /// 責務: 値の種類ごとに文字列・数値・選択肢名・オン/オフを描画します。
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(LocalizedStringKey(entry.fieldLocalizationKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .frame(width: MacOSMaintenanceMetrics.fieldLabelWidth, alignment: .leading)
            valueText
                .font(DesignTypographyTokens.callout)
            Spacer(minLength: 0)
        }
    }

    /// 値の描画です。
    @ViewBuilder
    private var valueText: some View {
        switch entry.value {
        case let .text(text):
            Text(text)
        case let .number(number):
            Text("\(number.formatted()) \(entry.unitSymbol ?? "")")
                .designNumericFont(DesignTypographyTokens.callout)
        case .choice, .choices:
            Text(optionNames)
        case .flag:
            Image(systemName: "checkmark")
        }
    }

    /// 選ばれた選択肢の名前を読点でつないだ文字列です。
    private var optionNames: AttributedString {
        let names = entry.optionLocalizationKeys.map { String(localized: String.LocalizationValue($0)) }
        return AttributedString(names.joined(separator: ", "))
    }
}
#endif
