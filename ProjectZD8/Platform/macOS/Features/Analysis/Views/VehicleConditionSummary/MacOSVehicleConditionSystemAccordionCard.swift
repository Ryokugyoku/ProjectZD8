#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 車両コンディション・性能総括画面の動的 5 系統折りたたみテーブルカードです。
///
/// 主要指標（最大 3 項目）を常時表示し、残りの取得済み PID を `DisclosureGroup` で展開表示します。
/// 未取得系統や未取得基準 PID も 0 埋めせず透明に表示します。
struct MacOSVehicleConditionSystemAccordionCard: View {
    /// 1 系統分の純粋表示セクションモデルです。
    let section: VehicleConditionSystemSection
    /// その他取得済み PID の折りたたみ展開状態です。
    @State private var isSecondaryExpanded = false
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// 系統ヘッダー・主要指標・展開テーブル・未取得基準 PID 一覧を描画します。
    ///
    /// 責務: 1 系統分の PID 指標を等幅数字テーブルと折りたたみグループで整理表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            systemHeader
            if let emptyMessageKey = section.emptyMessageKey {
                Text(LocalizedStringKey(emptyMessageKey))
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .padding(DesignSpacingTokens.md)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
            } else {
                primaryMetricsSection
                if section.hasSecondaryRows {
                    secondaryMetricsDisclosure
                }
            }
            if !section.missingBaselinePIDs.isEmpty {
                missingBaselineFooter
            }
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSVehicleConditionSummaryMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-vehicle-condition-system-\(section.system.rawValue)")
    }

    /// 系統アイコン・名称・概要・PID 件数・カバレッジ/傾向バッジのヘッダー行です。
    private var systemHeader: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.md) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Label(LocalizedStringKey(section.titleKey), systemImage: section.symbolName)
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(LocalizedStringKey(section.summaryKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: DesignSpacingTokens.sm)

            HStack(spacing: DesignSpacingTokens.xs) {
                Text(
                    verbatim: VehicleConditionLocalizedMessage(
                        key: "analysis.condition.system.pid_count",
                        arguments: [.int(section.observedPIDCount), .int(section.baselineExpectedPIDCount)]
                    ).resolve(locale: locale)
                )
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .padding(.horizontal, DesignSpacingTokens.sm)
                .padding(.vertical, 2)
                .background(DesignColorTokens.backgroundGrouped, in: Capsule())

                DesignStatusCapsuleBadge(
                    titleKey: section.coverageStatusKey,
                    foregroundColor: coverageColor,
                    backgroundColor: coverageColor.opacity(0.14)
                )
                DesignStatusCapsuleBadge(
                    titleKey: section.trendBadgeKey,
                    foregroundColor: trendColor,
                    backgroundColor: trendColor.opacity(0.14)
                )
            }
        }
    }

    /// 常時表示する主要指標（最大 3 項目）セクションです。
    private var primaryMetricsSection: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text("analysis.condition.system.primary_section")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            metricRowsTable(rows: section.primaryRows)
        }
    }

    /// 残りの取得済み PID を展開表示する `DisclosureGroup` です。
    private var secondaryMetricsDisclosure: some View {
        let toggleTitle = VehicleConditionLocalizedMessage(
            key: "analysis.condition.system.secondary_toggle",
            arguments: [.int(section.secondaryRows.count)]
        ).resolve(locale: locale)

        return DisclosureGroup(isExpanded: $isSecondaryExpanded) {
            metricRowsTable(rows: section.secondaryRows)
                .padding(.top, DesignSpacingTokens.xs)
        } label: {
            Text(verbatim: toggleTitle)
                .designNumericFont(DesignTypographyTokens.subheadline.weight(.medium))
                .foregroundStyle(DesignColorTokens.accentCyan)
        }
        .tint(DesignColorTokens.accentCyan)
        .accessibilityIdentifier("macos-vehicle-condition-system-disclosure-\(section.system.rawValue)")
    }

    /// 指標行一覧を 1pt 区切り線付きグループコンテナとして描画します。
    private func metricRowsTable(rows: [VehicleConditionSystemSection.MetricRow]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if index > 0 {
                    Rectangle()
                        .fill(DesignColorTokens.separatorSubtle)
                        .frame(height: MacOSVehicleConditionSummaryMetrics.hairlineWidth)
                }
                metricRow(row)
            }
        }
        .designSurface(.contentGrouped(cornerRadius: MacOSVehicleConditionSummaryMetrics.groupedCornerRadius))
    }

    /// 1 件の PID 指標行（名称・方向/継続性・中央値/p95/範囲/最新値/乖離）を描画します。
    private func metricRow(_ row: VehicleConditionSystemSection.MetricRow) -> some View {
        let formatter = SessionLogAnalysisTextFormatter(locale: locale)
        let sessionSampleText = VehicleConditionLocalizedMessage(
            key: "analysis.condition.metric.sessions_samples",
            arguments: [.int(row.observedSessionCount), .int(row.totalSampleCount)]
        ).resolve(locale: locale)

        return VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(alignment: .center, spacing: DesignSpacingTokens.sm) {
                Text(LocalizedStringKey(row.nameKey))
                    .font(DesignTypographyTokens.callout.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(verbatim: sessionSampleText)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
                Spacer(minLength: DesignSpacingTokens.xs)
                DesignStatusCapsuleBadge(
                    titleKey: row.directionKey,
                    foregroundColor: directionColor(for: row),
                    backgroundColor: directionColor(for: row).opacity(0.14)
                )
                if row.comparisonStatus == .compared {
                    DesignStatusCapsuleBadge(
                        titleKey: row.persistenceKey,
                        foregroundColor: row.persistence == .persistent ? DesignColorTokens.warningPeakOrange : DesignColorTokens.textSecondary,
                        backgroundColor: (row.persistence == .persistent ? DesignColorTokens.warningPeakOrange : DesignColorTokens.textSecondary).opacity(0.14)
                    )
                }
            }

            LazyVGrid(
                columns: [
                    GridItem(.adaptive(minimum: MacOSVehicleConditionSummaryMetrics.metricTileMinWidth), spacing: DesignSpacingTokens.sm)
                ],
                alignment: .leading,
                spacing: DesignSpacingTokens.xs
            ) {
                statCell("analysis.condition.metric.median", value: formatter.measurementText(row.accumulatedMedian, unit: row.unit))
                statCell("analysis.condition.metric.p95", value: formatter.measurementText(row.accumulatedP95, unit: row.unit))
                statCell(
                    "analysis.condition.metric.range",
                    value: "\(formatter.measurementText(row.minimumValue, unit: row.unit)) 〜 \(formatter.measurementText(row.maximumValue, unit: row.unit))"
                )
                if let latest = row.latestSessionMedian {
                    statCell("analysis.condition.metric.latest", value: formatter.measurementText(latest, unit: row.unit))
                }
                if let deviation = row.robustDeviation, row.comparisonStatus == .compared {
                    statCell(
                        "analysis.condition.metric.deviation",
                        value: deviation.formatted(.number.sign(strategy: .always()).precision(.fractionLength(2)).locale(locale))
                    )
                }
            }
        }
        .padding(DesignSpacingTokens.md)
    }

    /// 指標行内の 1 統計セルを描画します。
    private func statCell(_ titleKey: String, value: String) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Text(verbatim: value)
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
        }
    }

    /// 未取得の基準期待 PID を透明に表示するフッターです。
    private var missingBaselineFooter: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.xs) {
                Text("analysis.condition.system.missing_baseline_title")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                DesignStatusCapsuleBadge(
                    titleKey: "analysis.condition.system.missing_baseline_badge",
                    foregroundColor: DesignColorTokens.warningPeakOrange,
                    backgroundColor: DesignColorTokens.warningPeakOrange.opacity(0.14)
                )
            }
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 160), spacing: DesignSpacingTokens.sm)],
                alignment: .leading,
                spacing: DesignSpacingTokens.xs
            ) {
                ForEach(section.missingBaselinePIDs) { missing in
                    Text(LocalizedStringKey(missing.nameKey))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textTertiary)
                }
            }
        }
        .padding(.top, DesignSpacingTokens.xs)
    }

    /// カバレッジ状態に対応するセマンティックカラーです。
    private var coverageColor: Color {
        switch section.coverageStatus {
        case .sufficient: DesignColorTokens.connectedGreen
        case .partial: DesignColorTokens.accentCyan
        case .insufficientData: DesignColorTokens.warningPeakOrange
        }
    }

    /// 系統傾向バッジのセマンティックカラーです。
    private var trendColor: Color {
        guard section.trendStatus == .compared else {
            return DesignColorTokens.textSecondary
        }
        if let maxDeviation = section.maxAbsoluteDeviation,
           maxDeviation >= MacOSVehicleConditionSummaryMetrics.deviationThreshold {
            return section.persistence == .persistent ? DesignColorTokens.warningPeakOrange : DesignColorTokens.accentCyan
        }
        return DesignColorTokens.accentCyan
    }

    /// 指標単位の乖離方向バッジカラーです。
    private func directionColor(for row: VehicleConditionSystemSection.MetricRow) -> Color {
        guard row.comparisonStatus == .compared, let deviation = row.robustDeviation else {
            return DesignColorTokens.textSecondary
        }
        if abs(deviation) >= MacOSVehicleConditionSummaryMetrics.deviationThreshold {
            return row.persistence == .persistent ? DesignColorTokens.warningPeakOrange : DesignColorTokens.accentCyan
        }
        return DesignColorTokens.accentCyan
    }
}
#endif
