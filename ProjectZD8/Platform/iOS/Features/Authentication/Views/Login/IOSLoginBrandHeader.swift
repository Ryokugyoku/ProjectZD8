#if os(iOS)
import SwiftUI

/// iOSログイン画面のブランドアイコン、アプリ名、タグラインを表示します。
struct IOSLoginBrandHeader: View {
    /// 見出しと説明文の横方向配置です。
    let alignment: HorizontalAlignment

    /// 高さが限られた画面向けのコンパクト余白を使用するかどうかです。
    let isCompact: Bool

    /// 大型表示向けタイトルサイズを使用するかどうかです。
    let usesDisplayTitle: Bool

    /// ブランドロゴタイルと製品紹介文を描画します。
    ///
    /// 責務: RevTorque Insightのブランド識別情報とタグラインを配置します。
    var body: some View {
        VStack(alignment: alignment, spacing: isCompact ? DesignSpacingTokens.md : DesignSpacingTokens.lg) {
            brandTile
            VStack(alignment: alignment, spacing: DesignSpacingTokens.sm) {
                Text("RevTorque Insight")
                    .font(DesignTypographyTokens.displayTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .multilineTextAlignment(textAlignment)
                    .fixedSize(horizontal: false, vertical: true)
                Text("auth.welcome.tagline")
                    .font(usesDisplayTitle ? .title3 : DesignTypographyTokens.body)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .multilineTextAlignment(textAlignment)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: frameAlignment)
    }

    /// ブランドシンボルの角丸アイコンタイルです。
    private var brandTile: some View {
        let tileSize: CGFloat = isCompact ? 68 : 80
        return ZStack {
            DesignRadiusTokens.shape(DesignRadiusTokens.glassPill)
                .fill(DesignColorTokens.accentCyan)
            Image(systemName: "gauge.with.dots.needle.50percent")
                .font(.system(size: tileSize * 0.5, weight: .semibold))
                .foregroundStyle(DesignColorTokens.backgroundPrimary)
        }
        .frame(width: tileSize, height: tileSize)
        .overlay {
            DesignRadiusTokens.shape(DesignRadiusTokens.glassPill)
                .strokeBorder(DesignColorTokens.backgroundPrimary.opacity(0.2), lineWidth: 1)
        }
        .shadow(color: DesignColorTokens.accentCyan.opacity(0.24), radius: 14, y: 6)
        .accessibilityHidden(true)
    }

    /// 横方向配置に応じたテキスト配置です。
    private var textAlignment: TextAlignment {
        alignment == .center ? .center : .leading
    }

    /// 横方向配置に応じたフレーム配置です。
    private var frameAlignment: Alignment {
        alignment == .center ? .center : .leading
    }
}
#endif
