#if os(iOS)
import SwiftUI

/// 全応答値へ分類単位で到達できる `.insetGrouped` 風の詳細一覧です。各分類は詳細画面へ遷移します。
struct IOSLiveTelemetryPanelCategoryList: View {
    /// 分類と代表値の計算に使うサンプルのまとまりです。
    let groups: LiveTelemetrySampleGroups

    /// 応答のある分類を 1pt 区切り線付きのグループ化カードコンテナに並べます。
    ///
    /// 責務: 応答のある分類ごとに、詳細画面への `NavigationLink` 行を `.contentCard` コンテナへ配置します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSLiveTelemetryPanelMetrics.sectionContentSpacing) {
            IOSLiveTelemetryPanelSectionHeader(titleKey: "telemetry.section.details", symbol: "list.bullet.rectangle")
            VStack(spacing: 0) {
                ForEach(Array(groups.availableCategories.enumerated()), id: \.element) { index, category in
                    if index > 0 {
                        Rectangle()
                            .fill(DesignColorTokens.separator)
                            .frame(height: 1)
                            .padding(.leading, IOSLiveTelemetryPanelMetrics.categoryDividerLeadingInset)
                    }
                    NavigationLink {
                        IOSLiveTelemetryPanelCategoryDetail(
                            category: category,
                            samples: groups.samples(in: category)
                        )
                    } label: {
                        IOSLiveTelemetryPanelCategoryCard(
                            category: category,
                            count: groups.samples(in: category).count,
                            representative: groups.representativeSample(in: category)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .designSurface(.contentCard(cornerRadius: IOSLiveTelemetryPanelMetrics.groupedContainerCornerRadius))
        }
    }
}
#endif
