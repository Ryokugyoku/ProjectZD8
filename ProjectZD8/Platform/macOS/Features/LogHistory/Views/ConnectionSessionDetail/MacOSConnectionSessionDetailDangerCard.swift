#if os(macOS)
import SwiftUI

/// macOS のセッション詳細最下部に配置し、セッション完全削除などの危険な操作を提供するカードです。
struct MacOSConnectionSessionDetailDangerCard: View {
    /// 削除操作を実行できるかを示します。終了済みのセッションだけ `true` です。
    let canDelete: Bool
    /// 表示対象を全端末から削除している途中かを示します。
    let isDeleting: Bool
    /// 削除の要求を送出します。
    let onDelete: () -> Void

    /// 危険操作の見出し・注意説明・赤い削除ボタンを最下部カードとして描画します。
    ///
    /// 責務: 進行中セッションでは非表示とし、終了済みセッションだけ誤操作しにくい分離領域へ削除導線を配置します。
    var body: some View {
        if canDelete {
            let shape = DesignRadiusTokens.shape(DesignRadiusTokens.lg)
            HStack(alignment: .center, spacing: DesignSpacingTokens.lg) {
                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    Label("history.detail.danger.title", systemImage: "exclamationmark.triangle.fill")
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.destructiveRed)
                    Text("history.detail.danger.delete_description")
                        .font(DesignTypographyTokens.footnote)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: DesignSpacingTokens.md)
                deleteButton
            }
            .padding(DesignSpacingTokens.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DesignColorTokens.destructiveRed.opacity(0.06), in: shape)
            .overlay {
                shape.strokeBorder(DesignColorTokens.destructiveRed.opacity(0.28), lineWidth: 1)
            }
        }
    }

    /// 削除中は進捗表示に切り替わる赤い削除ボタンです。
    private var deleteButton: some View {
        Button(role: .destructive, action: onDelete) {
            if isDeleting {
                ProgressView()
                    .controlSize(.small)
            } else {
                Label("history.delete.button", systemImage: "trash")
            }
        }
        .buttonStyle(.borderedProminent)
        .tint(DesignColorTokens.destructiveRed)
        .disabled(isDeleting)
        .accessibilityIdentifier("macos-history-delete-session")
    }
}
#endif
