#if os(macOS)
import SwiftUI

/// メンテナンス状況の残り距離・残り日数を1行で示します。
struct MacOSMaintenanceDueRemainingLabel: View {
    /// 表示する文言の部品です。
    let remaining: MaintenanceDueRemainingText

    /// 文言のキーに距離または日数を差し込んで描画します。
    ///
    /// 責務: 残り(超過)の文言を、現在の言語の書式で出します。
    var body: some View {
        Text(text)
    }

    /// 書式に値を差し込んだ文言です。
    private var text: String {
        let format = String(localized: String.LocalizationValue(remaining.localizationKey))
        if let kilometers = remaining.kilometers {
            let distance = Measurement(value: kilometers, unit: UnitLength.kilometers).formatted(
                .measurement(
                    width: .abbreviated,
                    usage: .asProvided,
                    numberFormatStyle: .number.precision(.fractionLength(0))
                )
            )
            return String(format: format, distance)
        }
        return String(format: format, remaining.days ?? 0)
    }
}
#endif
