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
    /// 実験的（`.experimental`）PID の暫定生値と HEX バイト列を表示するかどうかです。
    let showsExperimentalPIDs: Bool
    /// このカードの PID 説明を表示中かどうかです。
    let isShowingHelp: Bool
    /// PID 説明の表示要求を通知するクロージャです。
    let onHelpRequested: () -> Void
    /// PID 説明を閉じたことを通知するクロージャです。
    let onHelpDismissed: () -> Void

    /// 数値の整形に使う現在のロケールです。
    @Environment(\.locale) private var locale

    /// 詳細サンプルカードを生成します。
    ///
    /// 責務: サンプル値・車種専用フラグ・実験 PID 表示設定・説明表示状態・コールバックを保持します。
    init(
        sample: OBDPIDSample,
        isVehicleSpecific: Bool,
        showsExperimentalPIDs: Bool = false,
        isShowingHelp: Bool,
        onHelpRequested: @escaping () -> Void,
        onHelpDismissed: @escaping () -> Void
    ) {
        self.sample = sample
        self.isVehicleSpecific = isVehicleSpecific
        self.showsExperimentalPIDs = showsExperimentalPIDs
        self.isShowingHelp = isShowingHelp
        self.onHelpRequested = onHelpRequested
        self.onHelpDismissed = onHelpDismissed
    }

    /// ピーク／注意値かどうかを共通ポリシーから取得します。
    private var isCaution: Bool {
        LiveTelemetryPanelContent.emphasis(for: sample) == .caution
    }

    /// 実験的表示仕様を現在ロケールと設定から生成します。
    private var experimentalPresentation: LiveTelemetrySampleExperimentalPresentation {
        LiveTelemetrySampleExperimentalPresentation(
            sample: sample,
            showsExperimentalPIDs: showsExperimentalPIDs,
            locale: locale
        )
    }

    /// 名称と説明ボタン、現在値と単位を縦に並べます。
    ///
    /// 責務: 1件の PID サンプルを注意強調・実験的表示・ヘルプ導線付きのカードへ描画します。
    var body: some View {
        let presentation = experimentalPresentation
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            headerRow(presentation: presentation)
            valueRow(presentation: presentation)
            if let hexText = presentation.rawPayloadHexText {
                hexRow(labelKey: presentation.hexLabelKey, hexText: hexText)
            }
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

    /// 名称、実験バッジ・ピーク注意インジケータ、説明ボタンを横に並べます。
    ///
    /// 責務: サンプル名称と状態バッジおよび説明ボタンを上段行に整列します。
    private func headerRow(presentation: LiveTelemetrySampleExperimentalPresentation) -> some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey(sample.nameKey))
                .font(DesignTypographyTokens.footnote.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineLimit(2)
            Spacer(minLength: DesignSpacingTokens.xs)
            if presentation.showsExperimentalBadge {
                DesignStatusCapsuleBadge(
                    titleKey: presentation.badgeTitleKey,
                    foregroundColor: DesignColorTokens.warningPeakOrange,
                    backgroundColor: DesignColorTokens.warningPeakOrange.opacity(0.14),
                    horizontalPadding: DesignSpacingTokens.sm
                )
            }
            if isCaution {
                DesignStatusCapsuleBadge(
                    titleKey: "telemetry.badge.peak_caution",
                    foregroundColor: DesignColorTokens.warningPeakOrange,
                    backgroundColor: DesignColorTokens.warningPeakOrange.opacity(0.14),
                    horizontalPadding: DesignSpacingTokens.sm
                )
            }
            helpButton
        }
    }

    /// 等幅数字の現在値と単位を並べて表示します。
    ///
    /// 責務: 暫定生値を含む整形数値と単位を視認性の高い等幅数字で配置します。
    private func valueRow(presentation: LiveTelemetrySampleExperimentalPresentation) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.xs) {
            Text(verbatim: presentation.detailValueText)
                .designNumericFont(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(isCaution ? DesignColorTokens.warningPeakOrange : DesignColorTokens.textPrimary)
            if !presentation.unitText.isEmpty {
                Text(verbatim: presentation.unitText)
                    .font(DesignTypographyTokens.kpiUnit)
                    .foregroundStyle(unitColor)
            }
        }
    }

    /// 16進 HEX バイト列の控えめな表示行です。
    ///
    /// 責務: `HEX` ラベルと等幅フォントのバイト列文字列を1行で描画します。
    private func hexRow(labelKey: String, hexText: String) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey(labelKey))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
            Text(verbatim: hexText)
                .designNumericFont(DesignTypographyTokens.caption.monospaced())
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineLimit(1)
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
