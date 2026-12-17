#if os(macOS)
import SwiftUI

/// 車両未関連付けの終了済みセッションがあることを左ペイン上部で知らせる注意カードです。
struct MacOSConnectionHistoryUnassignedBanner: View {
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 車両未関連付けの終了済みセッション件数です。
    let unassignedCount: Int

    /// 未関連付けセッションがあるときだけ警告アイコン・件数・車両別一覧導線を描画します。
    ///
    /// 責務: 車両へ関連付けられていないセッションの存在をオレンジ色の注意表現で通知し、一覧遷移へ繋ぎます。
    var body: some View {
        if unassignedCount > 0 {
            NavigationLink(value: MacOSConnectionHistoryRoute.vehicleSessions(.unassigned)) {
                HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(DesignTypographyTokens.callout)
                        .foregroundStyle(DesignColorTokens.warningPeakOrange)
                        .padding(.top, 1)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("history.unassigned.banner.title")
                            .font(DesignTypographyTokens.footnote.weight(.semibold))
                            .foregroundStyle(DesignColorTokens.textPrimary)
                        Text(messageText)
                            .designNumericFont(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: DesignSpacingTokens.xs)

                    Image(systemName: "chevron.right")
                        .font(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textTertiary)
                        .padding(.top, 2)
                }
                .padding(DesignSpacingTokens.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    DesignColorTokens.warningPeakOrange.opacity(0.08),
                    in: DesignRadiusTokens.shape(DesignRadiusTokens.md)
                )
                .overlay {
                    DesignRadiusTokens.shape(DesignRadiusTokens.md)
                        .strokeBorder(DesignColorTokens.warningPeakOrange.opacity(0.32), lineWidth: 1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("macos-history-unassigned-banner")
        }
    }

    /// 件数を含むローカライズ済み案内文を返します。
    private var messageText: String {
        String(
            format: String(localized: "history.unassigned.banner.message", locale: locale),
            locale: locale,
            Int64(unassignedCount)
        )
    }
}
#endif
