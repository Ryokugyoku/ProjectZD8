#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 全体解析ハブ上部の車両識別ヘッダー・共通期間/天候フィルタ・気象補正トグルカードです。
struct MacOSAnalysisHubHeaderCard: View {
    /// ハブ画面の純粋表示データです。
    let presentation: AnalysisHubPresentation
    /// 車両切替時のコールバックです。
    let onSelectVehicle: (VehicleID?) -> Void
    /// 期間フィルタ変更時のコールバックです。
    let onChangePeriod: (AnalysisPeriodFilter) -> Void
    /// 天候フィルタ変更時のコールバックです。
    let onChangeWeather: (AnalysisWeatherFilter) -> Void
    /// LTFT 気象補正トグル変更時のコールバックです。
    let onToggleWeatherCorrection: (Bool) -> Void
    /// 手動リフレッシュ要求時のコールバックです。
    let onRefresh: () -> Void

    /// 車両情報行・フィルタ操作群・天候環境サマリーを描画します。
    ///
    /// 責務: 選択車両（未入力エンジン型式は非表示）とハブ/詳細共通フィルタ操作を提供します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            vehicleTitleRow
            Divider().overlay(DesignColorTokens.separatorSubtle)
            filterControlsRow
            environmentSummaryRow
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-analysis-hub-header")
    }

    /// 選択車両名称・任意エンジン型式チップ・更新ボタンを並べる最上段行です。
    private var vehicleTitleRow: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.md) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                HStack(spacing: DesignSpacingTokens.sm) {
                    Text(verbatim: resolvedVehicleTitle)
                        .font(DesignTypographyTokens.screenTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    if let engineModel = presentation.engineModelDisplay {
                        Text(verbatim: engineModel)
                            .font(DesignTypographyTokens.caption.weight(.semibold))
                            .foregroundStyle(DesignColorTokens.accentCyan)
                            .padding(.horizontal, DesignSpacingTokens.sm)
                            .padding(.vertical, 2)
                            .background(DesignColorTokens.accentCyan.opacity(0.14), in: Capsule())
                            .accessibilityIdentifier("macos-analysis-hub-engine-model")
                    }
                }
                if let vehicleID = presentation.selectedVehicleID {
                    Text(verbatim: vehicleID.rawValue.uuidString)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(DesignColorTokens.textTertiary)
                        .accessibilityIdentifier("macos-analysis-hub-vehicle-id")
                }
            }

            Spacer(minLength: DesignSpacingTokens.sm)

            HStack(spacing: DesignSpacingTokens.sm) {
                if presentation.vehicleOptions.count > 1 {
                    vehicleSelectorMenu
                }
                refreshControl
            }
        }
    }

    /// 複数車両がある場合に表示する車両切替メニューです。
    private var vehicleSelectorMenu: some View {
        Menu {
            ForEach(presentation.vehicleOptions) { option in
                Button {
                    onSelectVehicle(option.id)
                } label: {
                    if option.isSelected {
                        Label(option.name, systemImage: "checkmark")
                    } else {
                        Text(verbatim: option.name)
                    }
                }
            }
        } label: {
            Label(LocalizedStringKey("analysis.hub.action.switch_vehicle"), systemImage: "car.2")
        }
        .controlSize(.small)
        .accessibilityIdentifier("macos-analysis-hub-vehicle-menu")
    }

    /// バックグラウンド再読込中インジケーターまたは手動更新ボタンです。
    @ViewBuilder
    private var refreshControl: some View {
        if presentation.isRefreshing {
            HStack(spacing: DesignSpacingTokens.xs) {
                ProgressView()
                    .controlSize(.small)
                Text(LocalizedStringKey("analysis.hub.status.refreshing"))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        } else {
            Button(action: onRefresh) {
                Label(LocalizedStringKey("analysis.hub.action.refresh"), systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(DesignColorTokens.accentCyan)
            .disabled(presentation.isLoading)
            .accessibilityIdentifier("macos-analysis-hub-refresh-button")
        }
    }

    /// 期間セグメントピッカー・天候メニュー・気象補正トグルを並べる操作段です。
    private var filterControlsRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DesignSpacingTokens.md) {
                periodPicker
                Spacer(minLength: DesignSpacingTokens.sm)
                weatherPicker
                weatherCorrectionToggle
            }
            VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
                periodPicker
                HStack(spacing: DesignSpacingTokens.md) {
                    weatherPicker
                    Spacer(minLength: 0)
                    weatherCorrectionToggle
                }
            }
        }
    }

    /// 共通集計期間フィルタのセグメントピッカーです。
    private var periodPicker: some View {
        Picker(LocalizedStringKey("analysis.hub.filter.period"), selection: periodBinding) {
            ForEach(presentation.filterState.periodOptions) { option in
                Text(LocalizedStringKey(option.titleKey)).tag(option.value)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(maxWidth: 420)
        .designSurface(.controlGlass(cornerRadius: DesignRadiusTokens.button))
        .accessibilityIdentifier("macos-analysis-hub-period-picker")
    }

    /// 共通 WeatherKit 天候フィルタのメニューピッカーです。
    private var weatherPicker: some View {
        Picker(selection: weatherBinding) {
            ForEach(presentation.filterState.weatherOptions) { option in
                Text(LocalizedStringKey(option.titleKey)).tag(option.value)
            }
        } label: {
            Label(LocalizedStringKey("analysis.hub.filter.weather"), systemImage: "cloud.sun")
        }
        .pickerStyle(.menu)
        .frame(maxWidth: 240)
        .accessibilityIdentifier("macos-analysis-hub-weather-picker")
    }

    /// 湿り空気密度による LTFT 気象補正のオン／オフ切替トグルです。
    private var weatherCorrectionToggle: some View {
        Toggle(isOn: weatherCorrectionBinding) {
            Text(LocalizedStringKey("analysis.hub.filter.weather_correction"))
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textPrimary)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .tint(DesignColorTokens.accentCyan)
        .accessibilityIdentifier("macos-analysis-hub-weather-correction-toggle")
    }

    /// フィルタ一致件数および WeatherKit 環境集計バッジ行です。
    private var environmentSummaryRow: some View {
        let filter = presentation.filterState
        return HStack(spacing: DesignSpacingTokens.md) {
            HStack(spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey("analysis.hub.filter.matched_sessions"))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Text(verbatim: "\(filter.filteredSessionCount) / \(filter.totalVehicleSessionCount)")
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
            }
            if filter.weatherMatchedSessionCount > 0 {
                environmentMetricChips(filter: filter)
            }
            Spacer(minLength: 0)
        }
    }

    /// 外気温・風速・天気アイコンを表示する補助チップ群です。
    ///
    /// 責務: 取得済みの気象環境集計を等幅数字で控えめに補足表示します。
    private func environmentMetricChips(filter: AnalysisHubPresentation.FilterState) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            if let symbol = filter.dominantConditionSymbolName {
                Image(systemName: symbol)
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .accessibilityHidden(true)
            }
            if let avgTemp = filter.averageTemperatureText {
                Text(verbatim: avgTemp)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            if let maxWind = filter.maxWindSpeedText {
                Text(verbatim: maxWind)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
    }

    /// 空でない表示用車両タイトル文字列です。
    private var resolvedVehicleTitle: String {
        let trimmed = presentation.vehicleName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return presentation.selectedVehicleID?.rawValue.uuidString ?? ""
    }

    /// 期間フィルタ選択のバインディングです。
    private var periodBinding: Binding<AnalysisPeriodFilter> {
        Binding(
            get: { presentation.filterState.selectedPeriod },
            set: { newValue in
                guard newValue != presentation.filterState.selectedPeriod else { return }
                onChangePeriod(newValue)
            }
        )
    }

    /// 天候フィルタ選択のバインディングです。
    private var weatherBinding: Binding<AnalysisWeatherFilter> {
        Binding(
            get: { presentation.filterState.selectedWeather },
            set: { newValue in
                guard newValue != presentation.filterState.selectedWeather else { return }
                onChangeWeather(newValue)
            }
        )
    }

    /// 気象補正トグルのバインディングです。
    private var weatherCorrectionBinding: Binding<Bool> {
        Binding(
            get: { presentation.filterState.isWeatherCorrectionEnabled },
            set: { newValue in
                guard newValue != presentation.filterState.isWeatherCorrectionEnabled else { return }
                onToggleWeatherCorrection(newValue)
            }
        )
    }
}
#endif
