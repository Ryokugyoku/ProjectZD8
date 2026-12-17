#if os(iOS)
import SwiftUI

/// 製品名とモバイル向けの標語をコンパクトに示すホームのブランド表示です。
struct IOSHomeBrandHeader: View {
    /// ブランドタイルと製品名・標語を横に並べます。
    ///
    /// 責務: ホーム上端のコンパクトなブランド表示を `RevTorqueBrandMark` とデザインシステムトークンで描画します。
    var body: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            RevTorqueBrandMark(size: IOSHomeMetrics.brandMarkSize)
            VStack(alignment: .leading, spacing: 2) {
                Text("RevTorque Insight")
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("ios.shell.tagline")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}
#endif
