#if os(iOS)
import SwiftUI
import ZD8Domain

/// 故障コード（DTC）一覧の 1 行を描画し、タップで解説およびフリーズフレーム詳細を展開する部品です。
struct IOSDiagnosticTroubleCodeRow: View {
    /// 表示する故障コードです。
    let code: DiagnosticTroubleCode
    /// スナップショットに付属する Service 02 フリーズフレームです（未取得時は `nil`）。
    let freezeFrame: FreezeFrameSnapshot?
    /// 現在詳細を展開しているかどうかです。
    let isExpanded: Bool
    /// 行タップ時に展開状態の切り替えを通知するクロージャです。
    let onToggle: () -> Void

    /// コード概要ヘッダーと展開時の詳細ビューを描画します。
    ///
    /// 責務: 種別色分け・等幅コード・ECU ID・開閉シェブロンを並べ、展開時に詳細部品を接続します。
    var body: some View {
        let tone = DiagnosticTroubleCodePresentation.tone(for: code.kind)
        let toneColor = DiagnosticTroubleCodePresentation.color(for: tone)
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Button(action: onToggle) {
                headerContent(toneColor: toneColor)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("ios-dtc-row-\(code.kind.rawValue)-\(code.code)")

            if isExpanded {
                Divider()
                IOSDiagnosticTroubleCodeDetailView(code: code, freezeFrame: freezeFrame)
            }
        }
        .padding(.vertical, DesignSpacingTokens.xs)
    }

    /// 故障コード行のヘッダー部分を描画します。
    ///
    /// 責務: 色分けインジケータ、等幅 DTC コード、種別・メーカー固有バッジ、CAN ID、開閉矢印を配置します。
    /// - Parameter toneColor: 種別トーンに対応する表示色。
    /// - Returns: タップ領域として機能するヘッダービュー。
    private func headerContent(toneColor: Color) -> some View {
        HStack(spacing: DesignSpacingTokens.md) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(toneColor)
                .frame(width: 4, height: 36)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                HStack(spacing: DesignSpacingTokens.sm) {
                    Text(code.code)
                        .font(.system(.headline, design: .monospaced).weight(.bold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    kindBadge(toneColor: toneColor)
                    if !code.isStandardSAEJ2012 {
                        manufacturerBadge
                    }
                }
                if let canIDText = DiagnosticTroubleCodePresentation.ecuCanIDText(code.ecuCanID) {
                    ecuMetadataLine(canIDText: canIDText)
                }
            }

            Spacer(minLength: DesignSpacingTokens.xs)

            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textTertiary)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
    }

    /// 故障コード種別（確定・保留・永続）を示すカプセルバッジです。
    ///
    /// 責務: 規定の種別色を用いた小バッジで Service 03 / 07 / 0A を識別表示します。
    /// - Parameter toneColor: 種別に対応するアクセント色。
    /// - Returns: 種別バッジビュー。
    private func kindBadge(toneColor: Color) -> some View {
        DesignStatusCapsuleBadge(
            titleKey: DiagnosticTroubleCodePresentation.kindTitleKey(for: code.kind),
            foregroundColor: toneColor,
            backgroundColor: toneColor.opacity(0.14),
            horizontalPadding: DesignSpacingTokens.sm,
            verticalPadding: 3
        )
    }

    /// メーカー固有・予約領域コードを示す警告色カプセルバッジです。
    private var manufacturerBadge: some View {
        DesignStatusCapsuleBadge(
            titleKey: "telemetry.dtc.manufacturer_specific_badge",
            foregroundColor: DesignColorTokens.warningPeakOrange,
            backgroundColor: DesignColorTokens.warningPeakOrange.opacity(0.14),
            horizontalPadding: DesignSpacingTokens.sm,
            verticalPadding: 3
        )
    }

    /// 送信元 ECU の CAN ID を等幅フォントで表示する補助行です。
    ///
    /// 責務: `ATH1` 有効時に識別された送信元 ECU ID を明確に表示します。
    /// - Parameter canIDText: `"0x7E8"` 形式の CAN ID 文字列。
    /// - Returns: ECU ID 補助行。
    private func ecuMetadataLine(canIDText: String) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey("telemetry.dtc.meta.ecu_id"))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Text(canIDText)
                .font(.system(.caption, design: .monospaced).weight(.medium))
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }
}
#endif
