#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone の車両コンディション・性能総括画面に配置する環境条件フィルタ（Liquid Glass）＋ 1〜2 行環境要約カードです。
struct IOSVehicleConditionEnvironmentFilterBar: View {
    /// 選択中フィルタと 1〜2 行環境要約です。
    let environmentSummary: VehicleConditionEnvironmentSummary
    /// 環境フィルタ変更時に呼び出すアクションです。
    let onSelectFilter: (EnvironmentConditionFilter) -> Void
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale

    /// Control Layer のセグメントピッカーと Content Layer の 1〜2 行要約テキストを描画します。
    ///
    /// 責務: 雨風の詳細グラフは置かず、条件切替操作と件数・気象数値の 1〜2 行要約だけを明瞭に表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSVehicleConditionSummaryMetrics.cardSpacing) {
            filterPicker
            summaryLines
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-vehicle-condition-environment-filter")
    }

    /// Liquid Glass を適用した環境条件セグメントピッカーです（Control Layer）。
    private var filterPicker: some View {
        Picker("analysis.condition.environment.filter_label", selection: filterSelection) {
            ForEach(environmentSummary.filterOptions, id: \.self) { option in
                Text(LocalizedStringKey(option.localizationKey)).tag(option)
            }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .tint(DesignColorTokens.accentCyan)
        .designSurface(.controlGlass(cornerRadius: DesignRadiusTokens.capsule, isInteractive: true))
    }

    /// 1〜2 行に制限した気象環境サマリーテキストです（Content Layer）。
    private var summaryLines: some View {
        VStack(alignment: .leading, spacing: IOSVehicleConditionSummaryMetrics.rowSpacing) {
            Text(verbatim: environmentSummary.headline.resolve(locale: locale))
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .lineLimit(2)
            if let detail = environmentSummary.detail {
                Text(verbatim: detail.resolve(locale: locale))
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard)
    }

    /// 外部アクションへ橋渡しするフィルタ選択バインディングです。
    private var filterSelection: Binding<EnvironmentConditionFilter> {
        Binding(
            get: { environmentSummary.selectedFilter },
            set: { newValue in
                if newValue != environmentSummary.selectedFilter {
                    onSelectFilter(newValue)
                }
            }
        )
    }
}
#endif
