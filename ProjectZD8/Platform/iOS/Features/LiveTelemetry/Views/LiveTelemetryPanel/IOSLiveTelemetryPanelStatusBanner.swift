#if os(iOS)
import SwiftUI

/// リアルタイム表示パネルの取得状態を 1 行のバナーで示します。
struct IOSLiveTelemetryPanelStatusBanner: View {
    /// 表示する状態バナーの内容です。
    let banner: LiveTelemetryStatusBanner

    /// 状態の文言、記号または進捗、トーンのアクセント枠を横に並べます。
    ///
    /// 責務: 1件の状態バナーの内容を `DesignSurfaceStyle.contentCard` ベースの横長バナーへ描画します。
    var body: some View {
        let color = banner.tone.color
        let shape = DesignRadiusTokens.shape(IOSLiveTelemetryPanelMetrics.bannerCornerRadius)
        HStack(spacing: DesignSpacingTokens.md) {
            if banner.showsProgress {
                ProgressView()
                    .tint(color)
            } else {
                Image(systemName: banner.symbol)
                    .foregroundStyle(color)
            }
            Text(LocalizedStringKey(banner.key))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, IOSLiveTelemetryPanelMetrics.bannerHorizontalPadding)
        .padding(.vertical, IOSLiveTelemetryPanelMetrics.bannerVerticalPadding)
        .frame(minHeight: IOSLiveTelemetryPanelMetrics.bannerMinHeight)
        .designSurface(.contentCard(cornerRadius: IOSLiveTelemetryPanelMetrics.bannerCornerRadius))
        .overlay {
            shape.strokeBorder(color.opacity(0.45), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }
}
#endif
