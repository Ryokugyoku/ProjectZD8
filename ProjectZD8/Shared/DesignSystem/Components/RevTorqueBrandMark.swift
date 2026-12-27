import SwiftUI

/// RevTorque Insightのアプリアイコン風ブランドタイルです。
struct RevTorqueBrandMark: View {
    /// タイルの一辺の長さです。
    let size: CGFloat

    /// ブランドタイル下部にシアン発光シャドウを付与するかどうかです。
    let showsShadow: Bool

    /// 指定サイズでブランドタイルを生成します。
    ///
    /// 責務: 1件のブランドタイルへ表示寸法とシャドウ有無を固定します。
    /// - Parameters:
    ///   - size: タイルの一辺の長さ。
    ///   - showsShadow: シャドウを描画する場合は `true`。既定値は `true` です。
    init(size: CGFloat, showsShadow: Bool = true) {
        self.size = size
        self.showsShadow = showsShadow
    }

    /// 深いネイビーのタイルへ計器シンボルとピーク強調点を描画します。
    ///
    /// 責務: 製品名の隣に置く装飾ブランドタイルを描画します。
    var body: some View {
        applyShadowIfNeeded(to: tileContent)
            .accessibilityHidden(true)
    }

    /// タイルの背景・シンボル・ピーク強調点・枠線を構成します。
    private var tileContent: some View {
        let tileShape = DesignRadiusTokens.shape(size * 0.27)
        return ZStack {
            tileShape
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.015, green: 0.075, blue: 0.14),
                            Color(red: 0.025, green: 0.15, blue: 0.23)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Image(systemName: "gauge.with.dots.needle.50percent")
                .font(.system(size: size * 0.47, weight: .semibold))
                .foregroundStyle(DesignColorTokens.accentCyan)
            Circle()
                .fill(DesignColorTokens.warningPeakOrange)
                .frame(width: size * 0.1, height: size * 0.1)
                .offset(x: size * 0.25, y: -size * 0.23)
        }
        .frame(width: size, height: size)
        .overlay {
            tileShape
                .stroke(DesignColorTokens.accentCyan.opacity(0.32), lineWidth: 1)
        }
    }

    /// `showsShadow` に応じてデザインシステム準拠のシアン発光シャドウを付与します。
    ///
    /// 責務: 呼び出し側の要件に合わせてブランドタイルの影描画を切り替えます。
    /// - Parameter content: 装飾対象のブランドタイル View。
    /// - Returns: シャドウ適用有無を反映した View。
    @ViewBuilder
    private func applyShadowIfNeeded<Content: View>(to content: Content) -> some View {
        if showsShadow {
            content.shadow(
                color: DesignColorTokens.accentCyan.opacity(0.3),
                radius: size * 0.28,
                y: size * 0.12
            )
        } else {
            content
        }
    }
}
