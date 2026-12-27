#if os(iOS)
import SwiftUI

/// メンテナンス状況の残り距離・残り日数を1行で示します。
struct IOSMaintenanceDueRemainingLabel: View {
    /// 表示する文言の部品です。
    let remaining: MaintenanceDueRemainingText
    /// 表示言語と書式に追従するための環境ロケールです。
    @Environment(\.locale) private var locale

    /// 文言のキーに距離または日数を差し込んで描画します。
    ///
    /// 責務: 残り(超過)の文言を、現在の言語の書式で出します。
    var body: some View {
        Text(Self.formattedText(for: remaining, locale: locale))
    }

    /// 残り距離または残り日数の文言を、指定ロケールの言語と書式で整形します。
    ///
    /// 責務: ローカライズキーの解決、距離単位・数値書式の適用、および引数埋め込みを行います。
    /// - Parameters:
    ///   - remaining: 表示する文言の部品。
    ///   - locale: 文言の解決と書式化に使うロケール。
    /// - Returns: 整形された文言文字列。
    nonisolated static func formattedText(
        for remaining: MaintenanceDueRemainingText,
        locale: Locale
    ) -> String {
        let format = String(localized: LocalizedStringResource(String.LocalizationValue(remaining.localizationKey), locale: locale))
        if let kilometers = remaining.kilometers {
            let distance = Measurement(value: kilometers, unit: UnitLength.kilometers).formatted(
                .measurement(
                    width: .abbreviated,
                    usage: .asProvided,
                    numberFormatStyle: .number.precision(.fractionLength(0)).locale(locale)
                ).locale(locale)
            )
            return String(format: format, locale: locale, distance)
        }
        return String(format: format, locale: locale, remaining.days ?? 0)
    }
}
#endif
