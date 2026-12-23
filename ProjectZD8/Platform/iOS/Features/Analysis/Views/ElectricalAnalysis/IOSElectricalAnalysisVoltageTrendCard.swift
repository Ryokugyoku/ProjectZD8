#if os(iOS)
import Charts
import SwiftUI
import ZD8Domain

/// ECU 電圧 `01/42` 3 ライン（始動最低・アイドル平均・走行平均）×外気温帯トレンドカードです。
struct IOSElectricalAnalysisVoltageTrendCard: View {
    /// 3 ライン折れ線グラフ用の平坦化データ点です。
    private struct ChartPoint: Identifiable {
        /// 電圧系列種別です。
        enum Series: String, CaseIterable {
            case startingMinimum
            case idleAverage
            case drivingAverage

            /// ローカライズキーです。
            var titleKey: String {
                switch self {
                case .startingMinimum: "analysis.electrical.voltage.series.starting_min"
                case .idleAverage: "analysis.electrical.voltage.series.idle_avg"
                case .drivingAverage: "analysis.electrical.voltage.series.driving_avg"
                }
            }

            /// グラフ線色です。
            var color: Color {
                switch self {
                case .startingMinimum: DesignColorTokens.warningPeakOrange
                case .idleAverage: DesignColorTokens.connectedGreen
                case .drivingAverage: DesignColorTokens.accentCyan
                }
            }
        }

        /// 一意識別子です。
        let id: String
        /// セッション番号（1 始まり）です。
        let sessionIndex: Int
        /// 電圧系列種別です。
        let series: Series
        /// 電圧値（V）です。
        let voltage: Double
    }

    /// 電圧トレンドセクション表示データです。
    let section: ElectricalAnalysisPresentation.VoltageTrendSection
    /// 算出根拠インスペクターを開くコールバックです。
    let onOpenInspector: () -> Void

