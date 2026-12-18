#if os(iOS)
import SwiftUI

/// iPhone の解析の「交通規制との照合」の一覧の 1 行です。判定の文言・時刻・数値を示し、選ぶとその区間を地図とグラフで示します。
struct IOSSessionLogAnalysisRoadRegulationRow: View {
    /// 表示する行です。
    let row: SessionRoadRegulationReviewRow
    /// この行が選ばれている時に `true` です。
    let isSelected: Bool
    /// この行の選択を送出します。
    let onSelect: () -> Void

    /// 行をボタンとして描画します。
    ///
    /// 責務: 色見本と記号・判定の文言・時刻と数値を並べ、選ばれている行は枠をシアンにします。
    var body: some View {
        Button(action: onSelect) {
            HStack(alignment: .top, spacing: IOSRoadRegulationReviewMetrics.rowSpacing) {
                marker
                VStack(alignment: .leading, spacing: IOSRoadRegulationReviewMetrics.rowSpacing) {
                    Text(LocalizedStringKey(row.titleKey))
                        .font(DesignTypographyTokens.subheadline.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    details
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textTertiary)
                    .padding(.top, 2)
                    .accessibilityHidden(true)
            }
            .padding(IOSRoadRegulationReviewMetrics.rowPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DesignColorTokens.backgroundSecondary, in: shape)
            .overlay { shape.stroke(borderColor, lineWidth: borderWidth) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("analysis.road_regulation.row.show_on_map"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("ios-analysis-road-regulation-row-\(row.id)")
    }

    /// 行の枠の形です。
    private var shape: RoundedRectangle {
        DesignRadiusTokens.shape(IOSRoadRegulationReviewMetrics.rowCornerRadius)
    }

    /// 枠の色です。選ばれている行はアクセントのシアンにします。
    private var borderColor: Color {
        isSelected ? DesignColorTokens.accentCyan : DesignColorTokens.separatorSubtle
    }

    /// 枠の太さです。選ばれている行は太くします。
    private var borderWidth: CGFloat {
        isSelected ? IOSRoadRegulationReviewMetrics.selectedBorderWidth : IOSRoadRegulationReviewMetrics.rowBorderWidth
    }

    /// 結果の色見本と記号です。
    private var marker: some View {
        HStack(spacing: IOSRoadRegulationReviewMetrics.rowSpacing) {
            Circle()
                .fill(row.category.color)
                .frame(width: IOSRoadRegulationReviewMetrics.swatchSize, height: IOSRoadRegulationReviewMetrics.swatchSize)
            Image(systemName: row.systemImage)
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(row.category.color)
        }
        .accessibilityHidden(true)
    }

    /// 時刻と数値の行です。
    private var details: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: IOSRoadRegulationReviewMetrics.rowPadding) {
                timeText
                figures
            }
            VStack(alignment: .leading, spacing: IOSRoadRegulationReviewMetrics.rowSpacing / 2) {
                timeText
                figures
            }
        }
        .designNumericFont(DesignTypographyTokens.caption)
        .foregroundStyle(DesignColorTokens.textSecondary)
    }

    /// 区間の時刻の文字です。
    private var timeText: some View {
        Text(verbatim: row.timeText)
    }

    /// 解決済みの数値の文字を横に並べます。
    private var figures: some View {
        HStack(spacing: IOSRoadRegulationReviewMetrics.rowPadding) {
            ForEach(Array(row.figureTexts.enumerated()), id: \.offset) { _, text in
                Text(verbatim: text)
            }
        }
    }
}
#endif
