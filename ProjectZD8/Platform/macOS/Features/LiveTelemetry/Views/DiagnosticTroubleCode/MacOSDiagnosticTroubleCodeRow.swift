#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 診断シートの左ペインに配置する故障コード 1 件分の選択行です。
///
/// 確定（赤）・保留（オレンジ）・永続（グレー）の色分けと等幅数字コードを表示します。
struct MacOSDiagnosticTroubleCodeRow: View {
    /// 表示対象の故障コードです。
    let code: DiagnosticTroubleCode
    /// 一覧内で現在選択されている行かどうかです。
    let isSelected: Bool
    /// 行がクリック・選択された時の通知先です。
    let onSelect: () -> Void

    /// 選択可能な故障コード行カードを描画します。
    ///
    /// 責務: コード番号・種別バッジ・メーカー固有表示・送信元 ECU ID を一覧行として整列します。
    var body: some View {
        let toneColor = MacOSDiagnosticTroubleCodeTonePalette.color(
            for: DiagnosticTroubleCodePresentation.tone(for: code.kind)
        )
        Button(action: onSelect) {
            rowContent(toneColor: toneColor)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("macos-dtc-row-\(code.kind.rawValue)-\(code.code)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// 行の内部コンテンツを構築します。
    ///
    /// 責務: 左端の色分けアクセント帯、コード番号、種別、メタ情報をカード状にレイアウトします。
    private func rowContent(toneColor: Color) -> some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        return HStack(spacing: DesignSpacingTokens.sm) {
            RoundedRectangle(cornerRadius: 2, style: DesignRadiusTokens.cornerStyle)
                .fill(toneColor)
                .frame(width: 4)

            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                headerLine(toneColor: toneColor)
                metadataLine
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, DesignSpacingTokens.sm)
        .padding(.vertical, DesignSpacingTokens.sm)
        .background(backgroundFill, in: shape)
        .overlay {
            shape.strokeBorder(borderColor, lineWidth: isSelected ? 1.5 : 1)
        }
        .contentShape(shape)
    }

    /// コード文字列と種別バッジを横並びにした見出し行です。
    ///
    /// 責務: 故障コード番号を等幅で強調し、種別に応じたバッジを添えます。
    private func headerLine(toneColor: Color) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text(code.code)
                .designNumericFont(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            DesignStatusCapsuleBadge(
                titleKey: DiagnosticTroubleCodePresentation.kindTitleKey(for: code.kind),
                foregroundColor: toneColor,
                backgroundColor: toneColor.opacity(0.14)
            )

            if !code.isStandardSAEJ2012 {
                DesignStatusCapsuleBadge(
                    titleKey: "telemetry.dtc.manufacturer_specific_badge",
                    foregroundColor: DesignColorTokens.warningPeakOrange,
                    backgroundColor: DesignColorTokens.warningPeakOrange.opacity(0.14)
                )
            }
        }
    }

    /// 系統区分と送信元 ECU CAN ID を示す補助行です。
    ///
    /// 責務: 送信元 ECU が識別されている場合のみ等幅 16 進 ID を表示します。
    private var metadataLine: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text(code.system.rawValue)
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)

            if let ecuIDText = DiagnosticTroubleCodePresentation.ecuCanIDText(code.ecuCanID) {
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey("telemetry.dtc.meta.ecu_id"))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textTertiary)
                    Text(ecuIDText)
                        .designNumericFont(DesignTypographyTokens.caption.weight(.medium))
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
        }
    }

    /// 選択状態に応じたカード背景色です。
    private var backgroundFill: Color {
        isSelected ? DesignColorTokens.accentCyan.opacity(0.12) : DesignColorTokens.backgroundElevated
    }

    /// 選択状態に応じた枠線色です。
    private var borderColor: Color {
        isSelected ? DesignColorTokens.accentCyan : DesignColorTokens.separatorSubtle
    }
}
#endif
