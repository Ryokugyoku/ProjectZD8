#if os(macOS)
import SwiftUI

/// 接続履歴画面上部に表示する非破壊エラーバナー群です。
struct MacOSConnectionHistoryErrorBannerList: View {
    /// 表示するエラーバナー一覧です。
    let banners: [ConnectionHistoryErrorBanner]
    /// バナー内の操作を LogHistory へ通知する処理です。
    let send: (ConnectionHistoryAction) -> Void

    /// 優先度順に並んだ非破壊エラーバナーを描画します。
    ///
    /// 責務: `ConnectionHistoryErrorBanner` ごとに種別色・本文・主要操作・閉じる操作を配置します。
    var body: some View {
        if !banners.isEmpty {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
                ForEach(banners) { banner in
                    bannerRow(banner)
                }
            }
        }
    }

    /// 1 件のエラーバナー行を描画します。
    ///
    /// 責務: バナー種別に応じた色・アイコン・本文・主要操作・閉じる操作をカード状に配置します。
    private func bannerRow(_ banner: ConnectionHistoryErrorBanner) -> some View {
        let accentColor = color(for: banner.kind)
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        return HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            Image(systemName: banner.kind == .error ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                .font(DesignTypographyTokens.callout)
                .foregroundStyle(accentColor)
                .padding(.top, 1)
                .accessibilityHidden(true)

            Text(LocalizedStringKey(banner.messageKey))
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: DesignSpacingTokens.xs)

            HStack(spacing: DesignSpacingTokens.xs) {
                Button(LocalizedStringKey(banner.actionButton.titleKey)) {
                    send(banner.actionButton.action)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(accentColor)

                if let dismissAction = banner.dismissAction,
                   dismissAction != banner.actionButton.action {
                    Button {
                        send(dismissAction)
                    } label: {
                        Image(systemName: "xmark")
                            .font(DesignTypographyTokens.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .accessibilityLabel(Text("history.error.dismiss"))
                }
            }
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(accentColor.opacity(0.08), in: shape)
        .overlay {
            shape.strokeBorder(accentColor.opacity(0.32), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-history-error-banner-\(banner.id.rawValue)")
    }

    /// バナー種別に応じた強調色を返します。
    ///
    /// 責務: 警告とエラーの種別から対応する Design System カラーを選択します。
    private func color(for kind: ConnectionHistoryErrorBanner.Kind) -> Color {
        switch kind {
        case .warning: DesignColorTokens.warningPeakOrange
        case .error: DesignColorTokens.destructiveRed
        }
    }
}
#endif
