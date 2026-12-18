#if os(macOS)
import SwiftUI

/// macOS の「交通規制との照合」で、照合の結果が出ていない間の段階（待ち・照合中・未取得案内・失敗）を描きます。
struct MacOSSessionLogAnalysisRoadRegulationStatus: View {
    /// 照合の段階です。`loaded` では何も描きません。
    let status: SessionRoadRegulationReviewStatus
    /// 照合の再試行を送出します。
    let onRetry: () -> Void
    /// 段階から文言キーと記号を引く表です。
    private let keys = SessionRoadRegulationReviewTextKeys()

    /// 段階ごとの表示を描画します。
    ///
    /// 責務: 記号のある段階（`.noRegulationData` の自動再照合案内含む）はアイコンと文言、
    /// 待機/照合中は進捗、失敗時は再試行ボタンを描きます。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            if let messageKey = keys.statusMessageKey(for: status) {
                HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
                    indicator
                    Text(LocalizedStringKey(messageKey))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if status == .failed {
                    Button("history.route.retry", action: onRetry)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .tint(DesignColorTokens.accentCyan)
                        .accessibilityIdentifier("macos-analysis-road-regulation-retry")
                }
            }
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, minHeight: MacOSRoadRegulationReviewMetrics.statusMinHeight, alignment: .topLeading)
        .designSurface(.contentGrouped(cornerRadius: DesignRadiusTokens.md))
        .accessibilityIdentifier(status == .noRegulationData ? "macos-analysis-road-regulation-no-data" : "macos-analysis-road-regulation-status")
    }

    /// 段階の記号、または進捗インジケータです。
    @ViewBuilder
    private var indicator: some View {
        if let systemImage = keys.statusSystemImage(for: status) {
            Image(systemName: systemImage)
                .font(DesignTypographyTokens.callout.weight(.semibold))
                .foregroundStyle(indicatorColor)
                .accessibilityHidden(true)
        } else {
            ProgressView()
                .controlSize(.small)
        }
    }

    /// 状態に応じたアイコン色です。
    private var indicatorColor: Color {
        switch status {
        case .failed: DesignColorTokens.destructiveRed
        case .noRegulationData: DesignColorTokens.accentCyan
        default: DesignColorTokens.textSecondary
        }
    }
}
#endif
