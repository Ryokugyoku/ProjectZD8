#if os(macOS)
import SwiftUI

/// macOS のセッション解析画面で、失敗・途中失敗・iCloud 取得確認待ちを明示表示するカードおよびコンパクトバナーです。
struct MacOSSessionLogAnalysisErrorCard: View {
    /// 表示するエラーまたは確認待ちの種別です。
    enum Kind: Equatable {
        /// 時系列が 1 件もない状態での失敗です。
        case failed(failureKey: String)
        /// 途中まで時系列を読み込んだ後の失敗です。
        case partialFailure(failureKey: String, loadedCount: Int, totalCount: Int?)
        /// iCloud からの Raw ログ取得確認待ちです。
        case awaitingDownloadConfirmation(byteCount: Int64)
    }

    /// 表示する種別です。
    let kind: Kind
    /// ルートモード上部などへ置くコンパクトバナー形式なら `true` です。
    var isCompact = false
    /// 再試行または取得確認の操作を送出します。
    let onAction: () -> Void
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// エラーカードまたはコンパクトバナーを描画します。
    ///
    /// 責務: 種別と配置形態（通常カード / コンパクトバナー）に応じて警告・補足・再試行/取得ボタンを配置します。
    var body: some View {
        Group {
            if isCompact {
                compactBanner
            } else {
                standardCard
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(accessibilityID)
    }

    /// 通常モード（概要・推移・相関）向けのカード表示です。
    private var standardCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            HStack(alignment: .top, spacing: DesignSpacingTokens.md) {
                Image(systemName: symbolName)
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(accentColor)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey(titleKey))
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let detailText {
                        Text(verbatim: detailText)
                            .designNumericFont(DesignTypographyTokens.subheadline)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }

            Button(LocalizedStringKey(actionButtonKey), action: onAction)
                .buttonStyle(.borderedProminent)
                .tint(DesignColorTokens.accentCyan)
                .accessibilityIdentifier(actionIdentifier)
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// ルートモード上部に置くコンパクトなインラインバナーです。
    private var compactBanner: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Image(systemName: symbolName)
                .font(DesignTypographyTokens.callout.weight(.semibold))
                .foregroundStyle(accentColor)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(titleKey))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let detailText {
                    Text(verbatim: detailText)
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: DesignSpacingTokens.sm)

            Button(LocalizedStringKey(actionButtonKey), action: onAction)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .tint(DesignColorTokens.accentCyan)
                .accessibilityIdentifier(actionIdentifier)
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
    }

    /// 見出しのローカライズキーです。
    private var titleKey: String {
        switch kind {
        case .failed(let failureKey), .partialFailure(let failureKey, _, _):
            failureKey
        case .awaitingDownloadConfirmation:
            "analysis.awaiting_download.title"
        }
    }

    /// 補足説明文字列です。総件数の有無や確認待ち容量に応じて現在ロケールで整形します。
    private var detailText: String? {
        let formatter = SessionLogAnalysisTextFormatter(locale: locale)
        switch kind {
        case .failed:
            return nil
        case .partialFailure(_, let loadedCount, let totalCount):
            return formatter.partialFailureDetailText(loadedCount: loadedCount, totalCount: totalCount)
        case .awaitingDownloadConfirmation(let byteCount):
            return formatter.awaitingDownloadBodyText(byteCount: byteCount)
        }
    }

    /// 状態に対応する SF Symbol 名です。
    private var symbolName: String {
        switch kind {
        case .failed, .partialFailure: "exclamationmark.triangle.fill"
        case .awaitingDownloadConfirmation: "icloud.and.arrow.down"
        }
    }

    /// 状態に対応するアイコン強調色です。
    private var accentColor: Color {
        switch kind {
        case .failed: DesignColorTokens.destructiveRed
        case .partialFailure: DesignColorTokens.warningPeakOrange
        case .awaitingDownloadConfirmation: DesignColorTokens.accentCyan
        }
    }

    /// 操作ボタンのローカライズキーです。
    private var actionButtonKey: String {
        switch kind {
        case .failed, .partialFailure: "analysis.retry"
        case .awaitingDownloadConfirmation: "analysis.awaiting_download.action"
        }
    }

    /// 操作ボタンの UI テスト識別子です。
    private var actionIdentifier: String {
        switch kind {
        case .failed, .partialFailure: "macos-analysis-retry"
        case .awaitingDownloadConfirmation: "macos-analysis-download-confirm"
        }
    }

    /// カード全体の UI テスト識別子です。
    private var accessibilityID: String {
        switch kind {
        case .failed, .partialFailure: "macos-analysis-error-card"
        case .awaitingDownloadConfirmation: "macos-analysis-awaiting-download-card"
        }
    }
}
#endif
