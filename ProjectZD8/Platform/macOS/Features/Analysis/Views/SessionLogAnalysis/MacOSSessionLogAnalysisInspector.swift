#if os(macOS)
import SwiftUI

/// macOS のセッション解析画面右側に配置する固定幅（300pt）の Inspector ペインです。
///
/// 交通規制照合サマリー・フィルター・一覧、取得済み PID の最大値・平均値統計、および出典・注意書きを縦に配置します。
struct MacOSSessionLogAnalysisInspector: View {
    /// PID 時系列解析の状態です。
    let analysisState: SessionLogAnalysisState
    /// 交通規制の照合の表示状態です。
    let roadRegulationReviewState: SessionRoadRegulationReviewState
    /// 交通規制の照合の型付き操作を送出します。
    let sendRoadRegulationReview: (SessionRoadRegulationReviewAction) -> Void
    /// 交通規制の一覧行を選んだときの操作を送出します。
    let onSelectRoadRegulationRow: (SessionRoadRegulationReviewRow) -> Void

    /// 右 Inspector ペインを描画します。
    ///
    /// 責務: 交通規制照合セクション・代表統計カード・注意書き/出典を 300pt 固定幅のスクロールペインへ並べます。
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                MacOSSessionLogAnalysisRoadRegulationSection(
                    state: roadRegulationReviewState,
                    send: sendRoadRegulationReview,
                    onSelectRow: onSelectRoadRegulationRow
                )

                let summaryStats = SessionAnalysisSummaryStats(pidSeries: analysisState.pidSeries)
                if !summaryStats.isEmpty {
                    dividerLine
                    MacOSSessionLogAnalysisSummaryStatsCard(stats: summaryStats)
                }

                dividerLine
                MacOSSessionLogAnalysisRoadRegulationAttribution(
                    attribution: roadRegulationReviewState.attribution,
                    showsDetails: roadRegulationReviewState.status == .loaded
                )
            }
            .padding(DesignSpacingTokens.lg)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(width: MacOSRouteAnalysisMetrics.inspectorWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(DesignColorTokens.backgroundElevated)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-analysis-inspector")
    }

    /// セクション間の 1pt ヘアライン区切り線です。
    private var dividerLine: some View {
        Rectangle()
            .fill(DesignColorTokens.separator)
            .frame(height: 1)
    }
}
#endif
