import Foundation

/// 一括ダウンロード処理の現在段階です。
nonisolated enum AnalysisBatchDownloadPhase: Equatable, Sendable {
    /// 待機中です。
    case idle
    /// 対象件数・推定容量を見積り中です。
    case estimating
    /// 1 セッション単位の排他区間で順次ダウンロード中です。
    case downloading(BatchRawDownloadProgress)
    /// 全対象の処理が完了しました。
    case completed(restoredCount: Int, skippedCount: Int)
    /// 一部のセッションが失敗し、復元成功分を保持した状態で終了しました。
    case completedWithPartialFailure(restoredCount: Int, failedCount: Int)
    /// 致命的エラーにより開始または完了処理が失敗しました。
    case failed

    /// 見積りまたはダウンロードを実行中かどうかを返します。
    var isRunning: Bool {
        switch self {
        case .estimating, .downloading:
            return true
        case .idle, .completed, .completedWithPartialFailure, .failed:
            return false
        }
    }
}
