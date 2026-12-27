import SwiftUI

/// 車種専用データの適用型式を円形アクセントで表示します。
struct VehicleModelBadge: View {
    /// 表示する車両型式です。
    let modelCode: String
    /// 円形バッジの直径（pt）です。
    let size: CGFloat

    /// 型式文字列とバッジサイズを指定して生成します。
    ///
    /// 責務: 表示する型式と任意の直径を受け取り、既定値付きで保持します。
    /// - Parameters:
    ///   - modelCode: 表示する車両型式文字列。
    ///   - size: 円形バッジの直径（pt）。既定値は `VehicleModelBadgeMetrics.defaultSize`（38pt）。
    init(modelCode: String, size: CGFloat = VehicleModelBadgeMetrics.defaultSize) {
        self.modelCode = modelCode
        self.size = size
    }

    /// 型式文字列を円形の専用PID識別表示として描画します。
    ///
    /// 責務: 1件の型式文字列をiOSとmacOSで共通する円形バッジへ変換します。
    var body: some View {
        let metrics = VehicleModelBadgeMetrics.metrics(for: size)
        Text(modelCode)
            .font(.system(size: metrics.fontSize, weight: .black, design: .rounded))
            .foregroundStyle(.white)
            .minimumScaleFactor(0.7)
            .lineLimit(1)
            .frame(width: metrics.diameter, height: metrics.diameter)
            .background(
                Circle().fill(
                    LinearGradient(
                        colors: [.indigo, .blue, .cyan],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            )
            .overlay { Circle().stroke(.white.opacity(0.7), lineWidth: metrics.borderWidth) }
            .shadow(color: .blue.opacity(0.28), radius: metrics.shadowRadius, y: metrics.shadowYOffset)
            .accessibilityLabel(Text("vehicle_specific_pid.badge \(modelCode)"))
    }
}
