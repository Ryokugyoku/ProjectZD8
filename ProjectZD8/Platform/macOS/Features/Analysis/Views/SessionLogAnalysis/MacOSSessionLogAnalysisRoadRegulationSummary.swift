#if os(macOS)
import SwiftUI

/// macOS の「交通規制との照合」で、種類ごとの通過件数と結果の内訳を 2 列のコンパクトタイルで並べます。
struct MacOSSessionLogAnalysisRoadRegulationSummary: View {
    /// 種類ごとのまとめ（表示順）です。
    let summaries: [SessionRoadRegulationReviewKindSummary]
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// 見出しの下に、種類ごとのタイルを格子に並べます。
    ///
    /// 責務: まとめの見出しと、Inspector 幅に合わせた 2 列の種別サマリータイルを描画します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text("analysis.road_regulation.summary.title")
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
            LazyVGrid(columns: columns, alignment: .leading, spacing: DesignSpacingTokens.sm) {
                ForEach(summaries) { summary in
                    tile(summary)
                }
            }
        }
    }

    /// 同じ幅の 2 列格子定義です。
    private var columns: [GridItem] {
        Array(
            repeating: GridItem(.flexible(), spacing: DesignSpacingTokens.sm, alignment: .top),
            count: MacOSRoadRegulationReviewMetrics.summaryColumns
        )
    }

    /// 1 種類のタイルを作ります。
    ///
    /// 責務: 種類名と通過件数、結果の内訳（無ければ「通過なし」）をグループカードで囲みます。
    /// - Parameter summary: 1 種類のまとめ。
    /// - Returns: タイルの View。
    private func tile(_ summary: SessionRoadRegulationReviewKindSummary) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey(summary.titleKey))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
            HStack(spacing: DesignSpacingTokens.xs) {
                Text("analysis.road_regulation.summary.passed")
                Text(summary.total, format: .number.locale(locale))
                    .designNumericFont(DesignTypographyTokens.caption)
            }
            .font(DesignTypographyTokens.caption)
            .foregroundStyle(DesignColorTokens.textSecondary)

            if summary.counts.isEmpty {
                Text("analysis.road_regulation.summary.none")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            } else {
                ForEach(summary.counts) { count in
                    countLine(count)
                }
            }
        }
        .padding(DesignSpacingTokens.sm)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .designSurface(.contentGrouped(cornerRadius: DesignRadiusTokens.md))
        .accessibilityElement(children: .combine)
    }

    /// 結果 1 つの「色見本 + ラベル + 件数」を作ります。
    ///
    /// 責務: 結果の色の丸、結果のラベル、等幅数字の件数を横に並べます。
    /// - Parameter count: 結果ごとの件数。
    /// - Returns: 1 行の View。
    private func countLine(_ count: SessionRoadRegulationReviewCount) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Circle()
                .fill(count.category.color)
                .frame(
                    width: MacOSRoadRegulationReviewMetrics.swatchSize,
                    height: MacOSRoadRegulationReviewMetrics.swatchSize
                )
                .accessibilityHidden(true)
            Text(LocalizedStringKey(count.labelKey))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Text(count.count, format: .number.locale(locale))
                .designNumericFont(DesignTypographyTokens.caption)
        }
        .font(DesignTypographyTokens.caption)
        .foregroundStyle(DesignColorTokens.textPrimary)
    }
}
#endif
