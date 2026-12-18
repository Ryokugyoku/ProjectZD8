#if os(iOS)
import SwiftUI

/// iPhone のセッション解析画面で、全失敗・途中失敗・ルート表示中のインライン警告と再試行導線を表示します。
struct IOSSessionLogAnalysisErrorCard: View {
    /// エラー表示の形態です。
    enum Kind: Equatable {
        /// 1 件も読み込めないまま失敗した場合の表示です。
        case failed(failureKey: String)
        /// 途中まで読み込んだ後に失敗した場合の表示です。
        case partialFailure(failureKey: String, loadedCount: Int, totalCount: Int?)
    }

    /// 表示するエラー内容です。
    let kind: Kind
    /// ルート表示上部に配置するコンパクトバナー形式なら `true` です。
    var isCompact = false
    /// 再試行ボタン押下時のアクションです。
    let onRetry: () -> Void
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale

    /// エラー種別と配置形態に応じた警告カードまたはインラインバナーを描画します。
    ///
    /// 責務: 失敗キー・途中件数・強調色・配置形態を解決し、シアン色の再試行ボタンを提示します。
    var body: some View {
        if isCompact {
            compactBanner
        } else {
            fullCard
        }
    }

    /// 全失敗・部分失敗用のカード本体です。
    private var fullCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            HStack(alignment: .top, spacing: DesignSpacingTokens.md) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(iconColor)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey(failureKey))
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
            }
            Button(action: onRetry) {
                Label("analysis.retry", systemImage: "arrow.clockwise")
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .accessibilityIdentifier("ios-analysis-retry")
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard)
    }

    /// ルート表示上部のコンパクトなインラインエラーバナーです。
    private var compactBanner: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(iconColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(failureKey))
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let detailText {
                    Text(verbatim: detailText)
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: DesignSpacingTokens.xs)
            Button("analysis.retry", action: onRetry)
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .buttonStyle(.bordered)
                .tint(DesignColorTokens.accentCyan)
                .accessibilityIdentifier("ios-analysis-retry")
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard)
    }

    /// 失敗内容のローカライズキーです。
    private var failureKey: String {
        switch kind {
        case .failed(let key), .partialFailure(let key, _, _):
            key
        }
    }

    /// 部分失敗時の読込済み件数補足文字列です。全失敗時は `nil` です。
    private var detailText: String? {
        switch kind {
        case .failed:
            nil
        case .partialFailure(_, let loadedCount, let totalCount):
            SessionLogAnalysisTextFormatter(locale: locale)
                .partialFailureDetailText(loadedCount: loadedCount, totalCount: totalCount)
        }
    }

    /// 警告種別に対応するアイコン強調色です。
    private var iconColor: Color {
        switch kind {
        case .failed:
            DesignColorTokens.destructiveRed
        case .partialFailure:
            DesignColorTokens.warningPeakOrange
        }
    }
}
#endif
