#if os(macOS)
import SwiftUI

/// macOS のセッション詳細で、取得済みの走行KPI最大4指標を適応グリッドとして描画します。
///
/// 未取得（`nil`）の指標は受け取らず、取得済み項目のみを等幅数字で表示し、高温目安到達時のみオレンジで強調します。
struct MacOSConnectionSessionDetailKPIGrid: View {
    /// 表示対象の走行KPI項目一覧です。
    let items: [ConnectionSessionDrivingKPIItem]

    /// 既存ストレージ指標グリッドと揃えた適応カラムの走行KPIカード群を描画します。
    ///
    /// 責務: 取得済み KPI 項目群を `LazyVGrid` で整列し、各カードを統一デザインサーフェスで描画します。
    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 180), spacing: DesignSpacingTokens.md)],
            spacing: DesignSpacingTokens.md
        ) {
            ForEach(items) { item in
                kpiCard(item)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-history-kpi-grid")
    }

    /// 1 件の走行KPI指標カードを組み立てます。
    ///
    /// 責務: 指標タイトル・SF Symbol・等幅数値・単位をカード枠内に配置し、高温ピーク到達時のみオレンジで強調します。
    /// - Parameter item: 描画対象の走行KPI項目。
    /// - Returns: Design System 準拠の KPI カード View。
    private func kpiCard(_ item: ConnectionSessionDrivingKPIItem) -> some View {
        let accentColor = item.isHighlightedPeak
            ? DesignColorTokens.warningPeakOrange
            : DesignColorTokens.accentCyan
        let valueColor = item.isHighlightedPeak
            ? DesignColorTokens.warningPeakOrange
            : DesignColorTokens.textPrimary

        return VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack {
                Text(LocalizedStringKey(item.titleKey))
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Spacer(minLength: DesignSpacingTokens.xs)
                Image(systemName: item.systemImage)
                    .font(DesignTypographyTokens.callout)
                    .foregroundStyle(accentColor)
                    .accessibilityHidden(true)
            }

            HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.xs) {
                Text(verbatim: item.formattedValue)
                    .designNumericFont(DesignTypographyTokens.kpiValue)
                    .foregroundStyle(valueColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Text(verbatim: item.unit)
                    .font(DesignTypographyTokens.kpiUnit)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineLimit(1)
            }
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("macos-history-kpi-card-\(item.id)")
    }
}
#endif
