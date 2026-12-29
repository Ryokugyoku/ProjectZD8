import Foundation
import ZD8Domain

/// 解析画面へ公開する、交通規制データ一括取得の進行状態スナップショットです。
///
/// `Analysis` 層が `RoadRegulation` 層の具象型へ直接依存しないよう、
/// 段階・エラーはローカライズキー文字列へ写した上で狭いポート経由で受け渡します。
nonisolated struct SessionRoadRegulationBatchImportSnapshot: Equatable, Sendable {
    /// 一括取得の現在の位相です。
    nonisolated enum Phase: Equatable, Sendable {
        /// 待機中。
        case idle
        /// 先頭で配布一覧を取得中。
        case fetchingCatalog
        /// 指定県を取り込み中（単県の段階文言キーつき）。
        case importing(prefecture: JapanesePrefectureCode, detailKey: String)
        /// 中止要求を受け付け、裏タスクと一時ファイル掃除の完了を待機中。
        case cancelling
        /// 一覧取得または途中県で失敗し、完了済み県を保持して停止中（エラー文言キーつき）。
        case partiallyFailed(failedPrefecture: JapanesePrefectureCode?, errorKey: String)
        /// 対象県の取り込みがすべて完了した直後。
        case completed(completedCount: Int)

        /// 一覧取得または県の取り込みを進行中かどうかを返します。
        var isRunning: Bool {
            switch self {
            case .fetchingCatalog, .importing:
                return true
            case .idle, .cancelling, .partiallyFailed, .completed:
                return false
            }
        }

        /// 進行中または中止・掃除待機中かどうかを返します。
        var isActive: Bool {
            isRunning || self == .cancelling
        }

        /// 失敗停止中かどうかを返します。
        var isPartiallyFailed: Bool {
            if case .partiallyFailed = self { return true }
            return false
        }
    }

    /// 待機中の初期スナップショットです。
    static let idle = SessionRoadRegulationBatchImportSnapshot()

    /// 現在の位相です。
    var phase: Phase = .idle
    /// 今回の一括取り込みで対象とした県（県コード昇順）。
    var targetPrefectures: [JapanesePrefectureCode] = []
    /// 今回の一括取り込みで有効化まで完了した県。
    var completedPrefectures: [JapanesePrefectureCode] = []
    /// 残りの未完了県（失敗時は失敗県自身と後続県）。
    var remainingPrefectures: [JapanesePrefectureCode] = []
    /// 全体の進み具合（0.0...1.0）。
    var overallProgress: Double = 0

    /// 一括取り込みが進行中かどうかです。
    var isRunning: Bool {
        phase.isRunning
    }

    /// 進行中または中止・掃除待機中かどうかです。
    var isActive: Bool {
        phase.isActive
    }

    /// 対象県の総数です。
    var totalCount: Int {
        targetPrefectures.count
    }

    /// 完了済みの県数です。
    var completedCount: Int {
        completedPrefectures.count
    }

    /// 現在処理中の番号（1始まり）です。待機中や 0 件時は 0 です。
    var currentStepNumber: Int {
        guard totalCount > 0, isRunning else { return 0 }
        return min(completedCount + 1, totalCount)
    }

    /// 現在取り込み中の県です。取り込み中でなければ `nil` です。
    var currentPrefecture: JapanesePrefectureCode? {
        guard case let .importing(prefecture, _) = phase else { return nil }
        return prefecture
    }

    /// 現在取り込み中の県の段階文言キーです。取り込み中でなければ `nil` です。
    var currentDetailKey: String? {
        guard case let .importing(_, detailKey) = phase else { return nil }
        return detailKey
    }

    /// 失敗した県です。失敗停止中でないか、先頭一覧取得失敗時は `nil` です。
    var failedPrefecture: JapanesePrefectureCode? {
        guard case let .partiallyFailed(prefecture, _) = phase else { return nil }
        return prefecture
    }

    /// 失敗停止時のエラー文言キーです。失敗停止中でなければ `nil` です。
    var failureErrorKey: String? {
        guard case let .partiallyFailed(_, errorKey) = phase else { return nil }
        return errorKey
    }

    /// 「残りを再試行」または「再試行」を実行できるかどうかです。
    var canRetry: Bool {
        phase.isPartiallyFailed && !remainingPrefectures.isEmpty
    }

    /// 今回のバッチで 1 県以上の成功を保持しているかどうかです。
    var hasPartialSuccess: Bool {
        !completedPrefectures.isEmpty
    }
}