    /// 全体統計・3 ライン推移グラフ・外気温帯テーブルを描画します。
    ///
    /// 責務: 始動・アイドル・走行時の電圧変化および外気温帯別の傾向を可視化します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            if section.hasData {
                summaryGrid
                if !chartPoints.isEmpty {
                    voltageLineChart
                    legendRow
                }
                if !section.temperatureBandRows.isEmpty {
                    temperatureBandTable
                }
            } else {
                Text(LocalizedStringKey("analysis.electrical.voltage_trends.no_data"))
                    .font(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
        .padding(IOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-electrical-voltage-card")
    }

    /// タイトル・安定指標バッジ・算出根拠 `ⓘ` ボタンの上段行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey("analysis.electrical.voltage_trends.title"))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
            Text(verbatim: section.formattedStabilityScore)
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.accentCyan)
                .padding(.horizontal, DesignSpacingTokens.sm)
                .padding(.vertical, DesignSpacingTokens.xs)
                .background(DesignColorTokens.accentCyan.opacity(0.14), in: Capsule())
            Button(action: onOpenInspector) {
                Image(systemName: "info.circle")
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .frame(
                        minWidth: IOSAnalysisMetrics.inspectorButtonSize,
                        minHeight: IOSAnalysisMetrics.inspectorButtonSize
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(LocalizedStringKey("analysis.inspector.title")))
        }
    }

    /// 始動・アイドル・走行電圧の統計 3 列グリッドです。
    private var summaryGrid: some View {
        LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())],
            spacing: IOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.electrical.voltage.latest_starting_min",
                valueText: section.latestStartingMinText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.electrical.voltage.overall_idle_avg",
                valueText: section.overallIdleAvgText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.electrical.voltage.overall_driving_avg",
                valueText: section.overallDrivingAvgText ?? "--"
            )
        }
    }

    /// ECU 電圧 3 ライン折れ線・点グラフです。
    private var voltageLineChart: some View {
        Chart(chartPoints) { point in
            LineMark(
                x: .value("Session", point.sessionIndex),
                y: .value("Voltage", point.voltage)
            )
            .foregroundStyle(by: .value("Series", point.series.rawValue))
            .interpolationMethod(.monotone)

            PointMark(
                x: .value("Session", point.sessionIndex),
                y: .value("Voltage", point.voltage)
            )
            .foregroundStyle(by: .value("Series", point.series.rawValue))
        }
        .chartForegroundStyleScale([
            ChartPoint.Series.startingMinimum.rawValue: ChartPoint.Series.startingMinimum.color,
            ChartPoint.Series.idleAverage.rawValue: ChartPoint.Series.idleAverage.color,
            ChartPoint.Series.drivingAverage.rawValue: ChartPoint.Series.drivingAverage.color
        ])
        .chartLegend(.hidden)
        .chartYScale(domain: .automatic(includesZero: false))
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 2]))
                    .foregroundStyle(DesignColorTokens.separatorSubtle)
                AxisValueLabel {
                    if let volts = value.as(Double.self) {
                        Text(verbatim: "\(AnalysisMetricFormatter.fixedDecimal(volts, fractionDigits: 1))V")
                            .designNumericFont(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textTertiary)
                    }
                }
            }
        }
        .frame(height: IOSAnalysisMetrics.chartHeight)
    }

    /// ローカライズ済み 3 ライン凡例行です。
    private var legendRow: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            ForEach(ChartPoint.Series.allCases, id: \.rawValue) { series in
                HStack(spacing: DesignSpacingTokens.xs) {
                    Circle()
                        .fill(series.color)
                        .frame(width: 8, height: 8)
                    Text(LocalizedStringKey(series.titleKey))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
        }
    }

    /// 外気温帯別の始動・充電電圧サマリーテーブルです。
    private var temperatureBandTable: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Divider().overlay(DesignColorTokens.separatorSubtle)
            Text(LocalizedStringKey("analysis.electrical.temperature_band.table_title"))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            ForEach(section.temperatureBandRows) { row in
                temperatureBandRowView(row)
            }
        }
    }

    /// 外気温帯 1 区分分の統計行です。
    ///
    /// 責務: 温度帯名・セッション数・始動最小/平均/最新・走行平均充電電圧を整理します。
    private func temperatureBandRowView(_ row: ElectricalAnalysisPresentation.TemperatureBandRow) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(LocalizedStringKey(row.bandTitleKey))
                    .font(DesignTypographyTokens.footnote.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: 0)
                Text(verbatim: "n = \(row.sessionCount)")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
            }
            HStack(spacing: DesignSpacingTokens.sm) {
                Text(LocalizedStringKey("analysis.electrical.temperature_band.start_min_label"))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Text(verbatim: row.minimumStartingText ?? "--")
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.warningPeakOrange)
                Spacer(minLength: 0)
                Text(LocalizedStringKey("analysis.electrical.temperature_band.driving_avg_label"))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Text(verbatim: row.averageDrivingText ?? "--")
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
            }
        }
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
        .accessibilityElement(children: .combine)
    }

    /// `sessionPoints` を 3 系列のフラットな描画点へ展開します。
    private var chartPoints: [ChartPoint] {
        var points: [ChartPoint] = []
        for (index, session) in section.sessionPoints.enumerated() {
            let x = index + 1
            if let starting = session.startingMinimumVoltageVolts, starting.isFinite {
                points.append(ChartPoint(id: "\(session.id.rawValue)-s", sessionIndex: x, series: .startingMinimum, voltage: starting))
            }
            if let idle = session.idleAverageVoltageVolts, idle.isFinite {
                points.append(ChartPoint(id: "\(session.id.rawValue)-i", sessionIndex: x, series: .idleAverage, voltage: idle))
            }
            if let driving = session.drivingAverageVoltageVolts, driving.isFinite {
                points.append(ChartPoint(id: "\(session.id.rawValue)-d", sessionIndex: x, series: .drivingAverage, voltage: driving))
            }
        }
        return points
    }
}
#endif
