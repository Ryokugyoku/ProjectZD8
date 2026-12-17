#if os(iOS)
import SwiftUI

/// iPhone のセッション詳細で、観測済みの停止理由とユーザーの確認状態を表示します。
struct IOSConnectionSessionDetailStopReviewCard: View {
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
    /// 責務: 停止の確認状態に応じて、オレンジ警告の確認カードまたは承認済み表示を描画します。
    var body: some View {
        if needsStopReview {
            reviewCard
        } else if isUserAccepted {
            Label("history.stop_review.accepted", systemImage: "checkmark.seal.fill")
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.connectedGreen)
                .padding(.vertical, DesignSpacingTokens.xs)
        }
    }

    /// 停止理由の本文と確認ボタンを持つカード内容です。
    private var reviewCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            HStack(spacing: DesignSpacingTokens.sm) {
                WarningTriangleIcon(size: 18)
                Text("history.stop_review.card.title")
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
            }
            Text(LocalizedStringKey(messageKey))
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("history.stop_review.card.action", action: onReview)
                .buttonStyle(.borderedProminent)
                .tint(DesignColorTokens.warningPeakOrange)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.vertical, DesignSpacingTokens.xs)
    }
}
#endif
