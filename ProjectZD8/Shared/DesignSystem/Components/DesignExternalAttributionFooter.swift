import SwiftUI

/// 外部データ出典の表記と法的情報リンクを区切り線の下に並べる汎用フッター部品です。
///
/// 特定の機能ドメイン知識を持たず、渡された出典文字列と任意のリンク先のみを描画します。
struct DesignExternalAttributionFooter: View {
    /// 左端に表示する出典名（例: `" Weather"`）です。
    let sourceText: String
    /// 右端リンクに表示する文言のローカライズキーです。
    let linkTitleKey: String
    /// 法的情報ページ等の遷移先 URL です。`nil` 時はリンクを省略します。
    let linkURL: URL?
    /// UI テスト用のアクセシビリティ識別子です。不要時は `nil` です。
    let accessibilityIdentifier: String?

    /// 外部データ出典フッターを初期化します。
    ///
    /// 責務: 出典名・リンク文言キー・リンク URL・アクセシビリティ識別子を保持します。
    init(
        sourceText: String,
        linkTitleKey: String,
        linkURL: URL?,
        accessibilityIdentifier: String? = nil
    ) {
        self.sourceText = sourceText
        self.linkTitleKey = linkTitleKey
        self.linkURL = linkURL
        self.accessibilityIdentifier = accessibilityIdentifier
    }

    /// 出典フッターを描画します。
    ///
    /// 責務: 細い区切り線の下に出典名と任意の法的リンクを左右に並べて配置します。
    var body: some View {
        let base = VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Divider().overlay(DesignColorTokens.separatorSubtle)
            HStack(spacing: DesignSpacingTokens.sm) {
                Text(verbatim: sourceText)
                    .font(DesignTypographyTokens.footnote.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Spacer(minLength: 0)
                if let linkURL {
                    Link(destination: linkURL) {
                        Text(LocalizedStringKey(linkTitleKey))
                    }
                    .font(DesignTypographyTokens.footnote)
                    .tint(DesignColorTokens.accentCyan)
                }
            }
        }
        .accessibilityElement(children: .contain)

        if let accessibilityIdentifier, !accessibilityIdentifier.isEmpty {
            base.accessibilityIdentifier(accessibilityIdentifier)
        } else {
            base
        }
    }
}
