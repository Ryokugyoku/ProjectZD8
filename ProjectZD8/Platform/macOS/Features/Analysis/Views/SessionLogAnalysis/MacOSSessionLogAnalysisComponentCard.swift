#if os(macOS)
import SwiftUI

/// macOS のセッション解析で取得できた PID を部品・系統別に示すカードです。
struct MacOSSessionLogAnalysisComponentCard: View {
    /// 部品・系統別の観察結果です。
    let insights: [SessionComponentInsight]
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// 部品・系統別の観察結果または空の案内を表示します。
    ///
    /// 責務: 部品・系統別の観察結果を Content Card 内の格子タイルへ変換します。
    var body: some View {
        let formatter = SessionLogAnalysisTextFormatter(locale: locale)
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text("analysis.components.title")
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("analysis.components.subtitle")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if insights.isEmpty {
                Text("analysis.components.empty")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 280), spacing: DesignSpacingTokens.md)],
                    spacing: DesignSpacingTokens.md
                ) {
                    ForEach(insights) { insight in
                        tile(insight, formatter: formatter)
                    }
                }
            }
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// 1 件の部品・系統の観察結果を小型カードで表示します。
    ///
    /// 責務: 1 件の観察結果を見出し・PID 名・型式バッジ・説明・等幅統計のグループカードへ変換します。
    /// - Parameters:
    ///   - insight: 表示する観察結果。
    ///   - formatter: ロケール適用済みの文字列整形器。
    /// - Returns: 格子に並べる小型カード。
    private func tile(_ insight: SessionComponentInsight, formatter: SessionLogAnalysisTextFormatter) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Label(
                LocalizedStringKey(formatter.componentTitleKey(insight.component)),
                systemImage: formatter.componentSymbol(insight.component)
            )
            .font(DesignTypographyTokens.callout.weight(.semibold))
            .foregroundStyle(DesignColorTokens.textPrimary)

            HStack(spacing: DesignSpacingTokens.sm) {
                Text(verbatim: formatter.seriesName(insight.series))
                    .font(DesignTypographyTokens.subheadline.weight(.medium))
                    .foregroundStyle(DesignColorTokens.accentCyan)
                if let modelCode = insight.series.vehicleModelCode {
                    VehicleModelBadge(modelCode: modelCode)
                }
            }

            Text(LocalizedStringKey(formatter.componentDescriptionKey(insight.component)))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: DesignSpacingTokens.xs)

            Text(verbatim: formatter.statisticsText(insight.series))
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, minHeight: 128, alignment: .topLeading)
        .designSurface(.contentGrouped(cornerRadius: DesignRadiusTokens.md))
    }
}
#endif
