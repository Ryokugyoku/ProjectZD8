#if os(macOS)
import SwiftUI

/// macOS のセッション詳細で、走行ルートの地図を出せない間の表示（取得中・理由・失敗）を描きます。
struct MacOSConnectionSessionDetailRouteStatus: View {
    /// 走行ルートの読み込みの段階です。`loaded` の時は何も描きません。
    let phase: DrivingRouteDetailPhase
    /// 読み込みの再試行を送出します。
    let onRetry: () -> Void

    /// 段階ごとの表示を描画します。
    ///
    /// 責務: 取得中は不確定の進捗、理由はアイコンと文言と注記、失敗は警告と文言と再試行を描きます。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            switch phase {
            case .idle, .waitingForAccount:
                ProgressView()
                    .controlSize(.small)
            case .loading:
                cloudLoading
            case .unavailable(let absence, let noticeKeys):
                message(absence.messageKey, systemImage: absence.systemImage, color: DesignColorTokens.textSecondary)
                MacOSConnectionSessionDetailRouteNotices(noticeKeys: noticeKeys)
            case .failed(let failure):
                message(failure.messageKey, systemImage: "exclamationmark.triangle.fill", color: DesignColorTokens.destructiveRed)
                if failure.isRetryable {
                    Button("history.route.retry", action: onRetry)
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("macos-history-route-retry")
                }
            case .loaded:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, minHeight: MacOSDrivingRouteDetailMetrics.statusMinHeight, alignment: .leading)
    }

    /// iCloud から取得中であることを示す不確定の進捗です。
    private var cloudLoading: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            ProgressView()
                .controlSize(.small)
            Label("history.route.loading.cloud", systemImage: "icloud.and.arrow.down")
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }

    /// アイコンと文言を横に並べます。
    ///
    /// 責務: 状態を示すシステムアイコンとローカライズ済み理由文言を折り返し可能に横並び配置します。
    private func message(_ key: String, systemImage: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            Image(systemName: systemImage)
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(color)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(key))
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
#endif
