#if os(iOS)
import SwiftUI
import ZD8Domain

/// 部品別履歴などで、項目の値を読み取り専用のテキストで表示します。
struct IOSMaintenanceFieldValueText: View {
    /// 表示する項目の要約です。
    let entry: MaintenanceFieldValueSummaryEntry

    /// 値の種類に応じたテキストを返します。
    ///
    /// 責務: 要約の値を、単位や選択肢の表示名つきで1行にします。
    var body: some View {
        switch entry.value {
        case let .text(text):
            Text(text)
        case let .number(number):
            numberText(number)
        case .choice, .choices:
            Text(entry.optionLocalizationKeys.map { String(localized: String.LocalizationValue($0)) }.joined(separator: " / "))
        case let .flag(flag):
            Image(systemName: flag ? "checkmark.circle.fill" : "circle")
        }
    }

    /// 数値と、あれば単位をつないだテキストです。
    ///
    /// 責務: 数値を地域の書式にして単位を後ろに付けます。
    /// - Parameter number: 表示する数値。
    /// - Returns: 数値のテキスト。
    private func numberText(_ number: Double) -> Text {
        let formatted = Text(number, format: .number)
        guard let unit = entry.unitSymbol else { return formatted }
        return formatted + Text(" ") + Text(unit)
    }
}
#endif
