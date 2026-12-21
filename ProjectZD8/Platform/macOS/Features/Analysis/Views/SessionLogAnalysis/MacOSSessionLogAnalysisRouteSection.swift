#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS の解析画面の「ルート」表示です。色分けした走行ルート地図と、上下 2 段の指標・標高連動チャートを描画します。
///
/// ライフサイクル開始（`sessionShown`）は画面ルート `MacOSSessionLogAnalysisView` の `.task(id:)` に一本化しており、
/// この View 側では重複 `.onAppear` を行いません。
struct MacOSSessionLogAnalysisRouteSection: View {
    /// 表示するセッションです。
    let session: ConnectionSession
    /// 走行ルートの表示状態です。
    let state: RouteAnalysisState
    /// 走行サマリー（距離バッジ算出用）です。
    let performanceSummary: SessionPerformanceSummary
    /// 走行ルートの型付き操作を送出します。
    let send: (RouteAnalysisAction) -> Void
    /// 状態から地図の場所に出す内容を決める判定です。
    private let contentPolicy = RouteAnalysisSectionContentPolicy()

    /// ルート地図と連動チャート、または読込・不可・失敗状態を描画します。
    ///
    /// 責務: `.ready` 時は大画面地図カードと上下 2 段連動チャートカードを縦に並べ、確定状態では環境カードも描画します。
    var body: some View {
        let content = contentPolicy.content(for: state)
        Group {
            if case let .ready(layers) = content {
                VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                    MacOSSessionLogAnalysisRouteMapCard(
                        session: session,
                        state: state,
                        performanceSummary: performanceSummary,
                        layers: layers,
                        onSelectColorSource: { send(.colorSourceSelected($0)) },
                        onCoordinateSelected: { send(.mapCoordinateSelected($0)) }
                    )
                    environmentCard
                    MacOSSessionLogAnalysisLinkedChartsCard(
                        metricChart: state.metricChart,
                        elevationChart: state.elevationChart,
                        highlightedTimeRanges: state.highlightedTimeRanges,
                        cursor: state.cursor,
                        onSelectDate: { send(.timeSelected($0)) }
                    )
                }
            } else if content.showsEnvironmentSummary, state.environmentSummary != nil {
                VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                    statusCard(for: content)
                    environmentCard
                }
            } else {
                statusCard(for: content)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-analysis-route-section")
    }

    /// 読込中・利用不可・失敗のステータスカードです。
    ///
    /// 責務: `MacOSSessionLogAnalysisRouteStatus` をカードサーフェスで包んで返します。
    private func statusCard(for content: RouteAnalysisSectionContent) -> some View {
        MacOSSessionLogAnalysisRouteStatus(content: content) { send(.retryRequested) }
            .padding(DesignSpacingTokens.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// 走行環境サマリーが存在する場合に表示する環境カードです。
    @ViewBuilder
    private var environmentCard: some View {
        if let environmentSummary = state.environmentSummary {
            MacOSSessionLogAnalysisEnvironmentCard(
                summary: environmentSummary,
                onRetry: { send(.retryEnvironmentRequested) }
            )
        }
    }
}
#endif
