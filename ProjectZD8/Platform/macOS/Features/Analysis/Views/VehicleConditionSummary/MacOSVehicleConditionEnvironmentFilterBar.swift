#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 車両コンディション・性能総括画面の環境条件フィルタバーです。
///
/// Control Layer のセグメントピッカー（`すべて` / `ドライ・穏やか` / `雨天・強風含む`）と、
/// 1〜2 行の環境要約テキストのみを表示します（雨風の詳細グラフは配置しません）。
struct MacOSVehicleConditionEnvironmentFilterBar: View {
    /// 環境フィルタの選択肢と 1〜2 行サマリー記述子です。
    let summary: VehicleConditionEnvironmentSummary
    /// 環境フィルタ変更時に呼び出すコールバックです。
    let onSelectFilter: (EnvironmentConditionFilter) -> Void
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// セグメントピッカーと 1〜2 行の環境要約テキストを描画します。
    ///
    /// 責務: 走行環境条件の切替操作と件数・気象数値サマリーを明瞭な階層で表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(alignment: .center, spacing: DesignSpacingTokens.md) {
                Label("analysis.condition.environment.filter_label", systemImage: "cloud.sun")
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)

                Spacer(minLength: DesignSpacingTokens.sm)

                Picker("analysis.condition.environment.filter_label", selection: filterSelection) {
                    ForEach(summary.filterOptions, id: \.self) { option in
                        Text(LocalizedStringKey(option.localizationKey)).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: MacOSVehicleConditionSummaryMetrics.filterPickerMaxWidth)
                .designSurface(.controlGlass(cornerRadius: DesignRadiusTokens.button))
                .accessibilityIdentifier("macos-vehicle-condition-environment-picker")
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: summary.headline.resolve(locale: locale))
                    .designNumericFont(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = summary.detail {
                    Text(verbatim: detail.resolve(locale: locale))
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSVehicleConditionSummaryMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-vehicle-condition-environment-filter")
    }

    /// 選択変更を型付きコールバックへ橋渡しする Binding です。
    private var filterSelection: Binding<EnvironmentConditionFilter> {
        Binding(
            get: { summary.selectedFilter },
            set: { newValue in
                guard newValue != summary.selectedFilter else { return }
                onSelectFilter(newValue)
            }
        )
    }
}
#endif
