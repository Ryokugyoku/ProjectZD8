#if os(macOS)
import Charts
import SwiftUI
import ZD8Domain

/// ECU 電圧（`01/42`）の 3 ライン時系列トレンドと外気温帯テーブルを表示するカードです。
struct MacOSElectricalAnalysisVoltageTrendCard: View {
    /// ECU 電圧トレンドセクションデータです。
    let section: ElectricalAnalysisPresentation.VoltageTrendSection
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// ECU 電圧トレンドカードを描画します。
    ///
    /// 責務: 観察安定指標・KPI タイル・3 系列折れ線/点チャート・外気温帯テーブルを配置します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            if section.hasData {
                summaryMetricsGrid
                legendStrip
                voltageChart
                if !section.temperatureBandRows.isEmpty {
                    MacOSElectricalAnalysisTemperatureBandTable(rows: section.temperatureBandRows)
                }
            } else {
                emptyPlaceholder
            }
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-electrical-voltage-trend-card")
    }

    /// 見出し・観察安定スコアバッジ・`ⓘ` ボタンのヘッダー行です。
    private var headerRow: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey("analysis.electrical.voltage_trends.title"))
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey("analysis.electrical.stability_index_label"))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    Text(verbatim: section.formattedStabilityScore)
                        .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.accentCyan)
                }
            }
            Spacer(minLength: DesignSpacingTokens.sm)
            MacOSElectricalAnalysisInspectorButton(
                inspector: section.inspector,
                id: "electrical-voltage-trend"
            )
        }
    }

    /// 始動最小・平均・最新およびアイドリング/走行電圧のタイルグリッドです。
    private var summaryMetricsGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 150), spacing: MacOSAnalysisMetrics.gridSpacing)],
            spacing: MacOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.electrical.voltage.overall_starting_min",
                valueText: section.overallStartingMinText ?? "--"
            )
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
            DesignKeyValueMetricTile(
                titleKey: "analysis.electrical.voltage.overall_driving_max",
                valueText: section.overallDrivingMaxText ?? "--"
            )
        }
    }

    /// 3 ライン系列のカスタム凡例行です。
    private var legendStrip: some View {
        HStack(spacing: DesignSpacingTokens.lg) {
            ForEach(VoltageSeriesKind.allCases, id: \.self) { kind in
                HStack(spacing: DesignSpacingTokens.xs) {
                    Circle()
                        .fill(kind.color)
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                    Text(LocalizedStringKey(kind.titleKey))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
        }
    }

    /// Swift Charts `LineMark` / `PointMark` による 3 ライン電圧推移グラフです。
    private var voltageChart: some View {
        let chartPoints = buildChartPoints()
        let yDomain = computeYDomain(for: chartPoints)
        return Chart(chartPoints) { point in
            LineMark(
                x: .value(LocalizedStringKey("analysis.electrical.chart.axis.date"), point.startedAt),
                y: .value(LocalizedStringKey("analysis.electrical.chart.axis.voltage"), point.voltage)
            )
            .foregroundStyle(by: .value(LocalizedStringKey("analysis.electrical.chart.axis.series"), point.series.rawValue))
            .interpolationMethod(.linear)

            PointMark(
                x: .value(LocalizedStringKey("analysis.electrical.chart.axis.date"), point.startedAt),
                y: .value(LocalizedStringKey("analysis.electrical.chart.axis.voltage"), point.voltage)
            )
            .foregroundStyle(by: .value(LocalizedStringKey("analysis.electrical.chart.axis.series"), point.series.rawValue))
            .symbolSize(36)
        }
        .chartForegroundStyleScale([
            VoltageSeriesKind.startingMin.rawValue: VoltageSeriesKind.startingMin.color,
            VoltageSeriesKind.idleAvg.rawValue: VoltageSeriesKind.idleAvg.color,
            VoltageSeriesKind.drivingAvg.rawValue: VoltageSeriesKind.drivingAvg.color
        ])
        .chartLegend(.hidden)
        .chartYScale(domain: yDomain)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine()
                AxisTick()
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(date, format: .dateTime.month().day().locale(locale))
                            .monospacedDigit()
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine()
                AxisTick()
                AxisValueLabel {
                    if let volts = value.as(Double.self) {
                        Text(verbatim: String(format: "%.1fV", volts))
                            .designNumericFont(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                    }
                }
            }
        }
        .frame(height: MacOSAnalysisMetrics.chartHeight)
        .accessibilityIdentifier("macos-electrical-voltage-chart")
    }

    /// 有効サンプルが不足している場合の案内表示です。
    private var emptyPlaceholder: some View {
        Text(LocalizedStringKey("analysis.electrical.voltage_trends.empty"))
            .font(DesignTypographyTokens.subheadline)
            .foregroundStyle(DesignColorTokens.textSecondary)
            .padding(DesignSpacingTokens.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }

    /// セッション電圧点から 3 系列のフラットなチャート点列を生成します。
    ///
    /// 責務: `nil` や非有限値を除外し、取得された電圧系列だけをプロット対象に変換します。
    private func buildChartPoints() -> [VoltageChartPoint] {
        var result: [VoltageChartPoint] = []
        for point in section.sessionPoints {
            appendPointIfFinite(point.startingMinimumVoltageVolts, series: .startingMin, session: point, into: &result)
            appendPointIfFinite(point.idleAverageVoltageVolts, series: .idleAvg, session: point, into: &result)
            appendPointIfFinite(point.drivingAverageVoltageVolts, series: .drivingAvg, session: point, into: &result)
        }
        return result
    }

    /// 有限値の場合のみチャート点配列へ追加します。
    ///
    /// 責務: 欠損値を 0 V として補完せず安全にスキップします。
    private func appendPointIfFinite(
        _ voltage: Double?,
        series: VoltageSeriesKind,
        session: ElectricalAnalysisPresentation.SessionVoltagePoint,
        into points: inout [VoltageChartPoint]
    ) {
        guard let voltage, voltage.isFinite else { return }
        points.append(
            VoltageChartPoint(
                id: "\(session.id.rawValue.uuidString)-\(series.rawValue)",
                startedAt: session.startedAt,
                series: series,
                voltage: voltage
            )
        )
    }

    /// 電圧レンジから安全な Y 軸表示範囲を算出します。
    ///
    /// 責務: 定数系列や単一点でもゼロ幅にならないよう上下余白を確保した範囲を返します。
    private func computeYDomain(for points: [VoltageChartPoint]) -> ClosedRange<Double> {
        let values = points.map(\.voltage)
        guard let minVal = values.min(), let maxVal = values.max() else {
            return 10.0...15.0
        }
        let lower = max(0.0, (minVal - 0.5).rounded(.down))
        let upper = max(lower + 1.0, (maxVal + 0.5).rounded(.up))
        return lower...upper
    }
}

/// 3 ライン電圧チャート系列種別です。
private enum VoltageSeriesKind: String, CaseIterable {
    case startingMin
    case idleAvg
    case drivingAvg

    /// 系列名ローカライズキーです。
    var titleKey: String {
        switch self {
        case .startingMin: "analysis.electrical.series.starting_min"
        case .idleAvg: "analysis.electrical.series.idle_avg"
        case .drivingAvg: "analysis.electrical.series.driving_avg"
        }
    }

    /// 系列カラーです。
    var color: Color {
        switch self {
        case .startingMin: DesignColorTokens.warningPeakOrange
        case .idleAvg: DesignColorTokens.textSecondary
        case .drivingAvg: DesignColorTokens.accentCyan
        }
    }
}

/// チャート描画用の 1 データ点です。
private struct VoltageChartPoint: Identifiable {
    /// 一意識別子です。
    let id: String
    /// セッション開始日時です。
    let startedAt: Date
    /// 電圧系列種別です。
    let series: VoltageSeriesKind
    /// 電圧値（V）です。
    let voltage: Double
}
#endif
