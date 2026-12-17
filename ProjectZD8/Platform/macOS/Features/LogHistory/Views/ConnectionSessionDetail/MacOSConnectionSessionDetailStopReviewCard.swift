#if os(macOS)
import SwiftUI

/// macOS のセッション詳細で、観測済みの停止理由とユーザーの確認状態を表示します。
struct MacOSConnectionSessionDetailStopReviewCard: View {
    /// 停止の確認が必要なセッションかを示します。
    let needsStopReview: Bool
    /// ユーザーが停止を自分の操作として承認済みかを示します。
    let isUserAccepted: Bool
    /// 確認カードの本文のローカライズキーです。
    let messageKey: String
    /// 停止の確認の要求を送出します。
    let onReview: () -> Void

    /// 確認が必要なら確認カードを、承認済みなら承認済みの表示を描画します。
    ///
    /// 責務: 停止の確認状態に応じて、確認カード・承認済み表示・非表示のいずれかを描画します。
    var body: some View {
        if needsStopReview {
            reviewCard
        } else if isUserAccepted {
            Label("history.stop_review.accepted", systemImage: "checkmark.seal.fill")
                .font(DesignTypographyTokens.footnote.weight(.semibold))
                .foregroundStyle(DesignColorTokens.connectedGreen)
                .padding(DesignSpacingTokens.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    DesignColorTokens.connectedGreen.opacity(0.08),
                    in: DesignRadiusTokens.shape(DesignRadiusTokens.md)
                )
        }
    }

    /// 停止理由の本文と確認ボタンを横に並べたカードです。
    private var reviewCard: some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        return HStack(spacing: DesignSpacingTokens.md) {
            WarningTriangleIcon(
                size: MacOSConnectionHistoryMetrics.warningIconSize,
                color: DesignColorTokens.warningPeakOrange
            )
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text("history.stop_review.card.title")
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(LocalizedStringKey(messageKey))
                    .font(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Spacer(minLength: DesignSpacingTokens.md)
            Button("history.stop_review.card.action", action: onReview)
                .buttonStyle(.borderedProminent)
                .tint(DesignColorTokens.warningPeakOrange)
        }
        .padding(DesignSpacingTokens.lg)
        .background(DesignColorTokens.warningPeakOrange.opacity(0.08), in: shape)
        .overlay {
            shape.strokeBorder(DesignColorTokens.warningPeakOrange.opacity(0.28), lineWidth: 1)
        }
    }
}
#endif
