#if os(macOS)
import SwiftUI

/// 費用を、地域の通貨で描画します。
struct MacOSMaintenanceCostText: View {
    /// 費用です。
    let cost: Decimal
    /// 表示言語と通貨書式に追従するための環境ロケールです。
    @Environment(\.locale) private var locale

    /// 費用を通貨つきの文字列にします。
    ///
    /// 責務: 費用を現在の地域の通貨で整形します。
    var body: some View {
        Text(Self.formattedCostText(cost, locale: locale))
    }

    /// ロケールに対応する通貨コードを返します。
    ///
    /// 責務: 指定ロケールの通貨識別子を解決し、未設定時は `"JPY"` へフォールバックします。
    /// - Parameter locale: 通貨解決に使うロケール。
    /// - Returns: ISO 4217 通貨コード。
    nonisolated static func currencyCode(for locale: Locale) -> String {
        locale.currency?.identifier ?? "JPY"
    }

    /// 費用を指定ロケールの通貨書式で文字列へ整形します。
    ///
    /// 責務: 解決した通貨コードと指定ロケールを用いて費用文字列を生成します。
    /// - Parameters:
    ///   - cost: 整形対象の費用。
    ///   - locale: 通貨コード解決と書式化に使うロケール。
    /// - Returns: 通貨記号付きの費用文字列。
    nonisolated static func formattedCostText(_ cost: Decimal, locale: Locale) -> String {
        cost.formatted(.currency(code: currencyCode(for: locale)).locale(locale))
    }
}
#endif
