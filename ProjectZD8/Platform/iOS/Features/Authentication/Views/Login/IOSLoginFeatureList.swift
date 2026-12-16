#if os(iOS)
import SwiftUI

/// iOSログイン画面の主要機能3項目をApple Welcomeスタイルで表示します。
struct IOSLoginFeatureList: View {
    /// 高さが限られた画面向けのコンパクト間隔を使用するかどうかです。
    let isCompact: Bool

    /// 3件の主要機能をアイコンボックスと説明文の行として描画します。
    ///
    /// 責務: リアルタイム計測・走行ルートと規制分析・整備とトルク記録の特徴を一覧表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: isCompact ? DesignSpacingTokens.lg : DesignSpacingTokens.xl) {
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
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 1件の機能紹介行を描画します。
    ///
    /// 責務: アイコンバッジ・見出し・補足説明を1つのアクセシビリティ要素として整列させます。
    /// - Parameters:
    ///   - symbol: 機能を表すSF Symbol名。
    ///   - titleKey: 機能見出しのローカライズキー。
    ///   - descriptionKey: 機能説明のローカライズキー。
    /// - Returns: Apple Welcomeスタイルの機能紹介行。
    private func featureRow(
        symbol: String,
        titleKey: LocalizedStringKey,
        descriptionKey: LocalizedStringKey
    ) -> some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.lg) {
            ZStack {
                DesignRadiusTokens.shape(DesignRadiusTokens.md)
                    .fill(DesignColorTokens.accentCyan.opacity(0.14))
                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
            }
            .frame(width: 40, height: 40)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(titleKey)
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(descriptionKey)
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
#endif
