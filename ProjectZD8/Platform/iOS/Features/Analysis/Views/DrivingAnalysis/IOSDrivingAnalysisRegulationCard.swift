#if os(iOS)
import SwiftUI

/// 交通規制横断集計（制限速度・一時停止・一方通行・`.removed` 除外注記）カードです。
struct IOSDrivingAnalysisRegulationCard: View {
    /// 交通規制横断集計セクションです。
    let section: DrivingAnalysisPresentation.RoadRegulationSection
    /// 算出根拠インスペクターを開くコールバックです。
    let onOpenInspector: () -> Void

    /// 順守率サマリー・`.removed` 除外注記・セッション照合内訳を描画します。
    ///
    /// 責務: データセット有無と `.removed` 除外件数を隠さず提示し、各種順守統計を表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            if !section.hasActiveDatasets {
                Text(LocalizedStringKey("analysis.driving.road_regulation.no_datasets"))
                    .font(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            } else {
                complianceGrid
                sessionBreakdownRow
            }
            if let noticeKey = section.excludedRemovedNoticeKey {
                excludedRemovedBanner(noticeKey: noticeKey)
            }
        }
        .padding(IOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-driving-regulation-card")
    }

    /// タイトルおよび算出根拠 `ⓘ` ボタンの上段行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey("analysis.driving.road_regulation.title"))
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

    /// 制限速度・一時停止・一方通行・徐行の 2 列タイルです。
    private var complianceGrid: some View {
        LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible())],
            spacing: IOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.road_regulation.speed_limit",
                valueText: "\(section.speedLimitComplianceText) (\(section.speedLimitCompliantCount)/\(section.speedLimitTotalCount))"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.road_regulation.stop",
                valueText: "\(section.stopComplianceText) (\(section.stopCompliantCount)/\(section.stopTotalCount))"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.road_regulation.one_way",
                valueText: "\(section.oneWayCompliantCount)/\(section.oneWayTotalCount) (\(section.oneWayPossibleIssueCount))"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.road_regulation.slow_down",
                valueText: "\(section.slowDownTotalCount)"
            )
        }
    }

    /// 照合済み・軌跡なし・範囲外セッション数の内訳行です。
    private var sessionBreakdownRow: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            breakdownItem(
                titleKey: "analysis.driving.road_regulation.evaluated_sessions",
                count: section.evaluatedSessionCount
            )
            breakdownItem(
                titleKey: "analysis.driving.road_regulation.no_track_sessions",
                count: section.noTrackSessionCount
            )
            breakdownItem(
                titleKey: "analysis.driving.road_regulation.no_data_sessions",
                count: section.noRegulationDataSessionCount
            )
            Spacer(minLength: 0)
        }
    }

    /// 1 件のセッション内訳ラベルと件数です。
    ///
    /// 責務: 補足項目名と等幅数字件数を縦に小さく揃えます。
    private func breakdownItem(titleKey: String, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textTertiary)
            Text(verbatim: "\(count)")
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }

    /// `.removed` 除外セッションに関する透明注記バナーです。
    ///
    /// 責務: ローカル Raw ログ未保持セッションが集計から除外されている事実と件数を明示します。
    private func excludedRemovedBanner(noticeKey: String) -> some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.xs) {
            Image(systemName: "info.circle")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
                .padding(.top, 2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(noticeKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: "n = \(section.excludedRemovedSessionCount)")
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.warningPeakOrange)
            }
        }
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }
}
#endif
