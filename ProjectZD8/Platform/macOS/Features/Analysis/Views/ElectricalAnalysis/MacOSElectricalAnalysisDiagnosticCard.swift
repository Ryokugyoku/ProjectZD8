#if os(macOS)
import SwiftUI

/// MIL 点灯距離（`01/21`）・DTC 消去後距離（`01/31`）の取得範囲内履歴を表示するカードです。
struct MacOSElectricalAnalysisDiagnosticCard: View {
    /// MIL 点灯・消去距離セクションデータです。
    let section: ElectricalAnalysisPresentation.DiagnosticDistanceSection

    /// MIL・消去後距離履歴カードを描画します。
    ///
    /// 責務: 未取得 `nil` を 0 埋めせず `"--"` のまま保持し、取得範囲内の記録推移を表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            summaryRow
            if !section.entries.isEmpty {
                entriesList
            }
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-electrical-diagnostic-card")
    }

    /// 見出し・観測状態バッジ・`ⓘ` ボタンのヘッダー行です。
    private var headerRow: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey("analysis.electrical.diagnostic_distance.title"))
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                DesignStatusCapsuleBadge(
                    titleKey: section.statusKey,
                    foregroundColor: statusBadgeColor,
                    backgroundColor: statusBadgeColor.opacity(0.14)
                )
            }
            Spacer(minLength: DesignSpacingTokens.sm)
            MacOSElectricalAnalysisInspectorButton(
                inspector: section.inspector,
                id: "electrical-diagnostic"
            )
        }
    }

    /// 最新/最大 MIL 点灯距離と最新消去後距離のタイル行です。
    private var summaryRow: some View {
        HStack(spacing: MacOSAnalysisMetrics.gridSpacing) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.electrical.mil.latest_on_distance",
                valueText: section.latestMILOnDistanceText
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.electrical.mil.max_on_distance",
                valueText: section.maximumMILOnDistanceText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.electrical.mil.latest_cleared_distance",
                valueText: section.latestClearedDistanceText
            )
        }
    }

    /// セッション単位の MIL/消去距離履歴一覧です。
    private var entriesList: some View {
        VStack(spacing: 0) {
            ForEach(Array(section.entries.enumerated()), id: \.element.id) { index, entry in
                if index > 0 {
                    Divider().overlay(DesignColorTokens.separatorSubtle)
                }
                entryRow(entry)
            }
        }
        .designSurface(.contentGrouped(cornerRadius: DesignRadiusTokens.standard))
    }

    /// 1 セッション分の MIL 点灯・消去後距離行を構築します。
    ///
    /// 責務: 記録日時と 2 つの距離指標を等幅数字で 1 行に表示します。
    private func entryRow(_ entry: ElectricalAnalysisPresentation.DiagnosticEntry) -> some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Text(entry.startedAt, format: .dateTime.year().month().day().hour().minute())
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Spacer(minLength: DesignSpacingTokens.sm)
            DesignInlineReferenceRow(
                titleKey: "analysis.electrical.mil.row_on",
                valueText: entry.milOnDistanceText
            )
            DesignInlineReferenceRow(
                titleKey: "analysis.electrical.mil.row_cleared",
                valueText: entry.sinceCodesClearedText
            )
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.sm)
        .accessibilityElement(children: .combine)
    }

    /// MIL 点灯距離有無に応じたバッジカラーです。
    private var statusBadgeColor: Color {
        section.hasPositiveMILOnDistance ? DesignColorTokens.warningPeakOrange : DesignColorTokens.accentCyan
    }
}
#endif
