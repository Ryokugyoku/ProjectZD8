import Foundation

/// キーボード完了ツールバーの表示文言キー・識別子・完了実行をまとめる純粋な設定値です。
nonisolated struct KeyboardDoneToolbarConfiguration: Equatable, Sendable {
    /// 既定の完了ボタン用ローカライズキーです。
    static let defaultTitleKey = "common.done"
    /// 既定のアクセシビリティ識別子です。
    static let defaultAccessibilityIdentifier = "ios-keyboard-done-button"

    /// ボタンに表示するローカライズキーです。
    let titleKey: String
    /// UI テスト用のアクセシビリティ識別子です。
    let accessibilityIdentifier: String

    /// 空文字や空白のみの値を許容せず既定値へ正規化して設定を生成します。
    ///
    /// 責務: 指定された表示文言キーとアクセシビリティ識別子を正規化し、空白のみの場合は既定値へフォールバックします。
    /// - Parameters:
    ///   - titleKey: ボタンに表示するローカライズキー。
    ///   - accessibilityIdentifier: UI テスト用のアクセシビリティ識別子。
    init(
        titleKey: String = Self.defaultTitleKey,
        accessibilityIdentifier: String = Self.defaultAccessibilityIdentifier
    ) {
        self.titleKey = Self.normalized(titleKey, fallback: Self.defaultTitleKey)
        self.accessibilityIdentifier = Self.normalized(
            accessibilityIdentifier,
            fallback: Self.defaultAccessibilityIdentifier
        )
    }

    /// 完了操作を実行します。
    ///
    /// 責務: `customAction` 指定時は優先実行し、未指定時は既定のキーボード閉鎖処理を実行します。
    /// - Parameters:
    ///   - customAction: 呼び出し側が指定した任意の完了処理。
    ///   - defaultDismiss: `customAction` 未指定時に実行する既定のキーボード閉鎖処理。
    func performDone(customAction: (() -> Void)?, defaultDismiss: () -> Void) {
        if let customAction {
            customAction()
        } else {
            defaultDismiss()
        }
    }

    /// 文字列の前後空白を除去し、空になった場合はフォールバック値を返します。
    ///
    /// 責務: 入力文字列をトリミングし、空文字となった場合は既定値へフォールバックさせます。
    /// - Parameters:
    ///   - value: 正規化対象の文字列。
    ///   - fallback: 空白のみだった場合に返す既定値。
    /// - Returns: 正規化済みの文字列。
    private static func normalized(_ value: String, fallback: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : trimmed
    }
}
