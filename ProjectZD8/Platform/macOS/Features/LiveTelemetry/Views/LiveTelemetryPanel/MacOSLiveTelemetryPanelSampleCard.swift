#if os(macOS)
import SwiftUI
import ZD8Domain

/// 詳細 PID の名称と単位付き現在値を示すカードです。タップまたは説明ボタンから PID 説明のポップオーバーを開きます。
struct MacOSLiveTelemetryPanelSampleCard: View {
    /// カードの最小高さ（pt）です。
    private static let cardMinHeight: CGFloat = 92

    /// 表示する PID サンプルです。
    let sample: OBDPIDSample
    /// 車種専用 PID かどうかです。単位の色を変えます。
    let isVehicleSpecific: Bool
    /// このカードの PID 説明を表示中かどうかです。
    let isShowingHelp: Bool
    /// PID 説明の表示要求を通知するクロージャです。
    let onHelpRequested: () -> Void
    /// PID 説明を閉じたことを通知するクロージャです。
    let onHelpDismissed: () -> Void

    /// 数値の整形に使う現在のロケールです。
    @Environment(\.locale) private var locale

    /// ピーク／注意値かどうかを共通ポリシーから取得します。
    private var isCaution: Bool {
        LiveTelemetryPanelContent.emphasis(for: sample) == .caution
    }

    /// 名称と説明ボタン、現在値と単位を縦に並べます。
    ///
    /// 責務: 1件の PID サンプルを注意強調・ヘルプ導線付きのカードへ描画します。
    var body: some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            headerRow
            valueRow
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, minHeight: Self.cardMinHeight, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
        .overlay {
            if isCaution {
                shape.strokeBorder(DesignColorTokens.warningPeakOrange.opacity(0.65), lineWidth: 1.5)
            }
        }
        .contentShape(shape)
        .onTapGesture(perform: onHelpRequested)
    }

    /// 名称、ピーク注意インジケータ、説明ボタンを横に並べます。
    private var headerRow: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey(sample.nameKey))
                .font(DesignTypographyTokens.footnote.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineLimit(2)
            Spacer(minLength: DesignSpacingTokens.xs)
            if isCaution {
                Text("telemetry.badge.peak_caution")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.warningPeakOrange)
                    .padding(.horizontal, DesignSpacingTokens.sm)
                    .padding(.vertical, 2)
                    .background(
                        DesignColorTokens.warningPeakOrange.opacity(0.14),
                        in: Capsule(style: DesignRadiusTokens.cornerStyle)
                    )
                    .lineLimit(1)
            }
            helpButton
        }
    }

    /// 等幅数字の現在値と単位を並べて表示します。
    private var valueRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.xs) {
            Text(verbatim: LiveTelemetrySampleFormatter().detailValueText(sample, locale: locale))
                .designNumericFont(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(isCaution ? DesignColorTokens.warningPeakOrange : DesignColorTokens.textPrimary)
            if !sample.unit.isEmpty {
                Text(verbatim: sample.unit)
                    .font(DesignTypographyTokens.kpiUnit)
                    .foregroundStyle(unitColor)
            }
        }
    }

    /// 単位文字列の表示色です。
    private var unitColor: Color {
        if isCaution {
            return DesignColorTokens.warningPeakOrange
        }
        return isVehicleSpecific ? DesignColorTokens.accentCyan : DesignColorTokens.textSecondary
    }

    /// PID 説明のポップオーバーを開くボタンです。
    private var helpButton: some View {
        Button(action: onHelpRequested) {
            Image(systemName: "info.circle")
                .font(DesignTypographyTokens.footnote)
        }
        .buttonStyle(.plain)
        .foregroundStyle(DesignColorTokens.textTertiary)
        .popover(isPresented: helpBinding) {
            MacOSLiveTelemetryPanelHelpPopover(content: LiveTelemetryPIDHelpContent(sample: sample))
        }
        .accessibilityLabel("telemetry.help.open")
    }

    /// ポップオーバーの表示状態です。閉じた時だけ通知します。
    private var helpBinding: Binding<Bool> {
        Binding(get: { isShowingHelp }, set: { isPresented in
            if !isPresented { onHelpDismissed() }
        })
    }
}
#endif
