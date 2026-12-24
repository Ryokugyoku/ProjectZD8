#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone の車両コンディション・性能総括画面で 1 系統分の主要指標（最大 3 項目）＋ `DisclosureGroup` 展開指標＋未取得基準 PID を示すカードです。
struct IOSVehicleConditionSystemAccordionCard: View {
    /// 対象系統の表示モデルです。
    let section: VehicleConditionSystemSection
    /// その他取得済み PID の折りたたみ展開状態です。
    @State private var isExpanded = false
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale

    /// 系統ヘッダー・主要指標・折りたたみ詳細・未取得基準 PID を描画します。
    ///
    /// 責務: 10〜100+ PID を動的 5 系統へ整理し、未取得やデータ不足も隠蔽せず透明に表示します。
    var body: some View {
        let formatter = SessionLogAnalysisTextFormatter(locale: locale)
        VStack(alignment: .leading, spacing: IOSVehicleConditionSummaryMetrics.cardSpacing) {
            headerSection
            Divider()
            if let emptyKey = section.emptyMessageKey {
                Text(LocalizedStringKey(emptyKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                primaryMetricsSection(formatter: formatter)
                if section.hasSecondaryRows {
                    secondaryDisclosureSection(formatter: formatter)
                }
            }
            if !section.missingBaselinePIDs.isEmpty {
                missingBaselineSection(formatter: formatter)
            }
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard)
        .accessibilityIdentifier("ios-vehicle-condition-system-\(section.system.rawValue)")
    }

    /// 系統アイコン・見出し・説明・PID 件数・カバレッジ＆傾向バッジのヘッダーです。
    private var headerSection: some View {
        VStack(alignment: .leading, spacing: IOSVehicleConditionSummaryMetrics.rowSpacing) {
            HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
                Label {
                    Text(LocalizedStringKey(section.titleKey))
                } icon: {
                    Image(systemName: section.symbolName)
                        .foregroundStyle(DesignColorTokens.accentCyan)
                }
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: 0)
                Text(
                    verbatim: VehicleConditionLocalizedMessage(
                        key: "analysis.condition.system.pid_count",
                        arguments: [.int(section.observedPIDCount), .int(section.baselineExpectedPIDCount)]
                    ).resolve(locale: locale)
                )
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Text(LocalizedStringKey(section.summaryKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: IOSVehicleConditionSummaryMetrics.chipSpacing) {
                DesignStatusCapsuleBadge(
                    titleKey: section.coverageStatusKey,
                    foregroundColor: coverageColor,
                    backgroundColor: coverageColor.opacity(IOSVehicleConditionSummaryMetrics.badgeBackgroundOpacity)
                )
                DesignStatusCapsuleBadge(
                    titleKey: section.trendBadgeKey,
                    foregroundColor: trendColor,
                    backgroundColor: trendColor.opacity(IOSVehicleConditionSummaryMetrics.badgeBackgroundOpacity)
                )
                if section.trendStatus == .compared {
                    DesignStatusCapsuleBadge(
                        titleKey: VehicleConditionSystemSection.persistenceLocalizationKey(for: section.persistence),
                        foregroundColor: section.persistence == .persistent
                            ? DesignColorTokens.warningPeakOrange
                            : DesignColorTokens.textSecondary,
                        backgroundColor: (section.persistence == .persistent
                            ? DesignColorTokens.warningPeakOrange
                            : DesignColorTokens.textSecondary
                        ).opacity(IOSVehicleConditionSummaryMetrics.badgeBackgroundOpacity)
                    )
                }
            }
        }
    }

    /// 常時表示する主要指標（最大 3 項目）セクションです。
    private func primaryMetricsSection(formatter: SessionLogAnalysisTextFormatter) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text("analysis.condition.system.primary_section")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            ForEach(section.primaryRows) { row in
                metricRow(row, formatter: formatter)
            }
        }
    }

