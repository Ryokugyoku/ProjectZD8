#if os(iOS)
import SwiftUI

/// iPhone のセッション詳細で、走行KPI（最高回転数・最高速度・最高油温・最高水温）を適応2列グリッドで表示します。
///
/// 未取得指標（`nil`）は 0 埋めせずに除外された項目だけを描画し、高温目安到達時のみオレンジ強調を適用します。
struct IOSConnectionSessionDetailKPICard: View {
    /// 表示対象の走行KPI項目一覧です。
    let items: [ConnectionSessionDrivingKPIItem]

    /// Dynamic Type の現在サイズです。
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// 走行KPI項目を適応グリッドで描画します。
    ///
    /// 責務: 取得済みKPI項目を等幅数字・単位・アイコン付きのタイルとして並べ、拡大文字サイズ時は1列へ折り返します。
    var body: some View {
        LazyVGrid(columns: gridColumns, alignment: .leading, spacing: DesignSpacingTokens.sm) {
            ForEach(items) { item in
                kpiTile(item)
            }
        }
        .padding(.vertical, DesignSpacingTokens.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-history-kpi-card")
    }

    /// 画面幅と Dynamic Type に応じたグリッド列定義です。
    private var gridColumns: [GridItem] {
        if dynamicTypeSize.isAccessibilitySize {
            return [GridItem(.flexible(), spacing: DesignSpacingTokens.sm, alignment: .top)]
        }
        return [GridItem(.adaptive(minimum: 140), spacing: DesignSpacingTokens.sm, alignment: .top)]
    }

    /// 1件の走行KPIタイルを構築します。
    ///
    /// 責務: 見出しキー・SF Symbol・等幅数字の値と単位・高温ピーク強調枠線を組み合わせて描画します。
    /// - Parameter item: 表示する走行KPI項目。
    /// - Returns: 1指標分のタイル View。
    private func kpiTile(_ item: ConnectionSessionDrivingKPIItem) -> some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        let accentColor = item.isHighlightedPeak
            ? DesignColorTokens.warningPeakOrange
            : DesignColorTokens.accentCyan
        let valueColor = item.isHighlightedPeak
            ? DesignColorTokens.warningPeakOrange
            : DesignColorTokens.textPrimary
        let unitColor = item.isHighlightedPeak
            ? DesignColorTokens.warningPeakOrange
            : DesignColorTokens.textSecondary
        let borderColor = item.isHighlightedPeak
            ? DesignColorTokens.warningPeakOrange
            : DesignColorTokens.separatorSubtle

        return VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            tileHeader(titleKey: item.titleKey, systemImage: item.systemImage, iconColor: accentColor)
            tileValueRow(item, valueColor: valueColor, unitColor: unitColor)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(DesignSpacingTokens.md)
        .background(DesignColorTokens.backgroundGrouped, in: shape)
        .overlay {
            shape.strokeBorder(borderColor, lineWidth: item.isHighlightedPeak ? 1.5 : 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("ios-history-kpi-item-\(item.id)")
    }

    /// タイル上部の見出しと指標アイコン行を構築します。
    ///
    /// 責務: ローカライズキーで見出しを描画し、右端に指標アイコンを添えます。
    /// - Parameters:
    ///   - titleKey: 見出しのローカライズキー。
    ///   - systemImage: SF Symbol 名。
    ///   - iconColor: アイコンの強調色。
    /// - Returns: 見出し行 View。
    private func tileHeader(titleKey: String, systemImage: String, iconColor: Color) -> some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: DesignSpacingTokens.xs)
            Image(systemName: systemImage)
                .font(DesignTypographyTokens.footnote.weight(.semibold))
                .foregroundStyle(iconColor)
                .accessibilityHidden(true)
        }
    }

    /// タイル下部の等幅数値と単位行を構築します。
    ///
    /// 責務: 整形済み数値と単位をベースライン揃えで配置し、狭い幅では縮小してクリップを防ぎます。
    /// - Parameters:
    ///   - item: 表示する走行KPI項目。
    ///   - valueColor: 数値テキストの色。
    ///   - unitColor: 単位テキストの色。
    /// - Returns: 数値と単位の行 View。
    private func tileValueRow(
        _ item: ConnectionSessionDrivingKPIItem,
        valueColor: Color,
        unitColor: Color
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.xs) {
            Text(verbatim: item.formattedValue)
                .designNumericFont(DesignTypographyTokens.kpiValue)
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if !item.unit.isEmpty {
                Text(verbatim: item.unit)
                    .font(DesignTypographyTokens.kpiUnit)
                    .foregroundStyle(unitColor)
                    .lineLimit(1)
            }
        }
    }
}
#endif
