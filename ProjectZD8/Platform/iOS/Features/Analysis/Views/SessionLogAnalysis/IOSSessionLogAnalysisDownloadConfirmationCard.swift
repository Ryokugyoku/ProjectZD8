#if os(iOS)
import SwiftUI

/// iPhone のセッション解析画面内で、iCloud 上の Raw ログ取得確認と実行ボタンを提供するカードです。
struct IOSSessionLogAnalysisDownloadConfirmationCard: View {
    /// iCloud から取得する Raw ログの予定バイト数です。
    let byteCount: Int64
    /// ダウンロード実行ボタン押下時のアクションです。
    let onConfirm: () -> Void
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale

    /// iCloud 取得案内とシアン色の実行ボタンを描画します。
    ///
    /// 責務: 解析画面内で `.awaitingDownloadConfirmation` 状態になった際、予定容量と取得実行導線を提示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            HStack(alignment: .top, spacing: DesignSpacingTokens.md) {
                Image(systemName: "icloud.and.arrow.down")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    Text("analysis.awaiting_download.title")
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    Text(verbatim: bodyText)
                        .designNumericFont(DesignTypographyTokens.footnote)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Button(action: onConfirm) {
                Label("analysis.awaiting_download.action", systemImage: "icloud.and.arrow.down")
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .accessibilityIdentifier("ios-analysis-download-confirm")
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard)
    }

    /// 予定バイト数を含む説明文です。
    private var bodyText: String {
        SessionLogAnalysisTextFormatter(locale: locale).awaitingDownloadBodyText(byteCount: byteCount)
    }
}
#endif
