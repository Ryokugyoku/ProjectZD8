#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone 全体解析ハブの共通期間・天候・気象補正フィルタおよび WeatherKit 環境要約カードです。
struct IOSAnalysisHubFilterCard: View {
    /// フィルタ表示状態です。
    let filterState: AnalysisHubPresentation.FilterState
    /// ワークスペース操作の送出クロージャです。
    let send: (AnalysisWorkspaceAction) -> Void

    /// 期間ピッカー・天候チップ・気象補正トグル・環境集計行を描画します。
    ///
    /// 責務: 6 系統共通フィルタの操作と一致セッション数・天候サマリーを表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSAnalysisMetrics.cardSpacing) {
            periodSection
            weatherChipsRow
            weatherCorrectionToggle
            environmentSummaryRow
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IOSAnalysisMetrics.cardPadding)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-analysis-hub-filter-card")
    }

    /// 期間フィルタのセグメントピッカーです。
    private var periodSection: some View {
        Picker("analysis.hub.filter.period_label", selection: periodBinding) {
            ForEach(filterState.periodOptions) { option in
                Text(LocalizedStringKey(option.titleKey)).tag(option.value)
            }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .tint(DesignColorTokens.accentCyan)
    }

    /// 横スクロール対応の天候フィルタチップ列です。
    private var weatherChipsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DesignSpacingTokens.xs) {
                ForEach(filterState.weatherOptions) { option in
                    weatherChip(option)
                }
            }
        }
    }

    /// 1 件の天候フィルタ選択チップを構築します。
    ///
    /// 責務: 選択中状態をアクセントカラーで強調し、タップで天候フィルタを変更します。
    private func weatherChip(_ option: AnalysisHubPresentation.WeatherOption) -> some View {
        Button {
            send(.weatherFilterChanged(option.value))
        } label: {
            Text(LocalizedStringKey(option.titleKey))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(option.isSelected ? Color.white : DesignColorTokens.textPrimary)
                .padding(.horizontal, DesignSpacingTokens.md)
                .padding(.vertical, DesignSpacingTokens.xs)
                .background(
                    option.isSelected ? DesignColorTokens.accentCyan : DesignColorTokens.backgroundGrouped,
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
    }

    /// LTFT 湿り空気密度による気象補正の有効・無効トグルです。
    private var weatherCorrectionToggle: some View {
        Toggle(isOn: weatherCorrectionBinding) {
            Text("analysis.hub.filter.weather_correction")
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textPrimary)
        }
        .tint(DesignColorTokens.accentCyan)
    }

    /// 一致セッション数および WeatherKit 環境集計要約行です。
    private var environmentSummaryRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text("analysis.hub.filter.matched_sessions")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Text(verbatim: "\(filterState.filteredSessionCount) / \(filterState.totalVehicleSessionCount)")
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
            if let symbol = filterState.dominantConditionSymbolName {
                Image(systemName: symbol)
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .accessibilityHidden(true)
            }
            if let temp = filterState.averageTemperatureText {
                Text(verbatim: temp)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            if let wind = filterState.maxWindSpeedText {
                Text(verbatim: wind)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
    }

    /// 期間フィルタ選択バインディングです。
    private var periodBinding: Binding<AnalysisPeriodFilter> {
        Binding(
            get: { filterState.selectedPeriod },
            set: { newValue in
                if newValue != filterState.selectedPeriod {
                    send(.periodFilterChanged(newValue))
                }
            }
        )
    }

    /// 気象補正トグル用バインディングです。
    private var weatherCorrectionBinding: Binding<Bool> {
        Binding(
            get: { filterState.isWeatherCorrectionEnabled },
            set: { newValue in
                if newValue != filterState.isWeatherCorrectionEnabled {
                    send(.weatherCorrectionToggled(newValue))
                }
            }
        )
    }
}
#endif
