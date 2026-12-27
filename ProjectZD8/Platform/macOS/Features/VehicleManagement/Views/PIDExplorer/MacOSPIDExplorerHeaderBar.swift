#if os(macOS)
import SwiftUI

/// macOS 版独自 PID 探索シート（Screen #28）の上部にタイトル・閉じるボタン・主要ツールバー操作を描画するインラインヘッダーです。
struct MacOSPIDExplorerHeaderBar: View {
    /// ヘッダー描画に必要なタイトル・閉じるボタン・操作ボタン一覧の表示仕様です。
    let content: MacOSPIDExplorerHeaderPresentation.HeaderContent
    /// ヘッダー内ツールバーボタンが押下されたときの通知先です。
    let onAction: (MacOSPIDExplorerPresentation.ToolbarItemContent.Action) -> Void
    /// シートの閉じるボタンが押下されたときの通知先です。
    let onClose: (() -> Void)?

    /// ヘッダー描画仕様と各種操作ハンドラを受け取ってインラインヘッダーを生成します。
    ///
    /// 責務: `MacOSPIDExplorerHeaderPresentation.HeaderContent` とツールバー／閉じる操作ハンドラを保持して初期化します。
    init(
        content: MacOSPIDExplorerHeaderPresentation.HeaderContent,
        onAction: @escaping (MacOSPIDExplorerPresentation.ToolbarItemContent.Action) -> Void,
        onClose: (() -> Void)? = nil
    ) {
        self.content = content
        self.onAction = onAction
        self.onClose = onClose
    }

    /// タイトル行・操作ボタン行・1pt ヘアライン区切り線で構成されたコントロール層を描画します。
    ///
    /// 責務: シート階層でも確実に描画される 2 段インラインヘッダーを `DESIGN.md` の Control Layer として提供します。
    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
                titleRow
                actionBarRow
            }
            .padding(.horizontal, DesignSpacingTokens.lg)
            .padding(.vertical, DesignSpacingTokens.md)
            .background(DesignColorTokens.backgroundElevated)

            Rectangle()
                .fill(DesignColorTokens.separator)
                .frame(height: 1)
        }
    }

    /// 上段の画面タイトルと任意閉じるボタンを配置した行です。
    private var titleRow: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Text(LocalizedStringKey(content.titleKey))
                .font(DesignTypographyTokens.screenTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: DesignSpacingTokens.md)
            if content.showsCloseButton, let onClose {
                Button(LocalizedStringKey(content.closeTitleKey)) {
                    onClose()
                }
                .buttonStyle(.bordered)
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier(content.closeAccessibilityIdentifier)
            }
        }
    }

    /// 下段の 5 つの主要ツールバー操作を左寄せで配置した行です。
    private var actionBarRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            ForEach(content.toolbarState.allItems) { item in
                toolbarButton(for: item)
            }
            Spacer(minLength: 0)
        }
    }

    /// 1 件のツールバー項目仕様をスタイル・ラベル・ヘルプ・識別子付きボタンへ変換します。
    ///
    /// 責務: `.labelStyle(.titleAndIcon)` を明示した上で主要操作のシアン強調、無効状態、ツールチップを描画します。
    @ViewBuilder
    private func toolbarButton(
        for item: MacOSPIDExplorerPresentation.ToolbarItemContent
    ) -> some View {
        let button = Button {
            onAction(item.action)
        } label: {
            Label(LocalizedStringKey(item.titleKey), systemImage: item.symbolName)
        }
        .labelStyle(.titleAndIcon)
        .help(LocalizedStringKey(item.helpKey))
        .disabled(!item.isEnabled)
        .accessibilityIdentifier(item.accessibilityIdentifier)

        if item.isProminent {
            button
                .buttonStyle(.borderedProminent)
                .tint(DesignColorTokens.accentCyan)
        } else {
            button
                .buttonStyle(.bordered)
        }
    }
}
#endif
