#if os(iOS)
import SwiftUI

/// iPhone のセッション詳細で、静的性能解析の画面へ進む操作を表示します。
struct IOSConnectionSessionDetailAnalysisButton: View {
    /// 解析を開く操作を送出します。
    let onOpen: () -> Void

    /// アイコン、見出し、補足、矢印を持つ解析への導線を描画します。
    ///
    /// 責務: 押すと解析を開く操作を送出する `.insetGrouped` 内の遷移行を描画します。
    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: DesignSpacingTokens.md) {
                Image(systemName: "chart.xyaxis.line")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .frame(width: 40, height: 40)
                    .background(
                        DesignColorTokens.accentCyan.opacity(0.12),
                        in: DesignRadiusTokens.shape(DesignRadiusTokens.md)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text("analysis.open")
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    Text("analysis.open.hint")
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(DesignTypographyTokens.caption.weight(.bold))
                    .foregroundStyle(DesignColorTokens.textTertiary)
            }
            .padding(.vertical, DesignSpacingTokens.xs)
        }
        .accessibilityIdentifier("ios-history-open-analysis")
    }
}
#endif
