#if os(macOS)
import SwiftUI

/// 共通期間・天候フィルタと WeatherKit 8 項目活用チップを表示する気象コンテキストサマリーカードです。
struct MacOSDrivingAnalysisWeatherSummaryCard: View {
    /// 気象コンテキスト表示モデルです。
    let summary: DrivingAnalysisPresentation.WeatherContextSummary

    /// 気象コンテキストカードを描画します。
    ///
    /// 責務: 適用中の期間・天候条件・一致セッション件数および WeatherKit 環境集計チップ群を表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            weatherChipsGrid
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-driving-weather-card")
    }

    /// 見出し・適用期間/天候フィルタバッジ・最頻天気アイコンのヘッダー行です。
    private var headerRow: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey("analysis.driving.weather.card_title"))
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                HStack(spacing: DesignSpacingTokens.xs) {
                    DesignStatusCapsuleBadge(
                        titleKey: summary.appliedPeriodKey,
                        systemImage: "calendar",
                        foregroundColor: DesignColorTokens.accentCyan,
                        backgroundColor: DesignColorTokens.accentCyan.opacity(0.14)
                    )
                    DesignStatusCapsuleBadge(
                        titleKey: summary.appliedWeatherFilterKey,
                        systemImage: summary.dominantConditionSymbolName ?? "cloud.sun",
                        foregroundColor: DesignColorTokens.textPrimary,
                        backgroundColor: DesignColorTokens.backgroundGrouped
                    )
                }
            }
            Spacer(minLength: DesignSpacingTokens.sm)
            HStack(spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey("analysis.driving.weather.matched_sessions_label"))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Text(verbatim: "\(summary.matchedSessionCount) · \(summary.totalSnapshotCount)")
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
            }
        }
    }

    /// WeatherKit 活用項目の定量チップグリッドです。
    private var weatherChipsGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 150), spacing: MacOSAnalysisMetrics.gridSpacing)],
            spacing: MacOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.weather_metric.temperatureCelsius",
                valueText: summary.averageTemperatureText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.weather_metric.humidityRatio",
                valueText: summary.averageHumidityText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.weather_metric.pressureHectopascals",
                valueText: summary.averagePressureText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.weather_metric.windSpeedMetersPerSecond",
                valueText: summary.maxWindSpeedText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.weather_metric.precipitationIntensityMillimetersPerHour",
                valueText: summary.maxPrecipitationText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.weather.precipitation_sessions",
                valueText: "\(summary.precipitationSessionCount)"
            )
            weatherMetaChip(
                titleKey: "analysis.weather_metric.conditionCode",
                valueKey: summary.appliedWeatherFilterKey,
                symbolName: summary.dominantConditionSymbolName ?? "cloud"
            )
            weatherMetaChip(
                titleKey: "analysis.weather_metric.windDirectionDegrees",
                valueKey: "analysis.driving.weather.wind_aero_applied",
                symbolName: "wind"
            )
        }
    }

    /// 天気状態・風向等の定性メタチップを生成します。
    ///
    /// 責務: 天候メタ情報を WeatherKit シンボル付きで視覚化します。
    private func weatherMetaChip(titleKey: String, valueKey: String, symbolName: String) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.xs) {
                Image(systemName: symbolName)
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .accessibilityHidden(true)
                Text(LocalizedStringKey(titleKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Text(LocalizedStringKey(valueKey))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
        .accessibilityElement(children: .combine)
    }
}
#endif
