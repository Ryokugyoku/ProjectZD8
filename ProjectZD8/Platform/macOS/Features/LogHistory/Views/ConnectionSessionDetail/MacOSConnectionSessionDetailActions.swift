#if os(macOS)
import SwiftUI

/// macOS のセッション詳細上部バーで、戻る（ドリルダウン時のみ）・タイトル・ログ分析・削除操作を表示します。
struct MacOSConnectionSessionDetailActions: View {
    /// ドリルダウン遷移時に戻るボタンを表示するかを示します（2 ペイン埋め込み時は `false`）。
    let showsBackButton: Bool
    /// 見出しに表示するセッション名（車両名）です。
    let vehicleTitle: String
    /// 見出しの補助に表示する開始日時です。
    let startedAt: Date
    /// 削除操作を表示するかを示します。終了済みのセッションだけ `true` です。
    let canDelete: Bool
    /// 表示対象を全端末から削除している途中かを示します。
    let isDeleting: Bool
    /// 車両セッション一覧へ戻る操作です。
    let onBack: () -> Void
    /// ログデータ解析画面を開く操作です。
    let onOpenAnalysis: () -> Void
    /// 削除の要求を送出します。
    let onDelete: () -> Void

    /// 上部操作バーにタイトル・解析開始ボタン・戻る/削除ボタンを並べます。
    ///
    /// 責務: インライン表示時は戻るボタンを隠し、ドリルダウン時のみ戻る操作を表示した上で主要操作を配置します。
    var body: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            if showsBackButton {
                Button(action: onBack) {
                    Label("history.detail.back", systemImage: "chevron.left")
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("macos-history-session-back")
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(vehicleTitle)
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .lineLimit(1)
                Text(startedAt, format: .dateTime.year().month().day().hour().minute())
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }

            Spacer(minLength: DesignSpacingTokens.sm)

            Button(action: onOpenAnalysis) {
                Label("analysis.open", systemImage: "chart.xyaxis.line")
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .accessibilityIdentifier("macos-history-open-analysis")

            if canDelete {
                deleteButton
            }
        }
        .padding(.horizontal, DesignSpacingTokens.xl)
        .padding(.vertical, DesignSpacingTokens.md)
        .background(DesignColorTokens.backgroundElevated)
    }

    /// 削除中は進捗表示に切り替わる削除ボタンです。
    private var deleteButton: some View {
        Button(role: .destructive, action: onDelete) {
            if isDeleting {
                ProgressView()
                    .controlSize(.small)
            } else {
                Label("history.delete.button", systemImage: "trash")
            }
        }
        .buttonStyle(.bordered)
        .tint(DesignColorTokens.destructiveRed)
        .disabled(isDeleting)
        .accessibilityIdentifier("macos-history-delete-session")
    }
}
#endif
