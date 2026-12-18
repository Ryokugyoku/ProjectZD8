#if os(macOS)
import SwiftUI

/// macOS の解析の「ルート」表示で、地図の場所に出す取得中・描けない理由・失敗を描きます。
///
/// 空の地図は出さず、内容ごとにアイコンと文言だけを描きます。
struct MacOSSessionLogAnalysisRouteStatus: View {
    /// 地図の場所に出す内容です。地図を描ける内容では何も描きません。
    let content: RouteAnalysisSectionContent
    /// 読み込みの再試行を送出します。
    let onRetry: () -> Void

    /// 内容ごとの表示を描画します。
    ///
    /// 責務: 表示前・取得中は進捗、理由はアイコンと文言、失敗は警告と再試行ボタンを描きます。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            switch content {
            case .loading(let isLoadingRoute):
                if isLoadingRoute {
                    cloudLoading
                } else {
                    ProgressView()
                        .controlSize(.small)
                }
            case let .unavailable(reasonKey, systemImage):
                message(reasonKey, systemImage: systemImage, color: DesignColorTokens.textSecondary)
            case let .failed(messageKey, isRetryable):
                message(messageKey, systemImage: "exclamationmark.triangle.fill", color: DesignColorTokens.destructiveRed)
                if isRetryable {
                    Button("history.route.retry", action: onRetry)
                        .buttonStyle(.borderedProminent)
                        .tint(DesignColorTokens.accentCyan)
                        .accessibilityIdentifier("macos-analysis-route-retry")
                }
            case .ready:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, minHeight: MacOSRouteAnalysisMetrics.statusMinHeight, alignment: .leading)
    }

    /// iCloud から取得中であることを示す不確定の進捗です。
    private var cloudLoading: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            ProgressView()
                .controlSize(.small)
            Label("history.route.loading.cloud", systemImage: "icloud.and.arrow.down")
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }

    /// アイコンと文言を横に並べます。
    ///
    /// 責務: 理由・失敗の文言キーを `LocalizedStringKey` に包み、指定色のアイコンを添えて描きます。
    /// - Parameters:
    ///   - key: 文言のローカライズキー。
    ///   - systemImage: SF Symbols の名前。
    ///   - color: アイコンの色。
    /// - Returns: アイコンと文言の View。
    private func message(_ key: String, systemImage: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.md) {
            Image(systemName: systemImage)
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(color)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(key))
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
#endif
