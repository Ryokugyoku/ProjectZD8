#if os(iOS)
import SwiftUI

/// iPhone の解析の「交通規制との照合」で、結果が出ていない間の段階（待ち・照合中・未取得案内・失敗）を表示します。
struct IOSSessionLogAnalysisRoadRegulationStatus: View {
    /// 照合の段階です。`loaded` では何も描きません。
    let status: SessionRoadRegulationReviewStatus
    /// 再試行の要求を送出します。
    let onRetry: () -> Void
    /// 段階の文言キーと記号の表引きです。
    private let keys = SessionRoadRegulationReviewTextKeys()

    /// 段階に応じた表示を描画します。
    ///
    /// 責務: 文言キーがある段階だけ、進捗・未取得時の自動再照合案内・失敗時の再試行を中央に置きます。
    var body: some View {
        if let messageKey = keys.statusMessageKey(for: status) {
            VStack(spacing: IOSRoadRegulationReviewMetrics.statusSpacing) {
                indicator
                Text(LocalizedStringKey(messageKey))
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(textColor)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if status == .failed {
                    Button("history.route.retry", action: onRetry)
                        .buttonStyle(.bordered)
                        .tint(DesignColorTokens.accentCyan)
                        .accessibilityIdentifier("ios-analysis-road-regulation-retry")
                }
            }
            .padding(DesignSpacingTokens.md)
            .frame(maxWidth: .infinity, minHeight: IOSRoadRegulationReviewMetrics.statusMinHeight)
            .background(
                DesignColorTokens.backgroundSecondary,
                in: DesignRadiusTokens.shape(DesignRadiusTokens.md)
            )
            .accessibilityIdentifier(status == .noRegulationData ? "ios-analysis-road-regulation-no-data" : "ios-analysis-road-regulation-status")
        }
    }

    /// 段階の記号または進捗表示です。
    @ViewBuilder
    private var indicator: some View {
        if let systemImage = keys.statusSystemImage(for: status) {
            Image(systemName: systemImage)
                .font(.system(size: IOSRoadRegulationReviewMetrics.statusIconSize))
                .foregroundStyle(iconColor)
                .accessibilityHidden(true)
        } else {
            ProgressView()
                .tint(DesignColorTokens.accentCyan)
        }
    }

    /// 段階に応じたアイコン色です。
    private var iconColor: Color {
        switch status {
        case .failed: DesignColorTokens.destructiveRed
        case .noRegulationData: DesignColorTokens.accentCyan
        default: DesignColorTokens.textSecondary
        }
    }

    /// 段階に応じた文言色です。
    private var textColor: Color {
        switch status {
        case .failed, .noRegulationData: DesignColorTokens.textPrimary
        default: DesignColorTokens.textSecondary
        }
    }
}
#endif
