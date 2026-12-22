import Foundation
import ZD8Domain

/// 一括ダウンロード完了時（全件成功または部分失敗）の集計結果です。
nonisolated struct BatchRawDownloadResult: Equatable, Sendable {
    /// 開始時点で抽出した未ダウンロード見積りです。
    let initialEstimate: BatchRawDownloadEstimate
    /// 今回の実行でローカル復元まで完了したセッション識別子一覧です。
    let restoredSessionIDs: [ConnectionSessionID]
    /// 実行直前確認で対象外（既復元・墓石・削除済み等）となりスキップしたセッション識別子一覧です。
    let skippedSessionIDs: [ConnectionSessionID]
    /// CloudKit 取得または整合性検証・復元に失敗したセッション識別子一覧です。
    let failedSessionIDs: [ConnectionSessionID]
    /// 完了時点の最新ローカル状態から再計算した未ダウンロード残件数・推定容量です。
    let remainingEstimate: BatchRawDownloadEstimate

    /// 開始時点で抽出した対象件数です。
    var initialTargetCount: Int { initialEstimate.totalCount }

    /// 開始時点で抽出した推定合計容量（バイト数）です。
    var initialEstimatedBytes: Int64 { initialEstimate.totalEstimatedBytes }

    /// 今回の実行で復元成功した件数です。
    var restoredCount: Int { restoredSessionIDs.count }

    /// 実行直前確認でスキップした件数です。
    var skippedCount: Int { skippedSessionIDs.count }

    /// 今回の実行で失敗した件数です。
    var failedCount: Int { failedSessionIDs.count }
}
