#if os(macOS)
import SwiftUI
import ZD8Domain

/// カテゴリフィルタチップで分類を選び、選んだ分類の詳細 PID 一覧を表示する区画です。
struct MacOSLiveTelemetryPanelCategoryWorkspace: View {
    /// サンプルの振り分け結果です。
    let groups: LiveTelemetrySampleGroups
    /// 一覧を表示する分類です。表示できる分類へ補正済みの値を受け取ります。
    let selectedCategory: OBDPIDCategory
    /// PID 説明を表示中の PID です。表示していなければ `nil` です。
    let helpSampleID: OBDPIDSample.ID?
    /// 分類の選択を通知するクロージャです。
    let onSelectCategory: (OBDPIDCategory) -> Void
    /// PID 説明の表示要求を通知するクロージャです。
    let onHelpRequested: (OBDPIDSample) -> Void
    /// PID 説明を閉じたことを通知するクロージャです。
    let onHelpDismissed: (OBDPIDSample) -> Void

    /// 見出し、横に並ぶカテゴリフィルタチップ、選択分類の詳細 PID グリッドを描画します。
    ///
    /// 責務: 分類の選択操作と選択分類のサンプル一覧をグループ化詳細コンテナへ配置します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: DesignSpacingTokens.lg) {
                    sectionHeader
                    Spacer(minLength: DesignSpacingTokens.md)
                    categoryChipBar
                }
                VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
                    sectionHeader
                    categoryChipBar
                }
            }
            LazyVGrid(columns: columns, spacing: DesignSpacingTokens.md) {
                ForEach(groups.samples(in: selectedCategory)) { sample in
                    MacOSLiveTelemetryPanelSampleCard(
                        sample: sample,
                        isVehicleSpecific: LiveTelemetrySampleGroups.isVehicleSpecific(sample),
                        isShowingHelp: helpSampleID == sample.id,
                        onHelpRequested: { onHelpRequested(sample) },
                        onHelpDismissed: { onHelpDismissed(sample) }
                    )
                }
            }
            .padding(DesignSpacingTokens.lg)
            .designSurface(.contentGrouped(cornerRadius: DesignRadiusTokens.lg))
        }
    }

    /// 詳細 PID モニター区画の見出しです。
    private var sectionHeader: some View {
        MacOSLiveTelemetryPanelSectionHeader(
            titleKey: "telemetry.section.details",
            symbol: "square.grid.2x2"
        )
    }

    /// 横スクロール可能なカテゴリフィルタチップバーです。
    private var categoryChipBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DesignSpacingTokens.sm) {
                ForEach(groups.availableCategories, id: \.self) { category in
                    MacOSLiveTelemetryPanelCategoryButton(
                        category: category,
                        representative: groups.representativeSample(in: category),
                        isSelected: category == selectedCategory,
                        onSelect: { onSelectCategory(category) }
                    )
                }
            }
        }
    }

    /// 小型カードをウインドウ幅に合わせて並べる列です。
    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: 220), spacing: DesignSpacingTokens.md)]
    }
}
#endif
