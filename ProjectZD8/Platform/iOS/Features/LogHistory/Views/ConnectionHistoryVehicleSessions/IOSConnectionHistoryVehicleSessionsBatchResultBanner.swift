#if os(iOS)
import SwiftUI

/// 一括操作の完了結果・部分失敗・キャンセルを非破壊バナー行として描画します。
struct IOSConnectionHistoryVehicleSessionsBatchResultBanner: View {
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 表示する一括操作結果バナーです。
    let banner: ConnectionHistoryBatchResultBanner
    /// 結果バナーの消去操作を Application へ通知します。
    let send: (ConnectionHistoryAction) -> Void

    /// トーン別のアイコン、見出し、件数サマリー、失敗理由、閉じるボタンを描画します。
    ///
    /// 責務: 一括処理の成功・部分失敗・全失敗・キャンセル内容を UI ロックせず一覧上部に表示します。
    var body: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.md) {
            Image(systemName: iconName)
                .font(.title3.weight(.semibold))
                .foregroundStyle(accentColor)
                .frame(width: 32, height: 32)
                .background(accentColor.opacity(0.14), in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey(banner.titleKey))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(summaryText)
                    .designNumericFont(DesignTypographyTokens.footnote.weight(.medium))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                if !banner.summary.failureReasons.isEmpty {
                    failureReasonsList
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            dismissButton
        }
        .padding(.vertical, DesignSpacingTokens.xs)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-history-batch-result-banner")
    }

    /// 失敗理由キーの一覧表示です。
    private var failureReasonsList: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(banner.summary.failureReasons, id: \.self) { reasonKey in
                Text(LocalizedStringKey(reasonKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// バナーを閉じるボタンです。
    private var dismissButton: some View {
        Button {
            send(.batchResultDismissed)
        } label: {
            Image(systemName: "xmark")
                .font(DesignTypographyTokens.caption.weight(.bold))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text("history.error.dismiss"))
        .accessibilityIdentifier("ios-history-batch-result-dismiss")
    }

    /// 成功・失敗件数を含むサマリー文字列です。
    private var summaryText: String {
        let format = ConnectionHistoryLocalizationBundle.localizedString(
            "history.batch.result.summary",
            locale: locale
        )
        return String(
            format: format,
            locale: locale,
            Int64(banner.summary.succeededCount),
            Int64(banner.summary.failedCount)
        )
    }

    /// トーンに対応するアクセントカラーです。
    private var accentColor: Color {
        switch banner.tone {
        case .success: DesignColorTokens.accentCyan
        case .warning: DesignColorTokens.warningPeakOrange
        case .error: DesignColorTokens.destructiveRed
        }
    }

    /// トーンに対応する SF Symbol 名です。
    private var iconName: String {
        switch banner.tone {
        case .success: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .error: "exclamationmark.octagon.fill"
        }
    }
}
#endif
