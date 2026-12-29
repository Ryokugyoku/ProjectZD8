import Foundation
import ZD8Domain

/// 履歴一覧から実行できる一括操作の種類です。
enum ConnectionHistoryBatchOperationKind: String, Equatable, Sendable {
    /// CloudKitと現在端末からの一括物理削除です。
    case delete
    /// iCloudアップロード待機キューへの一括追加です。
    case upload
    /// 現在端末内Rawログの一括解放です。
    case releaseRawCache
    /// 中断セッションの一括停止確認（正式データ扱い）です。
    case reviewStop
}

/// 実行前確認ダイアログに表示する一括操作の内容です。
enum ConnectionHistoryBatchConfirmationPrompt: Equatable, Sendable {
    /// まとめて削除の確認内容です。
    case delete(
        sessions: [ConnectionSession],
        totalRecordCount: Int64,
        totalByteCount: Int64
    )
    /// まとめて容量解放の確認内容です。
    case releaseRawCache(
        sessions: [ConnectionSession],
        safeCount: Int,
        warningCount: Int,
        totalRecordCount: Int64,
        totalByteCount: Int64
    )
    /// まとめて正式データ扱い（停止確認）の確認内容です。
    case reviewStop(sessions: [ConnectionSession])

    /// 確認対象の一括操作種別を返します。
    var kind: ConnectionHistoryBatchOperationKind {
        switch self {
        case .delete: .delete
        case .releaseRawCache: .releaseRawCache
        case .reviewStop: .reviewStop
        }
    }

    /// 確認対象のセッション一覧を返します。
    var sessions: [ConnectionSession] {
        switch self {
        case .delete(let sessions, _, _),
             .releaseRawCache(let sessions, _, _, _, _),
             .reviewStop(let sessions):
            sessions
        }
    }
}

/// 一括操作1回分の実行結果と部分失敗内訳を集約したサマリーです。
struct ConnectionHistoryBatchResultSummary: Equatable, Sendable {
    /// 実行した一括操作の種類です。
    let kind: ConnectionHistoryBatchOperationKind
    /// 対象となった合計セッション件数です。
    let totalCount: Int
    /// 成功したセッション件数です。
    let succeededCount: Int
    /// 失敗したセッション件数です。
    let failedCount: Int
    /// 失敗したセッションID一覧です。
    let failedSessionIDs: [ConnectionSessionID]
    /// ユーザー操作またはアカウント切替により途中でキャンセルされたかを示します。
    let wasCancelled: Bool
    /// 重複排除された代表的な失敗理由のローカライズキー一覧です。
    let failureReasons: [String]

    /// 1件以上の失敗が含まれているかを示します。
    var hasFailures: Bool { failedCount > 0 }

    /// キャンセルも失敗もなく全件成功したかを示します。
    var isFullySucceeded: Bool {
        !wasCancelled && failedCount == 0 && succeededCount == totalCount
    }
}

/// 一括操作の結果サマリーから導出される非破壊結果バナーの表示モデルです。
struct ConnectionHistoryBatchResultBanner: Equatable, Sendable {
    /// バナーの意味上の深刻度です。
    enum Tone: Equatable, Sendable {
        /// 全件が正常に完了しました。
        case success
        /// 一部失敗またはキャンセルにより未完了項目があります。
        case warning
        /// 実行対象がすべて失敗しました。
        case error
    }

    /// 元となった一括操作の実行結果サマリーです。
    let summary: ConnectionHistoryBatchResultSummary
    /// 表示に使用する深刻度トーンです。
    let tone: Tone
    /// バナー見出しのローカライズキーです。
    let titleKey: String

    /// 結果サマリーが与えられた場合のみ結果バナーを生成します。
    ///
    /// 責務: 一括操作結果の成功・部分失敗・全失敗・キャンセル状態を表示用のタイトルキーとトーンへ変換します。
    /// - Parameter summary: 一括操作の実行結果サマリー。
    init?(summary: ConnectionHistoryBatchResultSummary?) {
        guard let summary else { return nil }
        self.summary = summary
        if summary.wasCancelled {
            self.tone = .warning
            self.titleKey = "history.batch.result.cancelled.title"
        } else if summary.failedCount > 0 {
            self.tone = summary.succeededCount > 0 ? .warning : .error
            self.titleKey = "history.batch.result.partial_failure.title"
        } else {
            self.tone = .success
            self.titleKey = "history.batch.result.success.title"
        }
    }
}

