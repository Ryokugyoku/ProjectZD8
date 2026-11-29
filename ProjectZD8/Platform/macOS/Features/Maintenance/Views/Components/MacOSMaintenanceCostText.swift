#if os(macOS)
import SwiftUI

/// 費用を、地域の通貨で描画します。
struct MacOSMaintenanceCostText: View {
    /// 費用です。
    let cost: Decimal

    /// 費用を通貨つきの文字列にします。
    ///
    /// 責務: 費用を現在の地域の通貨で整形します。
    var body: some View {
        Text(cost, format: .currency(code: Locale.current.currency?.identifier ?? "JPY"))
    }
}
#endif
