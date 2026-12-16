#if os(iOS)
import SwiftUI

/// iOS設定画面で記録開始方法の選択肢1件を選択状態付きの行として描画します。
struct IOSSettingsAutomaticRecordingChoiceRow: View {
    /// 行が表す選択肢です。
    let choice: AutomaticRecordingChoice

    /// 保存済みの選択と一致するかどうかです。
    let isSelected: Bool

    /// 行が選ばれたことを通知するクロージャです。
    let select: () -> Void

    /// 選択肢の名称、説明、選択状態を持つ行を提供します。
    ///
    /// 責務: 1件の選択肢を、色以外の手掛かりでも選択状態が分かる操作として描画します。
    var body: some View {
        Button(action: select) {
            HStack(spacing: DesignSpacingTokens.md) {
                Image(systemName: choice.systemImageName)
                    .font(DesignTypographyTokens.callout.weight(.semibold))
                    .foregroundStyle(isSelected ? DesignColorTokens.accentCyan : DesignColorTokens.textSecondary)
                    .frame(width: IOSSettingsMetrics.iconBadgeSize, height: IOSSettingsMetrics.iconBadgeSize)
                    .background(
                        isSelected ? DesignColorTokens.accentCyan.opacity(0.14) : DesignColorTokens.backgroundSecondary,
                        in: Circle()
                    )
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey(choice.titleKey))
                        .font(DesignTypographyTokens.subheadline.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    Text(LocalizedStringKey(choice.descriptionKey))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: DesignSpacingTokens.xs)

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(isSelected ? DesignColorTokens.accentCyan : DesignColorTokens.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(DesignSpacingTokens.md)
            .frame(maxWidth: .infinity, minHeight: IOSSettingsMetrics.rowMinHeight, alignment: .leading)
            .background(
                isSelected ? DesignColorTokens.accentCyan.opacity(0.1) : DesignColorTokens.backgroundSecondary,
                in: DesignRadiusTokens.shape(DesignRadiusTokens.md)
            )
            .overlay {
                DesignRadiusTokens.shape(DesignRadiusTokens.md)
                    .stroke(
                        isSelected ? DesignColorTokens.accentCyan.opacity(0.45) : DesignColorTokens.separatorSubtle,
                        lineWidth: 1
                    )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("ios-settings-automatic-recording-\(choice.rawValue)")
    }
}
#endif
