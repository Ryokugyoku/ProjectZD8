#if os(macOS)
import SwiftUI
import ZD8Domain

/// 主要 PID の現在値を示す KPI カードです。タップまたは説明ボタンから PID 説明のポップオーバーを開きます。
struct MacOSLiveTelemetryPanelPrimaryCard: View {
    /// カードの最小高さ（pt）です。
    private static let cardMinHeight: CGFloat = 112

    /// 表示する主要 PID サンプルです。
    let sample: OBDPIDSample
    /// このカードの PID 説明を表示中かどうかです。
    let isShowingHelp: Bool
    /// PID 説明の表示要求を通知するクロージャです。
    let onHelpRequested: () -> Void
    /// PID 説明を閉じたことを通知するクロージャです。
    let onHelpDismissed: () -> Void

    /// 数値の整形に使う現在のロケールです。
    @Environment(\.locale) private var locale

    /// ピーク／注意値かどうかを共通ポリシーから取得します。
    private var emphasis: LiveTelemetrySampleEmphasis {
        LiveTelemetryPanelContent.emphasis(for: sample)
    }

    /// ピーク注意強調を適用すべきかどうかです。
    private var isCaution: Bool {
        emphasis == .caution
    }

    /// 上段の名称・注意バッジ／シンボル・説明ボタンと、下段の等幅 KPI 数値・単位を縦に並べます。
    ///
    /// 責務: 1件の主要 PID サンプルを注意強調・ヘルプ導線付きの KPI カードへ描画します。
    var body: some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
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

    /// 名称、注意バッジまたは KPI アイコン、説明ボタンを横に並べます。
    private var headerRow: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey(sample.nameKey))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineLimit(2)
            Spacer(minLength: DesignSpacingTokens.xs)
            if isCaution {
                cautionBadge
            } else {
                Image(systemName: LiveTelemetrySampleSymbols.primarySymbol(for: sample.request))
                    .font(DesignTypographyTokens.callout.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .accessibilityHidden(true)
            }
            helpButton
        }
    }

    /// 数値と単位のベースラインを揃えて表示します。
    private var valueRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.xs) {
            Text(verbatim: LiveTelemetrySampleFormatter().primaryValueText(sample, locale: locale))
                .designNumericFont(DesignTypographyTokens.kpiValue)
                .foregroundStyle(isCaution ? DesignColorTokens.warningPeakOrange : DesignColorTokens.textPrimary)
            if !sample.unit.isEmpty {
                Text(verbatim: sample.unit)
                    .font(DesignTypographyTokens.kpiUnit)
                    .foregroundStyle(isCaution ? DesignColorTokens.warningPeakOrange : DesignColorTokens.textSecondary)
            }
        }
    }

    /// 注意範囲に入った KPI に表示するオレンジ色のバッジです。
    private var cautionBadge: some View {
        Text("telemetry.badge.peak_caution")
            .font(DesignTypographyTokens.caption.weight(.semibold))
            .foregroundStyle(DesignColorTokens.warningPeakOrange)
            .padding(.horizontal, DesignSpacingTokens.sm)
            .padding(.vertical, DesignSpacingTokens.xs)
            .background(
                DesignColorTokens.warningPeakOrange.opacity(0.14),
                in: Capsule(style: DesignRadiusTokens.cornerStyle)
            )
            .lineLimit(1)
    }

    /// PID 説明のポップオーバーを開くボタンです。
    private var helpButton: some View {
        Button(action: onHelpRequested) {
            Image(systemName: "info.circle")
                .font(DesignTypographyTokens.subheadline)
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
