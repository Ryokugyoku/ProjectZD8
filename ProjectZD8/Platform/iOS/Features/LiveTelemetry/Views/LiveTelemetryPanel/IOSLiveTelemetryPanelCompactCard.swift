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
    /// 実験的（`.experimental`）PID の暫定生値と HEX バイト列を表示するかどうかです。
    let showsExperimentalPIDs: Bool
    /// PID 説明の表示要求を通知するクロージャです。
    let onHelp: () -> Void

    /// 数値の整形に使う現在のロケールです。
    @Environment(\.locale) private var locale

    /// 小型カードを生成します。
    ///
    /// 責務: サンプル値・車種専用フラグ・強調種別・実験 PID 表示設定・説明通知を保持します。
    init(
        sample: OBDPIDSample,
        isVehicleSpecific: Bool,
        emphasis: LiveTelemetrySampleEmphasis,
        showsExperimentalPIDs: Bool = false,
        onHelp: @escaping () -> Void
    ) {
        self.sample = sample
        self.isVehicleSpecific = isVehicleSpecific
        self.emphasis = emphasis
        self.showsExperimentalPIDs = showsExperimentalPIDs
        self.onHelp = onHelp
    }

    /// 名称、説明アイコン、等幅数字の現在値、単位を描画します。
    ///
    /// 責務: 1件の PID サンプルを `DesignSurfaceStyle.contentCard` 上の小型カードへ描画します。
    var body: some View {
        let presentation = LiveTelemetrySampleExperimentalPresentation(
            sample: sample,
            showsExperimentalPIDs: showsExperimentalPIDs,
            locale: locale
        )
        let isCaution = emphasis == .caution
        let shape = DesignRadiusTokens.shape(IOSLiveTelemetryPanelMetrics.compactCardCornerRadius)
        Button(action: onHelp) {
            cardContent(presentation: presentation, isCaution: isCaution)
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
        .accessibilityValue(Text(verbatim: presentation.accessibilityValueText))
    }

    /// 小型カード内の項目名と数値行を組み立てます。
    ///
    /// 責務: 注意強調と実験的表示の有無に応じた配色で小型カード内の縦方向レイアウトを構築します。
    /// - Parameters:
    ///   - presentation: 実験的バッジ・整形数値・HEX 文字列の表示仕様。
    ///   - isCaution: 注意範囲として強調表示するかどうか。
    /// - Returns: 小型カード内コンテンツ。
    private func cardContent(
        presentation: LiveTelemetrySampleExperimentalPresentation,
        isCaution: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(alignment: .top, spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey(sample.nameKey))
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: DesignSpacingTokens.xs)
                if presentation.showsExperimentalBadge {
                    DesignStatusCapsuleBadge(
                        titleKey: presentation.badgeTitleKey,
                        foregroundColor: DesignColorTokens.warningPeakOrange,
                        backgroundColor: DesignColorTokens.warningPeakOrange.opacity(0.14),
                        horizontalPadding: DesignSpacingTokens.sm
                    )
                }
                Image(systemName: isCaution ? "exclamationmark.triangle.fill" : "info.circle")
                    .foregroundStyle(isCaution ? DesignColorTokens.warningPeakOrange : DesignColorTokens.textTertiary)
            }
            HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.xs) {
                Text(verbatim: presentation.detailValueText)
                    .designNumericFont(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(isCaution ? DesignColorTokens.warningPeakOrange : DesignColorTokens.textPrimary)
                if !presentation.unitText.isEmpty {
                    Text(verbatim: presentation.unitText)
                        .font(DesignTypographyTokens.kpiUnit)
                        .foregroundStyle(unitColor(isCaution: isCaution))
                }
            }
            if let hexText = presentation.rawPayloadHexText {
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey(presentation.hexLabelKey))
                        .font(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.warningPeakOrange)
                    Text(verbatim: hexText)
                        .designNumericFont(DesignTypographyTokens.caption.monospaced())
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .lineLimit(1)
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
