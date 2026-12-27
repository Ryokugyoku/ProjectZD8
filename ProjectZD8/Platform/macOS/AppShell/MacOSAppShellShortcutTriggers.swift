#if os(macOS)
import SwiftUI

/// macOS AppShell ウインドウレベルで ⌘1〜⌘6 の遷移ショートカットを受け付ける隠しトリガー群です。
struct MacOSAppShellShortcutTriggers: View {
    /// アカウント削除進行中などにより遷移操作がロックされているかを示します。
    let isNavigationLocked: Bool

    /// ショートカット入力により遷移先が選択されたときのコールバックです。
    let onSelect: (MacOSSidebarDestination) -> Void

    /// ⌘1〜⌘6 の遷移ショートカットを受け付ける非表示ボタン群を構築します。
    ///
    /// 責務: 遷移ロック中はショートカットを無効化しつつ、各遷移先に対応するキーボードショートカットを提供します。
    var body: some View {
        HStack(spacing: 0) {
            ForEach(MacOSSidebarDestination.allCases) { destination in
                Button {
                    guard !isNavigationLocked else { return }
                    onSelect(destination)
                } label: {
                    EmptyView()
                }
                .keyboardShortcut(destination.shortcut, modifiers: .command)
                .disabled(isNavigationLocked)
            }
        }
        .disabled(isNavigationLocked)
        .frame(width: 0, height: 0)
        .clipped()
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
#endif
