#if os(iOS)
import SwiftUI

/// iPhone の解析画面の「ルート」の表示です。色分けした走行ルートの地図と、指標・標高の上下 2 段連動グラフを描画します。
struct IOSSessionLogAnalysisRouteSection: View {
    /// 走行ルートの表示状態です。
    let state: RouteAnalysisState
    /// 地図右上の距離ピルに表示する文字列です。未確定時は `nil` です。
    let distanceText: String?
    /// 走行ルートの型付き操作を送出します。
    let send: (RouteAnalysisAction) -> Void
    /// 状態から地図の場所に出す内容を決める判定です。
    private let contentPolicy = RouteAnalysisSectionContentPolicy()

    /// 地図カードと連動グラフカード、または読込段階のステータスカードを描画します。
    ///
    /// 責務: 画面ルートが開始した読込状態に応じ、地図カード・上下 2 段グラフカードまたはステータス表示へ変換し、確定状態では環境カードも描画します。
    var body: some View {
        Group {
            let content = contentPolicy.content(for: state)
            if case let .ready(layers) = content {
                VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                    IOSSessionLogAnalysisRouteMapCard(
                        layers: layers,
                        focus: state.cursor?.coordinate,
                        distanceText: distanceText,
                        colorSourceOptions: state.colorSourceOptions,
                        selectedColorSource: state.selectedColorSource,
                        noticeKeys: state.noticeKeys,
                        onColorSourceSelect: { send(.colorSourceSelected($0)) },
                        onCoordinateSelected: { send(.mapCoordinateSelected($0)) }
                    )
                    environmentCard
                    IOSSessionLogAnalysisLinkedChartsCard(
                        metricChart: state.metricChart,
                        elevationChart: state.elevationChart,
                        highlightedTimeRanges: state.highlightedTimeRanges,
                        cursor: state.cursor,
                        onTimeSelected: { send(.timeSelected($0)) }
                    )
                }
            } else if content.showsEnvironmentSummary, state.environmentSummary != nil {
                VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                    IOSSessionLogAnalysisRouteStatus(content: content) { send(.retryRequested) }
                    environmentCard
                }
            } else {
                IOSSessionLogAnalysisRouteStatus(content: content) { send(.retryRequested) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-analysis-route-section")
    }

    /// 走行環境サマリーが存在する場合に表示する環境カードです。
    @ViewBuilder
    private var environmentCard: some View {
        if let environmentSummary = state.environmentSummary {
            IOSSessionLogAnalysisEnvironmentCard(
                summary: environmentSummary,
                onRetry: { send(.retryEnvironmentRequested) }
            )
        }
    }
}
#endif
