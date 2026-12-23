#if os(iOS)
import SwiftUI

/// 運転スタイルプロファイル（急加減速・定速巡航・高回転・アイドリング・車速）カードです。
struct IOSDrivingAnalysisStyleCard: View {
    /// 運転スタイル表示データです。
    let section: DrivingAnalysisPresentation.DrivingStyleSection
    /// 算出根拠インスペクターを開くコールバックです。
    let onOpenInspector: () -> Void

    /// 運転スタイル指標群を 2 列グリッドで描画します。
    ///
    /// 責務: 加減速・巡航・回転数・アイドリング・車速統計を均等タイルで一覧化します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            metricsGrid
        }
        .padding(IOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-driving-style-card")
    }

    /// タイトルおよび算出根拠 `ⓘ` ボタンの上段行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey("analysis.driving.style.title"))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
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

    /// 運転スタイル指標の 2 列タイル群です。
    private var metricsGrid: some View {
        LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible())],
            spacing: IOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.style.harsh_accel",
                valueText: formatEventMetric(count: section.harshAccelerationCount, per100Km: section.harshAccelerationPer100KmText)
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.style.harsh_brake",
                valueText: formatEventMetric(count: section.harshBrakingCount, per100Km: section.harshBrakingPer100KmText)
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.style.steady_cruise",
                valueText: "\(section.steadyCruisePercentText) · \(section.steadyCruiseDurationText)"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.style.high_rpm",
                valueText: section.highRPMPercentText
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.style.idle",
                valueText: "\(section.idlePercentText) · \(section.idleDurationText)"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.style.driving_rpm",
                valueText: "\(section.averageDrivingRPMText ?? "--") / \(section.p95DrivingRPMText ?? "--")"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.style.avg_speed",
                valueText: section.averageSpeedText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.style.max_speed",
                valueText: section.maximumSpeedText ?? "--"
            )
        }
    }

    /// 回数と 100km あたり頻度を連結表示文字列へ整形します。
    ///
    /// 責務: 距離算出可能な場合は 100km 換算頻度を括弧内に併記します。
    private func formatEventMetric(count: Int, per100Km: String?) -> String {
        guard let per100Km else { return "\(count)" }
        return "\(count) (\(per100Km))"
    }
}
#endif
