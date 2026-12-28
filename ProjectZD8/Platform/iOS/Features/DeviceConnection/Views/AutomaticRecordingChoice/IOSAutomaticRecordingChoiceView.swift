#if os(iOS)
import SwiftUI

/// サインイン済みで非デモのプライマリーアダプター設定後に、車両検知時の記録開始方法を選ぶiOS画面を描画します。
///
/// 選択せずに閉じる経路は持ちません。どちらかを選ぶと呼び出し元が表示済みにして閉じます。
/// 任意の走行ルート記録設定スロットは `RouteRecordingContent` として受け取り、`Logging` Feature へ直接依存しません。
struct IOSAutomaticRecordingChoiceView<RouteRecordingContent: View>: View {
    /// 選択肢が選ばれたことを通知するクロージャです。
    let select: (AutomaticRecordingChoice) -> Void

    /// 走行ルート記録セクションの内容を生成するビルダーです。
    @ViewBuilder let routeRecordingContent: () -> RouteRecordingContent

    /// 記録開始方法の選択画面を生成します。
    ///
    /// 責務: 選択コールバックと走行ルート設定セクション用コンテンツビルダーを保持します。
    /// - Parameters:
    ///   - select: 記録開始方法の選択通知クロージャ。
    ///   - routeRecordingContent: 走行ルート設定セクションを描画するビュービルダー。
    init(
        select: @escaping (AutomaticRecordingChoice) -> Void,
        @ViewBuilder routeRecordingContent: @escaping () -> RouteRecordingContent
    ) {
        self.select = select
        self.routeRecordingContent = routeRecordingContent
    }

    /// 左揃え見出し、記録開始方法セクション、走行ルート設定セクションを縦に並べた選択画面を提供します。
    ///
    /// 責務: 選択肢の違いと任意の走行ルート記録設定をセクション見出しで分離して提示し、選ばれた選択肢を型付き値で通知します。
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: IOSAutomaticRecordingChoiceMetrics.sectionSpacing) {
                heading
                recordingModeSection
                if RouteRecordingContent.self != EmptyView.self {
                    routeRecordingSection
                }
            }
            .padding(.horizontal, IOSAutomaticRecordingChoiceMetrics.horizontalPadding)
            .padding(.top, IOSAutomaticRecordingChoiceMetrics.topPadding)
            .padding(.bottom, IOSAutomaticRecordingChoiceMetrics.bottomPadding)
        }
        .scrollIndicators(.hidden)
        .background(DesignColorTokens.backgroundGrouped)
        .interactiveDismissDisabled(true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-automatic-recording-choice-screen")
    }

    /// 車両検知時の記録開始方法を選ぶ2択セクションです。
    private var recordingModeSection: some View {
        VStack(alignment: .leading, spacing: IOSAutomaticRecordingChoiceMetrics.sectionHeaderSpacing) {
            sectionHeader(AutomaticRecordingChoicePromptContent.recordingModeSectionTitleKey)
            VStack(spacing: IOSAutomaticRecordingChoiceMetrics.optionSpacing) {
                ForEach(AutomaticRecordingChoicePromptContent.choices) { choice in
                    IOSAutomaticRecordingChoiceOptionButton(choice: choice) { select(choice) }
                }
            }
        }
    }

    /// 任意設定である走行ルート（GPS）記録セクションです。
    private var routeRecordingSection: some View {
        VStack(alignment: .leading, spacing: IOSAutomaticRecordingChoiceMetrics.sectionHeaderSpacing) {
            sectionHeader(AutomaticRecordingChoicePromptContent.routeRecordingSectionTitleKey)
            routeRecordingContent()
        }
    }

    /// セクション見出しラベルを生成します。
    ///
    /// 責務: ローカライズキーを見出し用フォントと第2階層テキスト色で描画します。
    /// - Parameter key: セクション見出しのローカライズキー。
    /// - Returns: 整形済みセクション見出しビュー。
    private func sectionHeader(_ key: String) -> some View {
        Text(LocalizedStringKey(key))
            .font(DesignTypographyTokens.footnote.weight(.semibold))
            .foregroundStyle(DesignColorTokens.textSecondary)
    }

    /// 画面の目的と後から変更できることを示す見出しです。
    private var heading: some View {
        VStack(alignment: .leading, spacing: IOSAutomaticRecordingChoiceMetrics.headingSpacing) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.system(size: IOSAutomaticRecordingChoiceMetrics.heroIconFontSize, weight: .semibold))
                .foregroundStyle(DesignColorTokens.accentCyan)
                .frame(
                    width: IOSAutomaticRecordingChoiceMetrics.heroIconSize,
                    height: IOSAutomaticRecordingChoiceMetrics.heroIconSize
                )
                .background(
                    DesignColorTokens.accentCyan.opacity(IOSAutomaticRecordingChoiceMetrics.heroIconFillOpacity),
                    in: DesignRadiusTokens.shape(IOSAutomaticRecordingChoiceMetrics.heroIconCornerRadius)
                )
                .accessibilityHidden(true)

            Text(LocalizedStringKey(AutomaticRecordingChoicePromptContent.titleKey))
                .font(DesignTypographyTokens.screenTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)

            Text(LocalizedStringKey(AutomaticRecordingChoicePromptContent.messageKey))
                .font(DesignTypographyTokens.subheadline.weight(.medium))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension IOSAutomaticRecordingChoiceView where RouteRecordingContent == EmptyView {
    /// 走行ルート設定セクションを含めない標準の記録開始方法選択画面を生成します。
    ///
    /// 責務: 走行ルートスロットを省略した呼び出し元向けに `EmptyView` で初期化します。
    /// - Parameter select: 記録開始方法の選択通知クロージャ。
    init(select: @escaping (AutomaticRecordingChoice) -> Void) {
        self.init(select: select) {
            EmptyView()
        }
    }
}
#endif
