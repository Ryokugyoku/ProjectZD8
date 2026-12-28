import SwiftUI

/// 状態行・任意の追加警告行・任意のアクションボタンを枠付きカード内にまとめて描画する汎用案内ボックスです。
///
/// 見出しと説明文の1行のみを表示する `DesignStatusNoticeRow` と異なり、
/// 設定画面や案内シートで「現在状態＋補助警告＋操作リンク」を角丸背景内に統一表示する用途で使用します。
/// 特定の機能ドメイン知識や `UIKit` 依存を持たず、iOS / macOS 双方で利用できます。
struct DesignStatusNoticeBox: View {
    /// 主たる状態メッセージを表すローカライズキーです。
    let statusKey: String

    /// 主たる状態行を警告として強調する場合は `true`。
    let isWarning: Bool

    /// 主たる状態行へ付与する任意のアクセシビリティ識別子です。
    var statusAccessibilityIdentifier: String? = nil

    /// 追加の警告メッセージ（概略位置の注意など）を表示する場合のローカライズキーです。
    var secondaryWarningKey: String? = nil

    /// 追加の警告行に表示する SF Symbols 名です。
    var secondaryWarningSymbol: String = "location.circle"

    /// 案内末尾に配置するアクションボタンのローカライズキーです。
    var actionButtonKey: String? = nil

    /// アクションボタン押下時に実行するクロージャです。
    var onAction: (@MainActor () -> Void)? = nil

    /// 枠付き案内ボックスを生成します。
    ///
    /// 責務: 状態メッセージ・任意警告・任意アクションボタンの描画パラメータを保持します。
    /// - Parameters:
    ///   - statusKey: 主たる状態メッセージを表すローカライズキー。
    ///   - isWarning: 主たる状態行を警告として強調する場合は `true`。
    ///   - statusAccessibilityIdentifier: 主たる状態行へ付与する任意のアクセシビリティ識別子。
    ///   - secondaryWarningKey: 追加の警告メッセージを表示する場合のローカライズキー。
    ///   - secondaryWarningSymbol: 追加の警告行に表示する SF Symbols 名。
    ///   - actionButtonKey: 案内末尾に配置するアクションボタンのローカライズキー。
    ///   - onAction: アクションボタン押下時に実行するクロージャ。
    init(
        statusKey: String,
        isWarning: Bool,
        statusAccessibilityIdentifier: String? = nil,
        secondaryWarningKey: String? = nil,
        secondaryWarningSymbol: String = "location.circle",
        actionButtonKey: String? = nil,
        onAction: (@MainActor () -> Void)? = nil
    ) {
        self.statusKey = statusKey
        self.isWarning = isWarning
        self.statusAccessibilityIdentifier = statusAccessibilityIdentifier
        self.secondaryWarningKey = secondaryWarningKey
        self.secondaryWarningSymbol = secondaryWarningSymbol
        self.actionButtonKey = actionButtonKey
        self.onAction = onAction
    }

    /// 状態行・任意警告行・任意アクションボタンを縦に並べた案内ボックスを描画します。
    ///
    /// 責務: 状態メッセージの強調有無、任意の補助警告、任意の操作ボタンを統一された角丸背景ボックスとして配置します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            statusRow
            if let secondaryWarningKey {
                noticeRow(key: secondaryWarningKey, systemImage: secondaryWarningSymbol, isWarning: true)
            }
            if let actionButtonKey, let onAction {
                Button(LocalizedStringKey(actionButtonKey), action: onAction)
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .tint(DesignColorTokens.accentCyan)
                    .buttonStyle(.borderless)
            }
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignColorTokens.backgroundSecondary, in: DesignRadiusTokens.shape(DesignRadiusTokens.md))
    }

    /// 状態のアイコンです。警告時は注意アイコン、それ以外は情報アイコンを返します。
    private var statusSymbol: String {
        isWarning ? "exclamationmark.triangle.fill" : "info.circle"
    }

    /// アクセシビリティ識別子の有無に応じた主状態行です。
    @ViewBuilder
    private var statusRow: some View {
        let row = noticeRow(key: statusKey, systemImage: statusSymbol, isWarning: isWarning)
        if let statusAccessibilityIdentifier {
            row.accessibilityIdentifier(statusAccessibilityIdentifier)
        } else {
            row
        }
    }

    /// アイコンと文言を並べた1行を生成します。
    ///
    /// 責務: ローカライズキーを `LocalizedStringKey` として描画し、警告時のみアイコンへ警告オレンジを適用します。
    /// - Parameters:
    ///   - key: 表示文言のローカライズキー。
    ///   - systemImage: 左端に表示する SF Symbols 名。
    ///   - isWarning: 警告オレンジでアイコンを強調する場合は `true`。
    /// - Returns: 整形済みの案内行ビュー。
    private func noticeRow(key: String, systemImage: String, isWarning: Bool) -> some View {
        Label {
            Text(LocalizedStringKey(key))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(isWarning ? DesignColorTokens.warningPeakOrange : DesignColorTokens.textSecondary)
        }
        .font(DesignTypographyTokens.caption)
    }
}
