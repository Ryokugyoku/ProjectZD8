#if os(iOS)
import SwiftUI

/// iPhone の解析の「交通規制との照合」で、規制の種類ごとの通過の件数と結果の内訳を 2 列のタイルで並べます。
struct IOSSessionLogAnalysisRoadRegulationSummary: View {
    /// 種類ごとのまとめ（表示順）です。
    let summaries: [SessionRoadRegulationReviewKindSummary]
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale

    /// 見出しとタイルの格子を描画します。
    ///
    /// 責務: 「まとめ」の見出しの下に、種類ごとのタイルを決まった列の数で並べます。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSRoadRegulationReviewMetrics.summaryTileSpacing) {
            Text("analysis.road_regulation.summary.title")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            LazyVGrid(
                columns: columns,
                alignment: .leading,
                spacing: IOSRoadRegulationReviewMetrics.summaryTileSpacing
            ) {
                ForEach(summaries) { summary in
                    tile(summary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 同じ幅の列を決まった数だけ並べる格子の列です。
    private var columns: [GridItem] {
        let item = GridItem(
            .flexible(),
            spacing: IOSRoadRegulationReviewMetrics.summaryTileSpacing,
            alignment: .top
        )
        return Array(repeating: item, count: IOSRoadRegulationReviewMetrics.summaryColumns)
    }

    /// 1 種類のタイルを作ります。
    ///
    /// 責務: 種類名と通過の件数（0 件は「通過なし」）を置き、件数が 1 以上の結果だけを色見本・ラベル・件数で並べます。
    /// - Parameter summary: 1 種類のまとめ。
    /// - Returns: タイルの View。
    private func tile(_ summary: SessionRoadRegulationReviewKindSummary) -> some View {
        let tileShape = DesignRadiusTokens.shape(IOSRoadRegulationReviewMetrics.summaryTileCornerRadius)
        return VStack(alignment: .leading, spacing: IOSRoadRegulationReviewMetrics.summaryTileSpacing) {
            Text(LocalizedStringKey(summary.titleKey))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
            passedLine(total: summary.total)
            ForEach(summary.counts) { count in
                countLine(count)
            }
        }
        .padding(IOSRoadRegulationReviewMetrics.summaryTilePadding)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(DesignColorTokens.backgroundSecondary, in: tileShape)
        .overlay {
            tileShape.strokeBorder(DesignColorTokens.separatorSubtle, lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }

    /// 通過の件数の行を作ります。
    ///
    /// 責務: 件数が 0 なら「通過なし」、1 以上なら「通過」と件数を描きます。
    /// - Parameter total: その種類の通過の件数。
    /// - Returns: 件数の行の View。
    @ViewBuilder
    private func passedLine(total: Int) -> some View {
        if total == 0 {
            Text("analysis.road_regulation.summary.none")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
        } else {
            HStack(spacing: IOSRoadRegulationReviewMetrics.rowSpacing) {
                Text("analysis.road_regulation.summary.passed")
                    .font(DesignTypographyTokens.caption)
                Text(total.formatted(.number.locale(locale)))
                    .designNumericFont(DesignTypographyTokens.caption)
            }
            .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }

    /// 1 つの結果の件数の行を作ります。
    ///
    /// 責務: 結果の色見本・ラベル・等幅件数を横に並べます。
    /// - Parameter count: 結果ごとの件数。
    /// - Returns: 件数の行の View。
    private func countLine(_ count: SessionRoadRegulationReviewCount) -> some View {
        HStack(spacing: IOSRoadRegulationReviewMetrics.rowSpacing) {
            Circle()
                .fill(count.category.color)
                .frame(width: IOSRoadRegulationReviewMetrics.swatchSize, height: IOSRoadRegulationReviewMetrics.swatchSize)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(count.labelKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Text(count.count.formatted(.number.locale(locale)))
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textPrimary)
        }
    }
}
#endif
