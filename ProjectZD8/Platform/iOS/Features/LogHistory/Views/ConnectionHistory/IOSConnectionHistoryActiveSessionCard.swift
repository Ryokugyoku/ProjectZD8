#if os(iOS)
import SwiftUI
import ZD8Domain

/// 1件の進行中セッションを記録状態と自動更新の経過時間で示す行カードです。
struct IOSConnectionHistoryActiveSessionCard: View {
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 表示する未終了セッションです。
    let session: ConnectionSession

    /// 車両名称と短縮IDを整形します。
    private var textFormatter: ConnectionHistorySessionTextFormatter {
        ConnectionHistorySessionTextFormatter(locale: locale)
    }

    /// 記録状態、車両、開始時刻、経過時間を描画します。
    ///
    /// 責務: 1件の未終了セッションを接続中グリーンと等幅タイマーで配置します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            HStack(spacing: DesignSpacingTokens.md) {
                Image(systemName: "waveform.path.ecg")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.connectedGreen)
                    .frame(width: 40, height: 40)
                    .background(
                        DesignColorTokens.connectedGreen.opacity(0.14),
                        in: Circle()
                    )
                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    Text(textFormatter.vehicleName(session))
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    Text("history.active.recording")
                        .font(DesignTypographyTokens.caption.weight(.bold))
                        .foregroundStyle(DesignColorTokens.connectedGreen)
                }
                Spacer(minLength: 0)
                Text(session.startedAt, style: .timer)
                    .designNumericFont(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.connectedGreen)
                    .accessibilityLabel(Text("history.active.elapsed"))
            }
            HStack {
                IOSConnectionHistoryLabeledDate(titleKey: "history.started", date: session.startedAt)
                Spacer(minLength: 0)
                Text(textFormatter.shortID(session.id))
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
        .padding(.vertical, DesignSpacingTokens.xs)
    }
}
#endif
