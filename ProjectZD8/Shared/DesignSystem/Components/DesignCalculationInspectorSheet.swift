import SwiftUI

/// iOS と macOS の双方で利用できる計算根拠インスペクタ用シート枠です。
///
/// 特定の機能ドメイン知識を持たず、`NavigationStack` と閉じるボタンを添えて `DesignCalculationInspectorContent` を提示します。
struct DesignCalculationInspectorSheet: View {
    /// 表示する計算根拠データです。
    let item: DesignCalculationInspectorItem
    /// 閉じる操作時に実行する任意の追加コールバックです。
    let onDismiss: (() -> Void)?

    /// シートを閉じるための SwiftUI 環境アクションです。
    @Environment(\.dismiss) private var dismiss

    /// 計算根拠インスペクタシートを生成します。
    ///
    /// 責務: インスペクタ項目と任意の閉じる時コールバックを保持します。
    init(
        item: DesignCalculationInspectorItem,
        onDismiss: (() -> Void)? = nil
    ) {
        self.item = item
        self.onDismiss = onDismiss
    }

    /// ナビゲーションバーとスクロール領域を備えたインスペクタシートを描画します。
    ///
    /// 責務: 共通中身ビュー・タイトル・閉じるボタンをプラットフォーム配慮付きで配置します。
    var body: some View {
        #if os(iOS)
        navigationBody
            .presentationDetents([.medium, .large])
        #else
        navigationBody
            .frame(minWidth: 420, idealWidth: 480, minHeight: 380, idealHeight: 540)
        #endif
    }

    /// プラットフォーム共通の `NavigationStack` 本体です。
    private var navigationBody: some View {
        NavigationStack {
            scrollContent
                .background(DesignColorTokens.backgroundGrouped)
                .navigationTitle(Text(LocalizedStringKey("analysis.inspector.title")))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            onDismiss?()
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .accessibilityLabel(Text(LocalizedStringKey("common.close")))
                    }
                }
        }
    }

    /// プラットフォーム配慮を適用したスクロール領域です。
    @ViewBuilder
    private var scrollContent: some View {
        let content = ScrollView {
            DesignCalculationInspectorContent(item: item)
                .padding(DesignSpacingTokens.lg)
        }
        #if os(iOS)
        content.navigationBarTitleDisplayMode(.inline)
        #else
        content
        #endif
    }
}
