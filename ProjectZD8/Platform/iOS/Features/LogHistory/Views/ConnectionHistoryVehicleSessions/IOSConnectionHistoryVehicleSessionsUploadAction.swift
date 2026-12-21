#if os(iOS)
import SwiftUI
import ZD8Domain

/// 1件のセッションに現在必要な手動アップロード操作(通常、再試行、進捗)です。
struct IOSConnectionHistoryVehicleSessionsUploadAction: View {
    /// アップロード操作を表示するセッションです。
    let session: ConnectionSession
    /// 送信中のセッションIDです。どれも送信中でなければ `nil`。
    let uploadingSessionID: ConnectionSessionID?
    /// 送信中アップロードの進捗(0〜1)です。
    let uploadProgress: Double?
    /// アップロード操作をApplicationへ通知します。
    let send: (ConnectionHistoryAction) -> Void

    /// 現在の転送状態に対応する見た目のアップロードボタンを描画します。
    ///
    /// 責務: 1件の手動送信可能なセッションを、表示の種類に応じたアップロード操作へ配置します。
    var body: some View {
        Button {
            send(.sessionUploadRequested(session.id))
        } label: {
            switch IOSConnectionHistoryUploadActionStyle.style(for: session, uploadingSessionID: uploadingSessionID) {
            case .inProgress: progressLabel
            case .retry: retryLabel
            case .upload: uploadLabel
            }
        }
        .disabled(uploadingSessionID != nil)
        .accessibilityIdentifier("ios-history-upload-\(session.id.rawValue.uuidString)")
    }

    /// 送信中の進捗バーと割合です。
    private var progressLabel: some View {
        VStack(spacing: DesignSpacingTokens.sm) {
            ProgressView(value: uploadProgress ?? 0, total: 1)
                .progressViewStyle(.linear)
                .tint(DesignColorTokens.accentCyan)
            HStack {
                Text("history.upload.in_progress")
                Spacer()
                Text(uploadProgress ?? 0, format: .percent.precision(.fractionLength(0)))
                    .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
            }
            .font(DesignTypographyTokens.subheadline.weight(.semibold))
            .foregroundStyle(DesignColorTokens.textPrimary)
        }
        .padding(.vertical, DesignSpacingTokens.xs)
    }

    /// 転送失敗後の再試行の案内です。
    private var retryLabel: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Image(systemName: "arrow.clockwise")
                .font(.body.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(
                    DesignColorTokens.destructiveRed,
                    in: DesignRadiusTokens.shape(DesignRadiusTokens.button)
                )
            VStack(alignment: .leading, spacing: 2) {
                Text("history.upload.retry")
                    .font(DesignTypographyTokens.subheadline.weight(.bold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("history.upload.retry.description")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: DesignSpacingTokens.xs)
            Image(systemName: "chevron.right")
                .font(DesignTypographyTokens.caption.weight(.bold))
                .foregroundStyle(DesignColorTokens.destructiveRed)
        }
        .padding(.vertical, DesignSpacingTokens.xs)
    }

    /// 通常のアップロード操作のラベルです。
    private var uploadLabel: some View {
        Label("history.upload.button", systemImage: "icloud.and.arrow.up")
            .font(DesignTypographyTokens.subheadline.weight(.semibold))
            .foregroundStyle(DesignColorTokens.accentCyan)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
