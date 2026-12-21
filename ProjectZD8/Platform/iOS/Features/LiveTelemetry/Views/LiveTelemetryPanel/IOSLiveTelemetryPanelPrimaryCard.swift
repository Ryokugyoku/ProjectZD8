#if os(iOS)
import SwiftUI
import ZD8Domain

/// 主要 KPI の現在値を等幅数字で示すカードです。押すと PID 説明を開きます。
struct IOSLiveTelemetryPanelPrimaryCard: View {
    /// 表示する主要 PID サンプルです。
    let sample: OBDPIDSample
    /// 通常または注意範囲を示す強調種別です。
    let emphasis: LiveTelemetrySampleEmphasis
    /// PID 説明の表示要求を通知するクロージャです。
    let onHelp: () -> Void

    /// 数値の整形に使う現在のロケールです。
    @Environment(\.locale) private var locale

    /// 項目名、アイコン、等幅数字の現在値と単位、必要に応じた注意バッジを配置します。
    ///
    /// 責務: 1件の主要 PID サンプルを `DesignSurfaceStyle.contentCard` 上の大型 KPI カードへ描画します。
    var body: some View {
        let formatter = LiveTelemetrySampleFormatter()
        let isCaution = emphasis == .caution
        let shape = DesignRadiusTokens.shape(IOSLiveTelemetryPanelMetrics.primaryCardCornerRadius)
        Button(action: onHelp) {
            cardContent(formatter: formatter, isCaution: isCaution)
                .padding(IOSLiveTelemetryPanelMetrics.primaryCardPadding)
                .frame(maxWidth: .infinity, minHeight: IOSLiveTelemetryPanelMetrics.primaryCardMinHeight, alignment: .leading)
                .designSurface(.contentCard(cornerRadius: IOSLiveTelemetryPanelMetrics.primaryCardCornerRadius))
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

    /// カード内部の項目名・アイコン・数値・注意バッジを組み立てます。
    ///
    /// 責務: 強調状態に応じた配色でカード内部の縦方向レイアウトを構築します。
    /// - Parameters:
    ///   - formatter: ロケール対応の数値整形器。
    ///   - isCaution: 注意範囲として強調表示するかどうか。
    /// - Returns: カード内コンテンツ。
    private func cardContent(formatter: LiveTelemetrySampleFormatter, isCaution: Bool) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(alignment: .top, spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey(sample.nameKey))
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: DesignSpacingTokens.xs)
                Image(systemName: LiveTelemetrySampleSymbols.primarySymbol(for: sample.request))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(isCaution ? DesignColorTokens.warningPeakOrange : DesignColorTokens.accentCyan)
            }
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.xs) {
                Text(verbatim: formatter.primaryValueText(sample, locale: locale))
                    .designNumericFont(DesignTypographyTokens.kpiValue)
                    .foregroundStyle(isCaution ? DesignColorTokens.warningPeakOrange : DesignColorTokens.textPrimary)
                    .minimumScaleFactor(IOSLiveTelemetryPanelMetrics.primaryValueMinimumScale)
                    .lineLimit(1)
                if !sample.unit.isEmpty {
                    Text(verbatim: sample.unit)
                        .font(DesignTypographyTokens.kpiUnit)
                        .foregroundStyle(isCaution ? DesignColorTokens.warningPeakOrange : DesignColorTokens.textSecondary)
                        .lineLimit(1)
                }
            }
            if isCaution {
                cautionBadge
            }
        }
    }

    /// ピーク／注意値であることを示す小さな強調バッジです。
    private var cautionBadge: some View {
        Label("telemetry.badge.peak_caution", systemImage: "exclamationmark.triangle.fill")
            .font(DesignTypographyTokens.caption.weight(.semibold))
            .foregroundStyle(DesignColorTokens.warningPeakOrange)
            .padding(.horizontal, DesignSpacingTokens.sm)
            .padding(.vertical, 2)
            .background(DesignColorTokens.warningPeakOrange.opacity(0.12), in: Capsule())
    }
}
#endif
