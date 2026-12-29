import Foundation
import ZD8Domain

/// 1回の走行の交通規制の照合結果を返すポートです。App 層のアダプターが RoadRegulation の判定で実装します。
@MainActor protocol SessionRoadRegulationReviewPort {
    /// セッションの走行を交通規制データと照合します。
    ///
    /// 責務: 位置と車速を取得済みの交通規制データと照らし合わせ、判定の結果か、照合できない理由を値で返します。
    /// 投げるのは `CancellationError` と保存先のエラーで、握りつぶしません。
    /// - Parameter sessionID: 照合するセッションの ID。
    /// - Returns: 照合の結果。
    func review(sessionID: ConnectionSessionID) async throws -> SessionRoadRegulationReviewResult

    /// セッションの走行を交通規制データと照合し、通過都道府県の未取得・要更新状況も併せて返します。
    ///
    /// 責務: 位置軌跡から検出された通過県と手元データ／確認済み一覧との差分を含めて返します。
    /// 既定実装は `review(sessionID:)` の結果へ空の通過県状況を添えて返します。
    /// - Parameter sessionID: 照合するセッションの ID。
    /// - Returns: 照合結果と通過都道府県状況。
    func reviewWithPrefectures(sessionID: ConnectionSessionID) async throws -> SessionRoadRegulationReviewResult.WithPrefectures
}

extension SessionRoadRegulationReviewPort {
    /// 既定では既存の `review(sessionID:)` 結果に空の通過都道府県状況を添えて返します。
    ///
    /// 責務: 既存実装やテスト Fake の後方互換を保ちます。
    /// - Parameter sessionID: 照合するセッションの ID。
    /// - Returns: 照合結果と空の通過都道府県状況。
    func reviewWithPrefectures(sessionID: ConnectionSessionID) async throws -> SessionRoadRegulationReviewResult.WithPrefectures {
        SessionRoadRegulationReviewResult.WithPrefectures(result: try await review(sessionID: sessionID))
    }
}
