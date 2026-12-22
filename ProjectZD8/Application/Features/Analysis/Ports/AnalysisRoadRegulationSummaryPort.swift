import Foundation
import ZD8Domain

/// `Analysis` 層から `RoadRegulation` 具象型へ依存せず、複数セッション横断の交通規制集計を取得するポートです。
@MainActor
protocol AnalysisRoadRegulationSummaryPort: Sendable {
    /// 指定セッション群の交通規制順守サマリーをセッション単位キャッシュ付きで集計します。
    ///
    /// 責務: `SessionFingerprint`＋有効データセット識別子をキーにセッション単位で結果をキャッシュし、
    /// `.removed` セッション（車速 Raw 不在）を除外しつつ 1 セッションごとに `Task.yield()`・キャンセル確認を行います。
    /// - Parameter sessions: 対象車両の接続セッション一覧（墓石除外済み）。
    /// - Returns: セッション単位サマリーを含む横断交通規制集計結果。
    /// - Throws: リポジトリエラーまたは `CancellationError`。
    func summarize(sessions: [ConnectionSession]) async throws -> AnalysisRoadRegulationSummary
}
