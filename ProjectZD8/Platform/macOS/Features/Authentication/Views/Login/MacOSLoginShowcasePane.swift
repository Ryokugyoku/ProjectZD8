#if os(macOS)
import SwiftUI

/// macOSログイン画面の左ペイン（ブランド紹介・主要機能・対応仕様バッジ）を表示します。
struct MacOSLoginShowcasePane: View {
    /// 上下ペインを縦積み表示するコンパクト構成かどうかです。
    let isCompact: Bool

    /// シアン基調の控えめな背景面上にブランド情報と3件の主要機能を描画します。
    ///
    /// 責務: RevTorque Insightの特徴と対応環境をmacOSウェルカム画面の導入ペインとして表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brandHeader
            Spacer(minLength: isCompact ? DesignSpacingTokens.lg : DesignSpacingTokens.xl)
            featureHighlights
            Spacer(minLength: isCompact ? DesignSpacingTokens.lg : DesignSpacingTokens.xl)
            platformFooter
        }
        .padding(isCompact ? DesignSpacingTokens.xl : 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(showcaseBackground)
    }

    /// ライト／ダーク両モードに追従する淡いシアン背景面です。
    private var showcaseBackground: some View {
        ZStack {
            DesignColorTokens.backgroundPrimary
            DesignColorTokens.accentCyan.opacity(0.08)
        }
    }

    /// ブランドロゴとタグラインを表示するヘッダーです。
    private var brandHeader: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            ZStack {
                DesignRadiusTokens.shape(DesignRadiusTokens.md)
                    .fill(DesignColorTokens.accentCyan)
                Image(systemName: "gauge.with.dots.needle.50percent")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(DesignColorTokens.backgroundPrimary)
            }
            .frame(width: 48, height: 48)
            .shadow(color: DesignColorTokens.accentCyan.opacity(0.22), radius: 8, y: 3)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("RevTorque Insight")
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("auth.welcome.tagline")
                    .font(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    /// 主要機能3項目を縦に並べたハイライト一覧です。
    private var featureHighlights: some View {
        VStack(alignment: .leading, spacing: isCompact ? DesignSpacingTokens.md : DesignSpacingTokens.xl) {
            featureRow(
                symbol: "speedometer",
                titleKey: "auth.welcome.feature.telemetry.title",
                descriptionKey: "auth.welcome.feature.telemetry.description"
            )
            featureRow(
                symbol: "map.fill",
                titleKey: "auth.welcome.feature.route.title",
                descriptionKey: "auth.welcome.feature.route.description"
            )
            featureRow(
                symbol: "wrench.and.screwdriver.fill",
                titleKey: "auth.welcome.feature.maintenance.title",
                descriptionKey: "auth.welcome.feature.maintenance.description"
            )
        }
    }

    /// 1件の機能紹介行を描画します。
    ///
    /// 責務: アイコンバッジ・見出し・説明文を1件のアクセシビリティ要素として整列させます。
    /// - Parameters:
    ///   - symbol: 機能を表すSF Symbol名。
    ///   - titleKey: 機能見出しのローカライズキー。
    ///   - descriptionKey: 機能説明のローカライズキー。
    /// - Returns: macOS向け機能ハイライト行。
    private func featureRow(
        symbol: String,
        titleKey: LocalizedStringKey,
        descriptionKey: LocalizedStringKey
    ) -> some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.md) {
            ZStack {
                DesignRadiusTokens.shape(DesignRadiusTokens.standard)
                    .fill(DesignColorTokens.accentCyan.opacity(0.14))
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
            }
            .frame(width: 36, height: 36)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(titleKey)
                    .font(DesignTypographyTokens.callout.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(descriptionKey)
                    .font(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// 対応OSとプロトコル仕様を示す下部フッターです。
    private var platformFooter: some View {
        VStack(spacing: DesignSpacingTokens.md) {
            Rectangle()
                .fill(DesignColorTokens.separatorSubtle)
                .frame(height: 1)
            HStack {
                Text("auth.welcome.platform_badge")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Spacer(minLength: DesignSpacingTokens.sm)
                Text("auth.welcome.protocol_badge")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
            }
        }
    }
}
#endif
