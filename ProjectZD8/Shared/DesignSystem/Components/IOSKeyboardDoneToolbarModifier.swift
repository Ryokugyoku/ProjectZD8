#if os(iOS)
import SwiftUI
import UIKit

/// iOS のソフトウェアキーボード上部に「完了」ボタン付きツールバーを配置する ViewModifier です。
struct IOSKeyboardDoneToolbarModifier: ViewModifier {
    /// ツールバーの文言キー・識別子・完了処理解決を保持する設定です。
    let configuration: KeyboardDoneToolbarConfiguration
    /// 完了ボタン押下時に既定のキーボード閉鎖の代わりに実行する任意の処理です。
    let onDone: (() -> Void)?

    /// コンテンツのキーボードツールバーへ「完了」ボタンを接続します。
    ///
    /// 責務: キーボード上部ツールバーの右端にアクセント色の「完了」ボタンを配置し、押下時に `configuration.performDone` を実行します。
    /// - Parameter content: ツールバーを付与する対象の View。
    /// - Returns: キーボード完了ツールバーを付与した View。
    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer(minLength: 0)
                Button(LocalizedStringKey(configuration.titleKey)) {
                    configuration.performDone(customAction: onDone) {
                        UIApplication.shared.sendAction(
                            #selector(UIResponder.resignFirstResponder),
                            to: nil,
                            from: nil,
                            for: nil
                        )
                    }
                }
                .fontWeight(.semibold)
                .tint(DesignColorTokens.accentCyan)
                .accessibilityIdentifier(configuration.accessibilityIdentifier)
            }
        }
    }
}

extension View {
    /// iOS のソフトウェアキーボード上部に「完了」ボタン付きツールバーを付与します。
    ///
    /// 責務: 指定された設定で `IOSKeyboardDoneToolbarModifier` を構築し、対象 View へ適用します。
    /// - Parameters:
    ///   - titleKey: 完了ボタンに表示するローカライズキー。
    ///   - accessibilityIdentifier: UI テスト用のアクセシビリティ識別子。
    ///   - onDone: 完了押下時の任意カスタム処理。`nil` の場合は現在の First Responder を解除してキーボードを閉じます。
    /// - Returns: キーボード完了ツールバーを適用した View。
    func iosKeyboardDoneToolbar(
        titleKey: String = KeyboardDoneToolbarConfiguration.defaultTitleKey,
        accessibilityIdentifier: String = KeyboardDoneToolbarConfiguration.defaultAccessibilityIdentifier,
        onDone: (() -> Void)? = nil
    ) -> some View {
        modifier(
            IOSKeyboardDoneToolbarModifier(
                configuration: KeyboardDoneToolbarConfiguration(
                    titleKey: titleKey,
                    accessibilityIdentifier: accessibilityIdentifier
                ),
                onDone: onDone
            )
        )
    }
}
#endif
