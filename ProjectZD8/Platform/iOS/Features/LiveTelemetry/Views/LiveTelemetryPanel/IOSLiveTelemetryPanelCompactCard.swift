#if os(iOS)
import SwiftUI
import ZD8Domain

/// 補助 PID の名称と単位付き現在値を示す小型カードです。押すと PID 説明を開きます。
struct IOSLiveTelemetryPanelCompactCard: View {
    /// 表示する PID サンプルです。
    let sample: OBDPIDSample
    /// 車種専用 PID かどうかです。通常時の単位強調色を切り替えます。
    let isVehicleSpecific: Bool
    /// 通常または注意範囲を示す強調種別です。
    let emphasis: LiveTelemetrySampleEmphasis
    /// PID 説明の表示要求を通知するクロージャです。
    let onHelp: () -> Void

    /// 数値の整形に使う現在のロケールです。
    @Environment(\.locale) private var locale

    /// 名称、説明アイコン、等幅数字の現在値、単位を描画します。
    ///
    /// 責務: 1件の PID サンプルを `DesignSurfaceStyle.contentCard` 上の小型カードへ描画します。
    var body: some View {
        let formatter = LiveTelemetrySampleFormatter()
        let isCaution = emphasis == .caution
        let shape = DesignRadiusTokens.shape(IOSLiveTelemetryPanelMetrics.compactCardCornerRadius)
        Button(action: onHelp) {
            cardContent(formatter: formatter, isCaution: isCaution)
                .padding(IOSLiveTelemetryPanelMetrics.compactCardPadding)
                .frame(maxWidth: .infinity, minHeight: IOSLiveTelemetryPanelMetrics.compactCardMinHeight, alignment: .leading)
                .designSurface(.contentCard(cornerRadius: IOSLiveTelemetryPanelMetrics.compactCardCornerRadius))
                .overlay {
                    if isCaution {
                        shape.strokeBorder(DesignColorTokens.warningPeakOrange, lineWidth: 1.5)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey(sample.nameKey)))
        .accessibilityValue(Text(verbatim: formatter.detailValueWithUnitText(sample, locale: locale)))
    }

    /// 小型カード内の項目名と数値行を組み立てます。
    ///
    /// 責務: 注意強調の有無に応じた配色で小型カード内の縦方向レイアウトを構築します。
    /// - Parameters:
    ///   - formatter: ロケール対応の数値整形器。
    ///   - isCaution: 注意範囲として強調表示するかどうか。
    /// - Returns: 小型カード内コンテンツ。
    private func cardContent(formatter: LiveTelemetrySampleFormatter, isCaution: Bool) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(alignment: .top, spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey(sample.nameKey))
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: DesignSpacingTokens.xs)
                Image(systemName: isCaution ? "exclamationmark.triangle.fill" : "info.circle")
                    .foregroundStyle(isCaution ? DesignColorTokens.warningPeakOrange : DesignColorTokens.textTertiary)
            }
            HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.xs) {
                Text(verbatim: formatter.detailValueText(sample, locale: locale))
                    .designNumericFont(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(isCaution ? DesignColorTokens.warningPeakOrange : DesignColorTokens.textPrimary)
                if !sample.unit.isEmpty {
                    Text(verbatim: sample.unit)
                        .font(DesignTypographyTokens.kpiUnit)
                        .foregroundStyle(unitColor(isCaution: isCaution))
                }
            }
        }
    }

    /// 単位文字列の色を返します。
    ///
    /// 責務: 注意強調・車種専用・標準 PID の順で単位ラベルの表示色を選択します。
    /// - Parameter isCaution: 注意範囲かどうか。
    /// - Returns: 適用する `DesignColorTokens` の色。
    private func unitColor(isCaution: Bool) -> Color {
        if isCaution {
            return DesignColorTokens.warningPeakOrange
        }
        return isVehicleSpecific ? DesignColorTokens.accentCyan : DesignColorTokens.textSecondary
    }
}
#endif
