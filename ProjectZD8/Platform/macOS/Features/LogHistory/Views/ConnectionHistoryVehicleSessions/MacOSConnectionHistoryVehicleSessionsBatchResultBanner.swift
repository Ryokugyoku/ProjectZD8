#if os(macOS)
import SwiftUI

/// 一括操作の完了・部分失敗・キャンセル結果を一覧上部に非破壊表示するバナーです。
struct MacOSConnectionHistoryVehicleSessionsBatchResultBanner: View {
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 表示する一括操作結果バナーのモデルです。
    let banner: ConnectionHistoryBatchResultBanner
    /// バナーを閉じる操作などを Application へ通知します。
    let send: (ConnectionHistoryAction) -> Void

    /// トーンに応じた色・アイコン・件数サマリー・代表失敗理由・閉じるボタンを描画します。
    ///
    /// 責務: 一括処理完了後の結果と部分失敗内訳を、画面操作を阻害しないバナーとして配置します。
    var body: some View {
        let accentColor = color(for: banner.tone)
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            Image(systemName: iconName(for: banner.tone))
                .font(DesignTypographyTokens.callout)
                .foregroundStyle(accentColor)
                .padding(.top, 1)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey(banner.titleKey))
                    .font(DesignTypographyTokens.callout.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(verbatim: summaryText)
                    .designNumericFont(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                failureReasonsView
            }

            Spacer(minLength: DesignSpacingTokens.xs)

            Button {
                send(.batchResultDismissed)
            } label: {
                Image(systemName: "xmark")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
            }
            .buttonStyle(.borderless)
            .foregroundStyle(DesignColorTokens.textSecondary)
            .accessibilityLabel(Text("history.error.dismiss"))
            .accessibilityIdentifier("macos-history-batch-result-dismiss")
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(accentColor.opacity(0.08), in: shape)
        .overlay {
            shape.strokeBorder(accentColor.opacity(0.32), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-history-batch-result-banner")
    }

    /// 失敗理由が 1 件以上ある場合に代表理由一覧を描画します。
    ///
    /// 責務: 重複排除済みの失敗理由キーをローカライズ文言として列挙します。
    @ViewBuilder
    private var failureReasonsView: some View {
        if !banner.summary.failureReasons.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(banner.summary.failureReasons, id: \.self) { reasonKey in
                    Text(LocalizedStringKey(reasonKey))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// 成功件数と失敗件数のサマリー文言を環境ロケールに従って整形します。
    ///
    /// 責務: `history.batch.result.summary` 書式へ成功・失敗件数を埋め込んだ表示文字列を返します。
    private var summaryText: String {
        let format = ConnectionHistoryLocalizationBundle.localizedString(
            "history.batch.result.summary",
            locale: locale
        )
        return String(
            format: format,
            locale: locale,
            Int64(max(0, banner.summary.succeededCount)),
            Int64(max(0, banner.summary.failedCount))
        )
    }

    /// バナーの深刻度トーンに応じたアクセントカラーを返します。
    ///
    /// 責務: DESIGN.md のカラー基準に従い成功はシアン、警告はオレンジ、全件失敗はレッドを選択します。
    /// - Parameter tone: バナーの深刻度トーン。
    /// - Returns: 対応する Design System カラー。
    private func color(for tone: ConnectionHistoryBatchResultBanner.Tone) -> Color {
        switch tone {
        case .success: DesignColorTokens.accentCyan
        case .warning: DesignColorTokens.warningPeakOrange
        case .error: DesignColorTokens.destructiveRed
        }
    }

    /// バナーの深刻度トーンに応じた SF Symbols アイコン名を返します。
    ///
    /// 責務: 成功・警告・エラーを視覚的に識別できるシステムアイコン名を選択します。
    /// - Parameter tone: バナーの深刻度トーン。
    /// - Returns: SF Symbols のアイコン識別子。
    private func iconName(for tone: ConnectionHistoryBatchResultBanner.Tone) -> String {
        switch tone {
        case .success: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .error: "exclamationmark.octagon.fill"
        }
    }
}
#endif
