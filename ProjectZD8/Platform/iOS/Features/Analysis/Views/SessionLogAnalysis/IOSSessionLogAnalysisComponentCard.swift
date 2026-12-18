#if os(iOS)
import SwiftUI

/// iPhone のセッション解析で取得できた PID を部品・系統別に示すカードです。
struct IOSSessionLogAnalysisComponentCard: View {
    /// 部品・系統別の観察結果です。
    let insights: [SessionComponentInsight]
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale

    /// 部品・系統別の観察結果または空の案内を表示します。
    ///
    /// 責務: 部品・系統別の観察結果を、見出し・PID 名・説明・統計の一覧へ変換します。
    var body: some View {
        let formatter = SessionLogAnalysisTextFormatter(locale: locale)
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            Text("analysis.components.title")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Text("analysis.components.subtitle")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if insights.isEmpty {
                Text("analysis.components.empty")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            } else {
                ForEach(Array(insights.enumerated()), id: \.element.id) { index, insight in
                    if index > 0 {
                        Divider()
                    }
                    row(insight, formatter: formatter)
                }
            }
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard)
    }

    /// 1 件の部品・系統の観察結果を表示します。
    ///
    /// 責務: 1 件の観察結果を見出し・PID 名・型式・説明・統計の縦並びへ変換します。
    /// - Parameters:
    ///   - insight: 表示する観察結果。
    ///   - formatter: ロケール適用済みの文字列整形器。
    /// - Returns: 部品カード内の 1 行。
    private func row(_ insight: SessionComponentInsight, formatter: SessionLogAnalysisTextFormatter) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Label {
                Text(LocalizedStringKey(formatter.componentTitleKey(insight.component)))
            } icon: {
                Image(systemName: formatter.componentSymbol(insight.component))
                    .foregroundStyle(DesignColorTokens.accentCyan)
            }
            .font(DesignTypographyTokens.subheadline.weight(.semibold))
            .foregroundStyle(DesignColorTokens.textPrimary)
            HStack(spacing: DesignSpacingTokens.sm) {
                Text(verbatim: formatter.seriesName(insight.series))
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                if let modelCode = insight.series.vehicleModelCode {
                    VehicleModelBadge(modelCode: modelCode)
                        .scaleEffect(0.68)
                        .frame(width: 26, height: 26)
                }
            }
            Text(LocalizedStringKey(formatter.componentDescriptionKey(insight.component)))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: formatter.statisticsText(insight.series))
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .padding(.vertical, DesignSpacingTokens.xs)
    }
}
#endif