/// 一括操作の進行段階を表す状態です。
enum ConnectionHistoryBatchOperationPhase: Equatable, Sendable {
    /// 一括操作は実行されていません。
    case idle
    /// 一括操作を順次実行中です。
    case running(
        kind: ConnectionHistoryBatchOperationKind,
        completedCount: Int,
        totalCount: Int
    )
    /// 一括操作が終了し結果サマリーが確定しました。
    case finished(ConnectionHistoryBatchResultSummary)
}

/// 履歴一覧における一括操作の進行段階・確認内容・結果サマリーをまとめて保持します。
struct ConnectionHistoryBatchOperationState: Equatable, Sendable {
    /// 一括操作の現在段階です。
    var phase: ConnectionHistoryBatchOperationPhase = .idle
    /// 確認ダイアログに表示する待機中の操作内容です。
    var confirmationPrompt: ConnectionHistoryBatchConfirmationPrompt?
    /// バナー表示用に保持する直近の一括操作結果サマリーです。
    var resultSummary: ConnectionHistoryBatchResultSummary?

    /// 一括操作が現在実行中であるかを示します。
    var isRunning: Bool {
        if case .running = phase { return true }
        return false
    }

    /// 実行中の進捗情報（操作種別・完了件数・合計件数）を返します。
    var runningProgress: (kind: ConnectionHistoryBatchOperationKind, completedCount: Int, totalCount: Int)? {
        guard case .running(let kind, let completedCount, let totalCount) = phase else {
            return nil
        }
        return (kind, completedCount, totalCount)
    }

    /// 結果バナー表示用のモデルを生成して返します。
    var resultBanner: ConnectionHistoryBatchResultBanner? {
        ConnectionHistoryBatchResultBanner(summary: resultSummary)
    }

    /// 初期状態の一括操作状態を生成します。
    ///
    /// 責務: アイドル状態・確認なし・結果なしの初期値を構成します。
    /// - Parameters:
    ///   - phase: 初期の実行段階。
    ///   - confirmationPrompt: 初期の確認ダイアログ内容。
    ///   - resultSummary: 初期の結果サマリー。
    init(
        phase: ConnectionHistoryBatchOperationPhase = .idle,
        confirmationPrompt: ConnectionHistoryBatchConfirmationPrompt? = nil,
        resultSummary: ConnectionHistoryBatchResultSummary? = nil
    ) {
        self.phase = phase
        self.confirmationPrompt = confirmationPrompt
        self.resultSummary = resultSummary
    }

    /// 指定種別・件数で一括操作の実行開始状態へ遷移します。
    ///
    /// 責務: 既存の確認内容と結果サマリーを閉じて実行中フェーズ（完了0件）へ移行します。
    /// - Parameters:
    ///   - kind: 開始する一括操作種別。
    ///   - totalCount: 処理対象の合計セッション件数。
    mutating func begin(kind: ConnectionHistoryBatchOperationKind, totalCount: Int) {
        confirmationPrompt = nil
        resultSummary = nil
        phase = .running(kind: kind, completedCount: 0, totalCount: totalCount)
    }

    /// 一括操作の進捗件数を更新します。
    ///
    /// 責務: 実行中フェーズの完了件数と合計件数を最新値へ更新します。
    /// - Parameters:
    ///   - completedCount: 完了済み件数。
    ///   - totalCount: 全体の合計件数。
    mutating func updateProgress(completedCount: Int, totalCount: Int) {
        guard case .running(let kind, _, _) = phase else { return }
        phase = .running(kind: kind, completedCount: completedCount, totalCount: totalCount)
    }

    /// 一括操作の実行結果を反映して完了段階へ遷移します。
    ///
    /// 責務: 実行中ロックを解除し、結果サマリーと完了フェーズを確定します。
    /// - Parameter summary: 集約された一括操作結果サマリー。
    mutating func finish(with summary: ConnectionHistoryBatchResultSummary) {
        phase = .finished(summary)
        resultSummary = summary
    }

    /// 表示中の結果サマリーを消去して待機段階へ戻します。
    ///
    /// 責務: バナー閉じる操作時に結果サマリーを取り除き、完了フェーズをアイドル状態へ戻します。
    mutating func dismissResult() {
        resultSummary = nil
        if case .finished = phase {
            phase = .idle
        }
    }
}
