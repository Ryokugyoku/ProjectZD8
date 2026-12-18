import Foundation

/// セッション解析の状態から、画面の本文に出す内容を決めます。SwiftUI に依存しない純粋型です。
///
/// iOS と macOS の解析画面で共有します。
nonisolated struct SessionLogAnalysisContentPolicy: Sendable {
    /// 判定を生成します。
    ///
    /// 責務: 状態を持たない判定を作ります。
    init() {}

    /// 解析状態に対応する本文の内容を返します。
    ///
    /// 責務: 読込段階と時系列の有無を、確認待ち・取得中・初回読込中・失敗・部分失敗・空・解析結果のいずれかへ変換します。
    /// - Parameter state: 画面へ公開されている解析状態。
    /// - Returns: 段階に応じた本文内容。`.failed` 時は時系列があれば `.partialFailure`、無ければ `.failed` を返します。
    func content(for state: SessionLogAnalysisState) -> SessionLogAnalysisContent {
        let hasTimeline = !state.timeline.isEmpty
        switch state.phase {
        case .idle:
            return .initialLoading
        case .awaitingDownloadConfirmation:
            return .awaitingDownloadConfirmation(byteCount: state.downloadPrompt?.byteCount ?? 0)
        case .downloading:
            return .downloading(progress: state.downloadProgress ?? 0)
        case .loading:
            return hasTimeline ? .results(showsProgress: true) : .initialLoading
        case .failed:
            let key = state.failureKey ?? "analysis.timeline.error.storage"
            return hasTimeline
                ? .partialFailure(failureKey: key, loadedCount: state.timeline.count, totalCount: state.totalSampleCount)
                : .failed(failureKey: key)
        case .loaded:
            return hasTimeline ? .results(showsProgress: false) : .empty
        }
    }
}
