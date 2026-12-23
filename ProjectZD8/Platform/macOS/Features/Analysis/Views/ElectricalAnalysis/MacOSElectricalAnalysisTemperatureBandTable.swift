#if os(macOS)
import SwiftUI

/// 外気温帯別（低温・常温・高温）の始動最低電圧と走行充電電圧サマリーテーブルです。
struct MacOSElectricalAnalysisTemperatureBandTable: View {
    /// 外気温帯別の集計行一覧です。
    let rows: [ElectricalAnalysisPresentation.TemperatureBandRow]

    /// 外気温帯テーブルを描画します。
    ///
    /// 責務: 各温度帯のセッション数・始動最小/平均/最新電圧・走行平均電圧を等幅数字で整列表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey("analysis.electrical.temperature_band.table_title"))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)

            VStack(spacing: 0) {
                headerRow
                ForEach(rows) { row in
                    Divider().overlay(DesignColorTokens.separatorSubtle)
                    bandRow(row)
                }
            }
            .designSurface(.contentGrouped(cornerRadius: DesignRadiusTokens.standard))
        }
    }

    /// テーブル列見出し行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey("analysis.electrical.temperature_band.col_band"))
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(LocalizedStringKey("analysis.electrical.temperature_band.col_sessions"))
                .frame(width: 52, alignment: .trailing)
            Text(LocalizedStringKey("analysis.electrical.temperature_band.col_start_min"))
                .frame(width: 72, alignment: .trailing)
            Text(LocalizedStringKey("analysis.electrical.temperature_band.col_start_avg"))
                .frame(width: 72, alignment: .trailing)
            Text(LocalizedStringKey("analysis.electrical.temperature_band.col_start_latest"))
                .frame(width: 72, alignment: .trailing)
            Text(LocalizedStringKey("analysis.electrical.temperature_band.col_driving_avg"))
                .frame(width: 72, alignment: .trailing)
        }
        .font(DesignTypographyTokens.caption.weight(.semibold))
        .foregroundStyle(DesignColorTokens.textSecondary)
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.xs)
    }

    /// 1 温度帯分の集計行を構築します。
    ///
    /// 責務: 温度帯名と各電圧統計値を等幅フォントで 1 行に配置します。
    private func bandRow(_ row: ElectricalAnalysisPresentation.TemperatureBandRow) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey(row.bandTitleKey))
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: "\(row.sessionCount)")
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .frame(width: 52, alignment: .trailing)
            Text(verbatim: row.minimumStartingText ?? "--")
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
                .frame(width: 72, alignment: .trailing)
            Text(verbatim: row.averageStartingText ?? "--")
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .frame(width: 72, alignment: .trailing)
            Text(verbatim: row.latestStartingText ?? "--")
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .frame(width: 72, alignment: .trailing)
            Text(verbatim: row.averageDrivingText ?? "--")
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.accentCyan)
                .frame(width: 72, alignment: .trailing)
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.sm)
        .accessibilityElement(children: .combine)
    }
}
#endif