    /// 残りすべての取得済み PID を展開表示する `DisclosureGroup` です。
    private func secondaryDisclosureSection(formatter: SessionLogAnalysisTextFormatter) -> some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
                ForEach(section.secondaryRows) { row in
                    metricRow(row, formatter: formatter)
                }
            }
            .padding(.top, DesignSpacingTokens.sm)
        } label: {
            Text(
                verbatim: VehicleConditionLocalizedMessage(
                    key: "analysis.condition.system.secondary_toggle",
                    arguments: [.int(section.secondaryRows.count)]
                ).resolve(locale: locale)
            )
            .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
            .foregroundStyle(DesignColorTokens.accentCyan)
        }
        .tint(DesignColorTokens.accentCyan)
    }

    /// 1 PID 分の蓄積統計（中央値・p95・最小〜最大・最新中央値・乖離度）を描画します。
    private func metricRow(
        _ row: VehicleConditionSystemSection.MetricRow,
        formatter: SessionLogAnalysisTextFormatter
    ) -> some View {
        let sessionsSamplesText = VehicleConditionLocalizedMessage(
            key: "analysis.condition.metric.sessions_samples",
            arguments: [.int(row.observedSessionCount), .int(row.totalSampleCount)]
        ).resolve(locale: locale)
        return VStack(alignment: .leading, spacing: IOSVehicleConditionSummaryMetrics.rowSpacing) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text(LocalizedStringKey(row.nameKey))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(verbatim: formatter.pidLabel(service: row.request.service, pid: row.request.pid, header: row.request.header))
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.accentCyan)
                Spacer(minLength: 0)
                Text(verbatim: sessionsSamplesText)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
            }
            metricValuesRow(row, formatter: formatter)
            metricComparisonFooter(row)
        }
        .padding(DesignSpacingTokens.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            DesignColorTokens.backgroundSecondary,
            in: DesignRadiusTokens.shape(IOSVehicleConditionSummaryMetrics.tileCornerRadius)
        )
    }

    /// 中央値・p95・最小〜最大・最新中央値の等幅数字行です。
    private func metricValuesRow(
        _ row: VehicleConditionSystemSection.MetricRow,
        formatter: SessionLogAnalysisTextFormatter
    ) -> some View {
        let rangeText = "\(formatNumber(row.minimumValue))–\(formatter.measurementText(row.maximumValue, unit: row.unit))"
        return LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible())],
            alignment: .leading,
            spacing: IOSVehicleConditionSummaryMetrics.rowSpacing
        ) {
            statPair("analysis.condition.metric.median", value: formatter.measurementText(row.accumulatedMedian, unit: row.unit))
            statPair("analysis.condition.metric.p95", value: formatter.measurementText(row.accumulatedP95, unit: row.unit))
            statPair("analysis.condition.metric.range", value: rangeText)
            if let latest = row.latestSessionMedian {
                statPair("analysis.condition.metric.latest", value: formatter.measurementText(latest, unit: row.unit))
            }
        }
    }

    /// 指標単位の乖離方向・継続性・乖離数値の補助行です。
    private func metricComparisonFooter(_ row: VehicleConditionSystemSection.MetricRow) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            let isAttention = (row.robustDeviation.map(abs) ?? 0) >= 1.5
            let badgeColor = isAttention ? DesignColorTokens.warningPeakOrange : DesignColorTokens.textSecondary
            DesignStatusCapsuleBadge(
                titleKey: row.directionKey,
                foregroundColor: badgeColor,
                backgroundColor: badgeColor.opacity(IOSVehicleConditionSummaryMetrics.badgeBackgroundOpacity)
            )
            if row.comparisonStatus == .compared {
                Text(LocalizedStringKey(row.persistenceKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                if let deviation = row.robustDeviation, deviation.isFinite {
                    let deviationLabel = VehicleConditionLocalizedMessage(
                        key: "analysis.condition.metric.deviation"
                    ).resolve(locale: locale)
                    let deviationValue = deviation.formatted(.number.precision(.fractionLength(2)).locale(locale))
                    Text(verbatim: "\(deviationLabel): \(deviationValue)")
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(isAttention ? DesignColorTokens.warningPeakOrange : DesignColorTokens.textSecondary)
                }
            }
        }
    }

    /// 未取得の基準期待 PID を透明に表示するセクションです。
    private func missingBaselineSection(formatter: SessionLogAnalysisTextFormatter) -> some View {
        VStack(alignment: .leading, spacing: IOSVehicleConditionSummaryMetrics.rowSpacing) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text("analysis.condition.system.missing_baseline_title")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                DesignStatusCapsuleBadge(
                    titleKey: "analysis.condition.system.missing_baseline_badge",
                    foregroundColor: DesignColorTokens.warningPeakOrange,
                    backgroundColor: DesignColorTokens.warningPeakOrange.opacity(
                        IOSVehicleConditionSummaryMetrics.badgeBackgroundOpacity
                    )
                )
            }
            ForEach(section.missingBaselinePIDs) { missing in
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text(verbatim: formatter.pidLabel(service: missing.request.service, pid: missing.request.pid, header: missing.request.header))
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textTertiary)
                    Text(LocalizedStringKey(missing.nameKey))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
        }
        .padding(.top, IOSVehicleConditionSummaryMetrics.rowSpacing)
    }

    /// 見出しと等幅数字を横に揃えた小項目です。
    private func statPair(_ titleKey: LocalizedStringKey, value: String) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Text(titleKey)
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Text(verbatim: value)
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    /// ロケール適用済みの短い数値文字列です。
    private func formatNumber(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
    }

    /// カバレッジ状態に応じたアクセント色です。
    private var coverageColor: Color {
        switch section.coverageStatus {
        case .sufficient: DesignColorTokens.connectedGreen
        case .partial: DesignColorTokens.accentCyan
        case .insufficientData: DesignColorTokens.warningPeakOrange
        }
    }

    /// 系統傾向に応じたアクセント色です。
    private var trendColor: Color {
        guard section.trendStatus == .compared else {
            return DesignColorTokens.textSecondary
        }
        switch section.dominantDirection {
        case .higher, .lower:
            return (section.maxAbsoluteDeviation ?? 0) >= 1.5
                ? DesignColorTokens.warningPeakOrange
                : DesignColorTokens.accentCyan
        case .neutral:
            return DesignColorTokens.connectedGreen
        case .insufficientData:
            return DesignColorTokens.textSecondary
        }
    }
}
#endif
