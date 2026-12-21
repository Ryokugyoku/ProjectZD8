#if os(macOS)
import SwiftUI
import ZD8Domain

/// 1 件の進行中セッションを記録状態と自動更新経過時間で示すライブカードです。
struct MacOSConnectionHistoryActiveSessionCard: View {
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 表示する未終了セッションです。
    let session: ConnectionSession
    /// 右詳細ペインで現在選択中かどうかを示します。
    let isSelected: Bool
    /// 行選択時に呼ばれる操作です。
    let onSelect: () -> Void

    /// 車両名称を表示用文字列へ整形します。
    private var textFormatter: ConnectionHistorySessionTextFormatter {
        ConnectionHistorySessionTextFormatter(locale: locale)
    }

    /// 記録状態、車両、経過時間、開始時刻を描画します。
    ///
    /// 責務: 1 件の未終了セッションを接続中のライブカードへ配置し、選択状態を表現します。
    var body: some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        Button(action: onSelect) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Image(systemName: "waveform.path.ecg")
                    .font(DesignTypographyTokens.callout.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.connectedGreen)
                    .frame(
                        width: MacOSConnectionHistoryMetrics.rowIconSize,
                        height: MacOSConnectionHistoryMetrics.rowIconSize
                    )
                    .background(
                        DesignColorTokens.connectedGreen.opacity(0.14),
                        in: DesignRadiusTokens.shape(DesignRadiusTokens.standard)
                    )
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(textFormatter.vehicleName(session))
                        .font(DesignTypographyTokens.subheadline.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .lineLimit(1)
                    Text("history.active.recording")
                        .font(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.connectedGreen)
                }

                Spacer(minLength: DesignSpacingTokens.xs)

                VStack(alignment: .trailing, spacing: 2) {
                    Text(session.startedAt, style: .timer)
                        .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.connectedGreen)
                    Text(session.startedAt, format: .dateTime.hour().minute())
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
            .padding(.horizontal, DesignSpacingTokens.md)
            .padding(.vertical, DesignSpacingTokens.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected
                    ? DesignColorTokens.accentCyan.opacity(0.14)
                    : DesignColorTokens.connectedGreen.opacity(0.08),
                in: shape
            )
            .overlay {
                shape.strokeBorder(
                    isSelected
                        ? DesignColorTokens.accentCyan.opacity(0.45)
                        : DesignColorTokens.connectedGreen.opacity(0.28),
                    lineWidth: 1
                )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("macos-history-sidebar-session-\(session.id.rawValue.uuidString)")
    }
}
#endif
