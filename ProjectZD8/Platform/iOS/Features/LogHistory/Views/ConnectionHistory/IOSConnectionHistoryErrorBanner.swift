#if os(iOS)
import SwiftUI

/// `ConnectionHistoryErrorBanner` の内容を非破壊バナー行として描画します。
struct IOSConnectionHistoryErrorBanner: View {
    /// 表示するエラーバナー定義です。
    let banner: ConnectionHistoryErrorBanner
    /// バナー内の再試行・閉じる操作を Application へ通知します。
    let send: (ConnectionHistoryAction) -> Void

    /// アイコン・説明・操作ボタン・任意の閉じるボタンを横並びで描画します。
    ///
    /// 責務: バナー種別に応じた警告／エラー色と再試行・消去アクションを画面へ接続します。
    var body: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Image(systemName: iconName)
                .font(.title3.weight(.semibold))
                .foregroundStyle(accentColor)
                .frame(width: 32, height: 32)
                .background(accentColor.opacity(0.14), in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
            Text(LocalizedStringKey(banner.messageKey))
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            actionButtons
        }
        .padding(.vertical, DesignSpacingTokens.xs)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-history-error-banner-\(banner.id.rawValue)")
    }

    /// 主要操作ボタンと任意の補助閉じるボタンです。
    private var actionButtons: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Button(LocalizedStringKey(banner.actionButton.titleKey)) {
                send(banner.actionButton.action)
            }
            .font(DesignTypographyTokens.footnote.weight(.semibold))
            .foregroundStyle(DesignColorTokens.accentCyan)
            .buttonStyle(.borderless)

            if let dismissAction = banner.dismissAction, dismissAction != banner.actionButton.action {
                Button {
                    send(dismissAction)
                } label: {
                    Image(systemName: "xmark")
                        .font(DesignTypographyTokens.caption.weight(.bold))
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text("history.error.dismiss"))
            }
        }
    }

    /// バナー種別に対応するアクセントカラーです。
    private var accentColor: Color {
        switch banner.kind {
        case .warning: DesignColorTokens.warningPeakOrange
        case .error: DesignColorTokens.destructiveRed
        }
    }

    /// バナー種別に対応する SF Symbol 名です。
    private var iconName: String {
        switch banner.kind {
        case .warning: "exclamationmark.triangle.fill"
        case .error: "externaldrive.badge.exclamationmark"
        }
    }
}
#endif
