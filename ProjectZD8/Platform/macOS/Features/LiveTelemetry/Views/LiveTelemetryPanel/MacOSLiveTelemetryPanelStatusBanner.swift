#if os(macOS)
import SwiftUI

/// リアルタイム表示パネルの取得状態を 1 行のバナーで示します。
struct MacOSLiveTelemetryPanelStatusBanner: View {
    /// 表示する状態バナーの内容です。
    let banner: LiveTelemetryStatusBanner

    /// 状態の文言、記号または進捗、トーンの色を横に並べます。
    ///
    /// 責務: 1件の状態バナーの内容をカードベースの横長バナーへ描画します。
    var body: some View {
        let color = banner.tone.color
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        HStack(spacing: DesignSpacingTokens.md) {
            if banner.showsProgress {
                ProgressView()
                    .controlSize(.small)
                    .tint(color)
            } else {
                Image(systemName: banner.symbol)
                    .font(DesignTypographyTokens.callout.weight(.semibold))
                    .foregroundStyle(color)
            }
            Text(LocalizedStringKey(banner.key))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DesignSpacingTokens.lg)
        .padding(.vertical, DesignSpacingTokens.md)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
        .overlay {
            shape
                .fill(color.opacity(0.06))
                .allowsHitTesting(false)
        }
        .overlay {
            shape.strokeBorder(color.opacity(0.32), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }
}
#endif
