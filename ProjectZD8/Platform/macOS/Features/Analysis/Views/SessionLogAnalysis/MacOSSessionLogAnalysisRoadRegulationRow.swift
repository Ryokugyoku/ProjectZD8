#if os(macOS)
import SwiftUI

/// macOS の「交通規制との照合」の一覧の 1 行です。選ぶと、その区間を地図とグラフで示す操作を送出します。
struct MacOSSessionLogAnalysisRoadRegulationRow: View {
    /// 表示する行です。
    let row: SessionRoadRegulationReviewRow
    /// この行が選ばれている時に `true` です。
    let isSelected: Bool
    /// 行を選んだことを送出します。
    let onSelect: (SessionRoadRegulationReviewRow) -> Void

    /// 色見本・アイコン・判定の文言・時刻と数値を 1 つのボタンとして描画します。
    ///
    /// 責務: 行の値を描き、押されたら行を送出し、選ばれている時は枠をシアンにします。
    var body: some View {
        Button { onSelect(row) } label: {
            HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
                marker
                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey(row.titleKey))
                        .font(DesignTypographyTokens.subheadline.weight(.medium))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    details
                }
                Spacer(minLength: DesignSpacingTokens.xs)
                Image(systemName: "chevron.right")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textTertiary)
                    .padding(.top, 2)
                    .accessibilityHidden(true)
            }
            .padding(DesignSpacingTokens.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(rowShape.fill(DesignColorTokens.backgroundSecondary))
            .overlay { rowShape.strokeBorder(borderColor, lineWidth: borderWidth) }
            .contentShape(rowShape)
        }
        .buttonStyle(.plain)
        .help("analysis.road_regulation.row.show_on_map")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("macos-analysis-road-regulation-row-\(row.id)")
    }

    /// 結果の色の丸とアイコンです。
    private var marker: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Circle()
                .fill(row.category.color)
                .frame(
                    width: MacOSRoadRegulationReviewMetrics.swatchSize,
                    height: MacOSRoadRegulationReviewMetrics.swatchSize
                )
            Image(systemName: row.systemImage)
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(row.category.color)
        }
        .padding(.top, 2)
        .accessibilityHidden(true)
    }

    /// 時刻と数値の文字を折り返し可能に並べます。
    private var details: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text(verbatim: row.timeText)
            ForEach(Array(row.figureTexts.enumerated()), id: \.offset) { _, text in
                Text(verbatim: text)
            }
        }
        .designNumericFont(DesignTypographyTokens.caption)
        .foregroundStyle(DesignColorTokens.textSecondary)
        .lineLimit(2)
    }

    /// 行の角丸の形です。
    private var rowShape: RoundedRectangle {
        DesignRadiusTokens.shape(DesignRadiusTokens.md)
    }

    /// 枠線の色です。選ばれている時はシアンにします。
    private var borderColor: Color {
        isSelected ? DesignColorTokens.accentCyan : DesignColorTokens.separator
    }

    /// 枠線の太さ（pt）です。選ばれている時は強調します。
    private var borderWidth: CGFloat {
        isSelected ? MacOSRoadRegulationReviewMetrics.selectedBorderWidth : MacOSRoadRegulationReviewMetrics.borderWidth
    }
}
#endif
