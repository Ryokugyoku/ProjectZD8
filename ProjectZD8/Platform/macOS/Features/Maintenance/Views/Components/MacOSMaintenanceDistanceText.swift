#if os(macOS)
import SwiftUI

/// キロメートルの距離を、単位つきの整数で描画します。
struct MacOSMaintenanceDistanceText: View {
    /// 距離(km)です。
    let kilometers: Double

    /// 距離を地域に合わせた単位つきの文字列にします。
    ///
    /// 責務: 距離を小数点なしのMeasurementとして整形します。
    var body: some View {
        Text(
            Measurement(value: kilometers, unit: UnitLength.kilometers),
            format: .measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0)))
        )
    }
}
#endif
