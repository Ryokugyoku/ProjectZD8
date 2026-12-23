#if os(macOS)
import SwiftUI

/// 交通規制横断集計（制限速度・一時停止・一方通行・徐行および `.removed` 除外注記）を表示するカードです。
struct MacOSDrivingAnalysisRoadRegulationCard: View {
    /// 交通規制横断集計セクションデータです。
    let section: DrivingAnalysisPresentation.RoadRegulationSection

    /// 交通規制横断集計カードを描画します。
    ///
    /// 責務: 有効データセット有無・`.removed` 除外透明注記・各種規制順守集計を表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            if let excludedNoticeKey = section.excludedRemovedNoticeKey {
                excludedRemovedBanner(excludedNoticeKey)
            }
            if section.hasActiveDatasets {
                complianceTilesGrid
                sessionCoverageStrip
            } else {
                emptyDatasetsPlaceholder
            }
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-driving-road-regulation-card")
    }

    /// 見出し・照合済みセッション数・`ⓘ` ボタンのヘッダー行です。
    private var headerRow: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey("analysis.driving.road_regulation.card_title"))
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey("analysis.driving.road_regulation.evaluated_sessions"))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    Text(verbatim: "\(section.evaluatedSessionCount)")
                        .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                }
            }
            Spacer(minLength: DesignSpacingTokens.sm)
            MacOSDrivingAnalysisInspectorButton(
                inspector: section.inspector,
                id: "driving-road-regulation"
            )
        }
    }

    /// `.removed`（ローカル Raw 未保持）セッション除外の透明注記バナーです。
    ///
    /// 責務: 車速ログ不在のセッションが母数外である旨と件数を明示します。
    private func excludedRemovedBanner(_ noticeKey: String) -> some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.xs) {
            Image(systemName: "info.circle")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
                .padding(.top, 2)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(noticeKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: DesignSpacingTokens.xs)
            Text(verbatim: "(\(section.excludedRemovedSessionCount))")
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
        }
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.warningPeakOrange.opacity(0.10), in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }

    /// 制限速度・一時停止・一方通行・徐行集計のタイルグリッドです。
    private var complianceTilesGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 165), spacing: MacOSAnalysisMetrics.gridSpacing)],
            spacing: MacOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.road_regulation.speed_limit",
                valueText: "\(section.speedLimitComplianceText) (\(section.speedLimitCompliantCount)/\(section.speedLimitTotalCount))"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.road_regulation.stop_sign",
                valueText: "\(section.stopComplianceText) (\(section.stopCompliantCount)/\(section.stopTotalCount))"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.road_regulation.one_way",
                valueText: "\(section.oneWayCompliantCount)/\(section.oneWayTotalCount) · \(section.oneWayPossibleIssueCount)"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.road_regulation.slow_down",
                valueText: "\(section.slowDownTotalCount)"
            )
        }
    }

    /// 軌跡なし・規制データ範囲外・超過件数の補足情報ストリップです。
    private var sessionCoverageStrip: some View {
        HStack(spacing: DesignSpacingTokens.lg) {
            DesignInlineReferenceRow(
                titleKey: "analysis.driving.road_regulation.speed_exceeded_count",
                valueText: "\(section.speedLimitExceededCount)"
            )
            DesignInlineReferenceRow(
                titleKey: "analysis.driving.road_regulation.stop_not_stopped_count",
                valueText: "\(section.stopNotStoppedCount)"
            )
            DesignInlineReferenceRow(
                titleKey: "analysis.driving.road_regulation.no_track_sessions",
                valueText: "\(section.noTrackSessionCount)"
            )
            DesignInlineReferenceRow(
                titleKey: "analysis.driving.road_regulation.no_data_sessions",
                valueText: "\(section.noRegulationDataSessionCount)"
            )
        }
        .padding(DesignSpacingTokens.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }

    /// 交通規制データセット未取り込み時の案内表示です。
    private var emptyDatasetsPlaceholder: some View {
        Text(LocalizedStringKey("analysis.driving.road_regulation.empty_datasets"))
            .font(DesignTypographyTokens.subheadline)
            .foregroundStyle(DesignColorTokens.textSecondary)
            .padding(DesignSpacingTokens.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }
}
#endif
