#if os(iOS)
import SwiftUI

/// iOS設定画面で1件の外観モードを選ぶボタンを描画します。
struct IOSSettingsAppearanceButton: View {
    /// ボタンが表す外観モードです。
    let appearance: SettingsAppearance

    /// 現在選択されている外観モードかどうかです。
    let isSelected: Bool

    /// ボタンが押されたことを通知するクロージャです。
    let select: () -> Void

    /// ライト／ダーク両対応の選択状態を示す外観ボタンを提供します。
    ///
    /// 責務: 1件の外観モードを選択状態が分かる操作として描画します。
    var body: some View {
        Button(action: select) {
            VStack(spacing: DesignSpacingTokens.xs) {
                Image(systemName: appearance.systemImage)
                    .font(DesignTypographyTokens.cardTitle)

                Text(appearance.title)
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(IOSSettingsMetrics.appearanceTitleMinimumScaleFactor)
            }
            .foregroundStyle(isSelected ? DesignColorTokens.accentCyan : DesignColorTokens.textSecondary)
            .frame(maxWidth: .infinity, minHeight: IOSSettingsMetrics.appearanceButtonMinHeight)
            .background(
                isSelected ? DesignColorTokens.accentCyan.opacity(0.14) : DesignColorTokens.backgroundSecondary,
                in: DesignRadiusTokens.shape(DesignRadiusTokens.md)
            )
            .overlay {
                DesignRadiusTokens.shape(DesignRadiusTokens.md)
                    .stroke(strokeColor, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("ios-settings-appearance-\(appearance.rawValue)")
    }

    /// 選択状態に応じた枠線の色です。
    private var strokeColor: Color {
        isSelected ? DesignColorTokens.accentCyan.opacity(0.6) : DesignColorTokens.separatorSubtle
    }
}
#endif
