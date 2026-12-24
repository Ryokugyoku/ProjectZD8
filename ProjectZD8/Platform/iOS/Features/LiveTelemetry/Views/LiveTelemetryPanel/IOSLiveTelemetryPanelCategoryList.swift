#if os(iOS)
import SwiftUI

/// 全応答値へ分類単位で到達できる `.insetGrouped` 風の詳細一覧です。各分類は詳細画面へ遷移します。
struct IOSLiveTelemetryPanelCategoryList: View {
    /// 分類と代表値の計算に使うサンプルのまとまりです。
    let groups: LiveTelemetrySampleGroups
    /// 実験的（`.experimental`）PID の暫定生値と HEX バイト列を表示するかどうかです。
    let showsExperimentalPIDs: Bool

    /// 5系統詳細一覧を生成します。
    ///
    /// 責務: 振り分け済みサンプル群と実験 PID 表示設定を保持します。
    init(groups: LiveTelemetrySampleGroups, showsExperimentalPIDs: Bool = false) {
        self.groups = groups
        self.showsExperimentalPIDs = showsExperimentalPIDs
    }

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
                            samples: groups.samples(in: category),
                            showsExperimentalPIDs: showsExperimentalPIDs
                        )
                    } label: {
                        IOSLiveTelemetryPanelCategoryCard(
                            category: category,
                            count: groups.samples(in: category).count,
                            representative: groups.representativeSample(in: category),
                            showsExperimentalPIDs: showsExperimentalPIDs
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
