#if os(iOS)
import SwiftUI

/// 走行解析の期間・天候フィルタサマリーおよび WeatherKit 8 項目活用チップカードです。
struct IOSDrivingAnalysisWeatherCard: View {
    /// チップ 1 項目分の表示モデルです。
    private struct WeatherChip: Identifiable {
        /// 一意識別子です。
        let id: String
        /// SF Symbols 名です。
        let symbol: String
        /// 項目ラベルのローカライズキーです。
        let titleKey: String
        /// 表示値文字列です。
        let valueText: String
    }

    /// 走行・ドライビング詳細表示モデルです。
    let presentation: DrivingAnalysisPresentation

    /// 対象走行統計と WeatherKit 気象集約チップ一覧を描画します。
    ///
    /// 責務: 適用中の期間・天候条件・セッション総数・気象 8 指標を分かりやすく整理して表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            summaryRow
            Divider().overlay(DesignColorTokens.separatorSubtle)
            chipsGrid
        }
        .padding(IOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-driving-weather-card")
    }

    /// 見出し・適用フィルタバッジ・最頻天気シンボルのヘッダー行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Image(systemName: weatherContext.dominantConditionSymbolName ?? "cloud.sun.fill")
                .foregroundStyle(DesignColorTokens.accentCyan)
                .accessibilityHidden(true)
            Text(LocalizedStringKey("analysis.driving.weather_context.title"))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
            DesignStatusCapsuleBadge(
                titleKey: weatherContext.appliedPeriodKey,
                foregroundColor: DesignColorTokens.accentCyan,
                backgroundColor: DesignColorTokens.accentCyan.opacity(0.14)
            )
            DesignStatusCapsuleBadge(
                titleKey: weatherContext.appliedWeatherFilterKey,
                foregroundColor: DesignColorTokens.textSecondary,
                backgroundColor: DesignColorTokens.backgroundGrouped
            )
        }
    }

    /// 対象セッション件数・総走行距離・総走行時間のサマリー行です。
    private var summaryRow: some View {
        LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())],
            spacing: IOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.summary.sessions",
                valueText: "\(presentation.sessionCount)"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.summary.distance",
                valueText: presentation.totalDistanceText
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.summary.duration",
                valueText: presentation.totalDurationText
            )
        }
    }

    /// WeatherKit 8 項目活用チップのグリッドです。
    private var chipsGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 145), spacing: DesignSpacingTokens.xs)],
            alignment: .leading,
            spacing: DesignSpacingTokens.xs
        ) {
            ForEach(weatherChips) { chip in
                chipView(chip)
            }
        }
    }

    /// 1 気象指標チップを描画します。
    ///
    /// 責務: アイコン・項目キー・等幅数値テキストをコンパクトな角丸ピルにまとめます。
    private func chipView(_ chip: WeatherChip) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Image(systemName: chip.symbol)
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.accentCyan)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(LocalizedStringKey(chip.titleKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineLimit(1)
                Text(verbatim: chip.valueText)
                    .designNumericFont(DesignTypographyTokens.footnote.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DesignSpacingTokens.sm)
        .padding(.vertical, DesignSpacingTokens.xs)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
        .accessibilityElement(children: .combine)
    }

    /// プレゼンテーションから抽出した気象コンテキストです。
    private var weatherContext: DrivingAnalysisPresentation.WeatherContextSummary {
        presentation.weatherContext
    }

    /// WeatherKit 8 項目対応の表示チップ一覧を構築します。
    private var weatherChips: [WeatherChip] {
        [
            WeatherChip(
                id: "matched",
                symbol: "checkmark.circle",
                titleKey: "analysis.driving.weather_context.matched_sessions",
                valueText: "\(weatherContext.matchedSessionCount)"
            ),
            WeatherChip(
                id: "snapshots",
                symbol: "square.stack.3d.up",
                titleKey: "analysis.driving.weather_context.snapshots",
                valueText: "\(weatherContext.totalSnapshotCount)"
            ),
            WeatherChip(
                id: "temp",
                symbol: "thermometer.medium",
                titleKey: "analysis.weather_metric.temperatureCelsius",
                valueText: weatherContext.averageTemperatureText ?? "--"
            ),
            WeatherChip(
                id: "humidity",
                symbol: "humidity",
                titleKey: "analysis.weather_metric.humidityRatio",
                valueText: weatherContext.averageHumidityText ?? "--"
            ),
            WeatherChip(
                id: "pressure",
                symbol: "barometer",
                titleKey: "analysis.weather_metric.pressureHectopascals",
                valueText: weatherContext.averagePressureText ?? "--"
            ),
            WeatherChip(
                id: "wind",
                symbol: "wind",
                titleKey: "analysis.weather_metric.windSpeedMetersPerSecond",
                valueText: weatherContext.maxWindSpeedText ?? "--"
            ),
            WeatherChip(
                id: "precip",
                symbol: "cloud.rain",
                titleKey: "analysis.weather_metric.precipitationIntensityMillimetersPerHour",
                valueText: weatherContext.maxPrecipitationText ?? "--"
            ),
            WeatherChip(
                id: "precip_sessions",
                symbol: "umbrella",
                titleKey: "analysis.driving.weather_context.precip_sessions",
                valueText: "\(weatherContext.precipitationSessionCount)"
            )
        ]
    }
}
#endif
