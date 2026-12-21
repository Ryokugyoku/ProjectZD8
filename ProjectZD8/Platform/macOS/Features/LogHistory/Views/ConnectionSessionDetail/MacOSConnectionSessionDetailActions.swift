#if os(macOS)
import SwiftUI

/// macOS のセッション詳細上部バーで、戻る（ドリルダウン時のみ）・タイトル・ログ分析操作を表示します。
struct MacOSConnectionSessionDetailActions: View {
    /// ドリルダウン遷移時に戻るボタンを表示するかを示します（2 ペイン埋め込み時は `false`）。
    let showsBackButton: Bool
    /// 見出しに表示するセッション名（車両名）です。
    let vehicleTitle: String
    /// 見出しの補助に表示する開始日時です。
    let startedAt: Date
    /// 車両セッション一覧へ戻る操作です。
    let onBack: () -> Void
    /// ログデータ解析画面を開く操作です。
    let onOpenAnalysis: () -> Void

    /// 上部操作バーにタイトル・解析開始ボタン・戻るボタンを並べます。
    ///
    /// 責務: インライン表示時は戻るボタンを隠し、ドリルダウン時のみ戻る操作を表示した上で主要操作「ログデータ解析」を配置します。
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
            .help("analysis.open.hint")
            .accessibilityIdentifier("macos-history-open-analysis")
        }
        .padding(.horizontal, DesignSpacingTokens.xl)
        .padding(.vertical, DesignSpacingTokens.md)
        .background(DesignColorTokens.backgroundElevated)
    }
}
#endif
