#if os(iOS)
import SwiftUI

/// 記録開始方法の選択画面で選択肢1件を説明付きのボタンとして描画します。
struct IOSAutomaticRecordingChoiceOptionButton: View {
    /// ボタンが表す選択肢です。
    let choice: AutomaticRecordingChoice
    /// ボタンが押されたことを通知するクロージャです。
    let select: () -> Void

    /// 選択肢の名称と動作の説明を持つボタンを提供します。
    ///
    /// 責務: 1件の選択肢をアイコン、名称、説明を並べた押しやすい操作として描画します。
    var body: some View {
        Button(action: select) {
            HStack(alignment: .center, spacing: IOSAutomaticRecordingChoiceMetrics.optionContentSpacing) {
                Image(systemName: choice.systemImageName)
                    .font(.system(size: IOSAutomaticRecordingChoiceMetrics.optionIconFontSize, weight: .semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .frame(
                        width: IOSAutomaticRecordingChoiceMetrics.optionIconSize,
                        height: IOSAutomaticRecordingChoiceMetrics.optionIconSize
                    )
                    .background(
                        DesignColorTokens.accentCyan.opacity(IOSAutomaticRecordingChoiceMetrics.optionIconFillOpacity),
                        in: Circle()
                    )
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: IOSAutomaticRecordingChoiceMetrics.optionTextSpacing) {
                    Text(LocalizedStringKey(choice.titleKey))
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    Text(LocalizedStringKey(choice.descriptionKey))
                        .font(DesignTypographyTokens.footnote)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: IOSAutomaticRecordingChoiceMetrics.optionSpacerMinLength)

                Image(systemName: "chevron.right")
                    .font(DesignTypographyTokens.caption.weight(.bold))
                    .foregroundStyle(DesignColorTokens.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(IOSAutomaticRecordingChoiceMetrics.optionPadding)
            .frame(maxWidth: .infinity, minHeight: IOSAutomaticRecordingChoiceMetrics.optionMinHeight, alignment: .leading)
            .designSurface(.contentCard(cornerRadius: IOSAutomaticRecordingChoiceMetrics.optionCornerRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("ios-automatic-recording-choice-\(choice.rawValue)")
    }
}
#endif
