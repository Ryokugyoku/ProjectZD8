#if os(iOS)
import SwiftUI
import ZD8Domain

/// 部品別履歴などで、項目の値を読み取り専用のテキストで表示します。
struct IOSMaintenanceFieldValueText: View {
    /// アプリ内言語設定から注入される現在のロケールです。
    @Environment(\.locale) private var locale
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
            Text(Self.formattedChoices(keys: entry.optionLocalizationKeys, locale: locale))
        case let .flag(flag):
            Image(systemName: flag ? "checkmark.circle.fill" : "circle")
        }
    }

    /// 選択肢のローカライズキーを指定されたロケールで翻訳し、スラッシュ区切りで結合します。
    ///
    /// 責務: 選択肢キー配列を `locale` に従ってローカライズし、` / ` 区切りの表示文字列を返します。
    /// - Parameters:
    ///   - keys: ローカライズキーの配列。
    ///   - locale: 適用するロケール。
    /// - Returns: 結合された表示文字列。
    nonisolated static func formattedChoices(keys: [String], locale: Locale) -> String {
        keys.map { String(localized: LocalizedStringResource(String.LocalizationValue($0), locale: locale)) }
            .joined(separator: " / ")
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
