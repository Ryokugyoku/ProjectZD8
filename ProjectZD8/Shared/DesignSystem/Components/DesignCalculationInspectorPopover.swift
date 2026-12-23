import SwiftUI

/// 固定幅目安のスクロール可能な計算根拠インスペクタ用ポップオーバー枠です。
///
/// 特定の機能ドメイン知識を持たず、任意の上部閉じるボタンと `DesignCalculationInspectorContent` を配置します。
struct DesignCalculationInspectorPopover: View {
    /// 表示する計算根拠データです。
    let item: DesignCalculationInspectorItem
    /// ポップオーバーの固定幅（pt）です。
    let width: CGFloat
    /// ポップオーバーの最大高さ（pt）です。
    let maxHeight: CGFloat
    /// 上部ヘッダーに表示する任意の閉じるボタンアクションです。`nil` 時はヘッダーを省略します。
    let onClose: (() -> Void)?

    /// 計算根拠インスペクタポップオーバーを生成します。
    ///
    /// 責務: 表示対象項目・幅・最大高さ・任意の閉じる操作クロージャを保持します。
    init(
        item: DesignCalculationInspectorItem,
        width: CGFloat = 360,
        maxHeight: CGFloat = 480,
        onClose: (() -> Void)? = nil
    ) {
        self.item = item
        self.width = width
        self.maxHeight = maxHeight
        self.onClose = onClose
    }

    /// 任意ヘッダーとスクロール可能コンテンツを持つポップオーバー本体を描画します。
    ///
    /// 責務: 固定幅・最大高さの制約下で `DesignCalculationInspectorContent` を読みやすく表示します。
    var body: some View {
        VStack(spacing: 0) {
            if let onClose {
                headerBar(onClose: onClose)
                Divider().overlay(DesignColorTokens.separatorSubtle)
            }
            ScrollView {
                DesignCalculationInspectorContent(item: item)
                    .padding(DesignSpacingTokens.md)
            }
        }
        .frame(width: width)
        .frame(maxHeight: maxHeight)
        .background(DesignColorTokens.backgroundElevated)
    }

    /// タイトルと閉じるボタンを並べたポップオーバー上部ヘッダーです。
    ///
    /// 責務: ポップオーバー上部にインスペクタ見出しと閉じる操作を提供します。
    private func headerBar(onClose: @escaping () -> Void) -> some View {
        HStack {
            Text(LocalizedStringKey("analysis.inspector.title"))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .frame(minWidth: 28, minHeight: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(LocalizedStringKey("common.close")))
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.sm)
    }
}
