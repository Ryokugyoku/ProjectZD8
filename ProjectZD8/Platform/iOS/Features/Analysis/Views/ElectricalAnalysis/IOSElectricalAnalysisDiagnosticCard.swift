#if os(iOS)
import SwiftUI

/// MIL 点灯距離（`01/21`）・DTC 消去後距離（`01/31`）の取得範囲内履歴カードです。
struct IOSElectricalAnalysisDiagnosticCard: View {
    /// MIL 点灯／消去後距離セクションです。
    let section: ElectricalAnalysisPresentation.DiagnosticDistanceSection
    /// 算出根拠インスペクターを開くコールバックです。
    let onOpenInspector: () -> Void
    /// 環境ロケールです。
    @Environment(\.locale) private var locale

    /// 取得範囲内の MIL 点灯・消去後距離サマリーとセッション履歴を描画します。
    ///
    /// 責務: 未取得 `nil` を `"--"` として保ちつつ、観測状態の透明性を確保します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            statusBanner
            summaryGrid
            if !section.entries.isEmpty {
                entriesList
            }
        }
        .padding(IOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-electrical-diagnostic-card")
    }

    /// タイトルおよび算出根拠 `ⓘ` ボタンの上段行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey("analysis.electrical.diagnostic_distance.title"))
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

    /// 観測状態ステータス行です。
    private var statusBanner: some View {
        let tint = section.hasPositiveMILOnDistance
            ? DesignColorTokens.warningPeakOrange
            : DesignColorTokens.textSecondary
        return HStack(spacing: DesignSpacingTokens.xs) {
            Image(systemName: section.hasPositiveMILOnDistance ? "exclamationmark.circle" : "checkmark.circle")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(section.statusKey))
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(tint)
        }
    }

    /// 最新・最大 MIL 点灯距離および最新消去後距離の 3 列タイルです。
    private var summaryGrid: some View {
        LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())],
            spacing: IOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.electrical.mil.latest_on",
                valueText: section.latestMILOnDistanceText
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.electrical.mil.max_on",
                valueText: section.maximumMILOnDistanceText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.electrical.mil.latest_cleared",
                valueText: section.latestClearedDistanceText
            )
        }
    }

    /// セッション単位の MIL / 消去後距離履歴リストです。
    private var entriesList: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Divider().overlay(DesignColorTokens.separatorSubtle)
            ForEach(section.entries.prefix(10)) { entry in
                HStack(spacing: DesignSpacingTokens.sm) {
                    Text(entry.startedAt, format: Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale))
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    Spacer(minLength: 0)
                    Text(verbatim: "MIL: \(entry.milOnDistanceText)")
                        .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    Text(verbatim: "CLR: \(entry.sinceCodesClearedText)")
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
#endif
