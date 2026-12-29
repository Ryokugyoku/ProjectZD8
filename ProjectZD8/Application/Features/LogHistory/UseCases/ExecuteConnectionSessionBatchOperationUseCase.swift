import Foundation
import ZD8Domain

/// 複数の終了済み接続セッションに対する一括操作を順次実行し、成功・失敗・キャンセル結果を集約します。
@MainActor
struct ExecuteConnectionSessionBatchOperationUseCase {
    /// 一括実行する操作種別と対象セッション一覧です。
    enum Operation: Equatable, Sendable {
        /// 選択されたセッションをCloudKitと現在端末から削除します。
        case delete([ConnectionSession])
        /// 選択されたセッションのローカルRawログを現在端末から除去します。
        case releaseRawCache([ConnectionSession])
        /// 選択された中断セッションをユーザー操作による停止として確定します。
        case reviewStop([ConnectionSession])

        /// 操作に対応する一括操作種別を返します。
        var kind: ConnectionHistoryBatchOperationKind {
            switch self {
            case .delete: .delete
            case .releaseRawCache: .releaseRawCache
            case .reviewStop: .reviewStop
            }
        }

        /// 操作対象の接続セッション配列を返します。
        var sessions: [ConnectionSession] {
            switch self {
            case .delete(let sessions),
                 .releaseRawCache(let sessions),
                 .reviewStop(let sessions):
                sessions
            }
        }
    }

    /// ループ実行中の累積結果を保持する内部集計器です。
    private struct ExecutionAccumulator {
        var succeededCount = 0
        var failedSessionIDs: [ConnectionSessionID] = []
        var failureReasons: [String] = []
        var wasCancelled = false

        /// 失敗1件分のセッションIDと重複排除済み理由を記録します。
        ///
        /// 責務: 部分失敗したセッションIDと代表失敗理由キーを順次蓄積します。
        /// - Parameters:
        ///   - sessionID: 失敗したセッションID。
        ///   - reasonKey: 代表失敗理由のローカライズキー。
        mutating func recordFailure(sessionID: ConnectionSessionID, reasonKey: String) {
            failedSessionIDs.append(sessionID)
            if !failureReasons.contains(reasonKey) {
                failureReasons.append(reasonKey)
            }
        }

        /// 蓄積された値から最終サマリーを生成します。
        ///
        /// 責務: 実行結果の統計値と失敗一覧を `ConnectionHistoryBatchResultSummary` へ変換します。
        /// - Parameters:
        ///   - kind: 実行した一括操作種別。
        ///   - totalCount: 当初の対象総件数。
        /// - Returns: 完成した一括操作結果サマリー。
        func makeSummary(
            kind: ConnectionHistoryBatchOperationKind,
            totalCount: Int
        ) -> ConnectionHistoryBatchResultSummary {
            ConnectionHistoryBatchResultSummary(
                kind: kind,
                totalCount: totalCount,
                succeededCount: succeededCount,
                failedCount: failedSessionIDs.count,
                failedSessionIDs: failedSessionIDs,
                wasCancelled: wasCancelled,
                failureReasons: failureReasons
            )
        }
    }

    /// 全端末セッション削除ユースケースです。
    private let deleteSessionEverywhere: DeleteConnectionSessionEverywhereUseCase?
    /// ローカルRawキャッシュ解放ユースケースです。
    private let releaseRawCache: ReleaseConnectionSessionRawCacheUseCase?
    /// 中断セッション停止確認ユースケースです。
    private let reviewInterruptedSession: ReviewInterruptedConnectionSessionUseCase?
    /// CloudKit同期・アップロード・削除を直列化する排他コーディネータです。
    private let synchronizationCoordinator: LogHistoryCloudSynchronizationCoordinator
    /// 各セッション処理の開始前に呼び出される任意の非同期フックです。
    private let beforeStep: (@Sendable () async -> Void)?

    /// 一括操作に必要な各ユースケースと排他コーディネータを固定して生成します。
    ///
    /// 責務: 個別の削除・容量解放・停止確認ユースケースおよび直列化境界をバッチ実行器へ結び付けます。
    /// - Parameters:
    ///   - deleteSessionEverywhere: 全端末セッション削除ユースケース。
    ///   - releaseRawCache: ローカルRawキャッシュ解放ユースケース。
    ///   - reviewInterruptedSession: 中断セッション停止確認ユースケース。
    ///   - synchronizationCoordinator: CloudKit削除等をFIFO直列化するコーディネータ。
    ///   - beforeStep: 各セッション処理の開始前に呼び出される任意の非同期フック（既定は `nil`）。
    init(
        deleteSessionEverywhere: DeleteConnectionSessionEverywhereUseCase? = nil,
        releaseRawCache: ReleaseConnectionSessionRawCacheUseCase? = nil,
        reviewInterruptedSession: ReviewInterruptedConnectionSessionUseCase? = nil,
        synchronizationCoordinator: LogHistoryCloudSynchronizationCoordinator = LogHistoryCloudSynchronizationCoordinator(),
        beforeStep: (@Sendable () async -> Void)? = nil
    ) {
        self.deleteSessionEverywhere = deleteSessionEverywhere
        self.releaseRawCache = releaseRawCache
        self.reviewInterruptedSession = reviewInterruptedSession
        self.synchronizationCoordinator = synchronizationCoordinator
        self.beforeStep = beforeStep
    }

    /// 指定された一括操作を対象セッション群へ順次実行し、進捗通知と結果サマリーを返します。
    ///
    /// 責務: 削除は `LogHistoryCloudSynchronizationCoordinator` 経由で直列実行し、容量解放・停止確認も含めて部分失敗を止めずに完走・集約し、キャンセル時は残件を中断します。
    /// - Parameters:
    ///   - operation: 実行する一括操作と対象セッション配列。
    ///   - onProgress: 各件処理直後に `(完了件数, 合計件数)` を通知するコールバック。
    /// - Returns: 成功件数・失敗件数・失敗ID・重複排除済み理由・キャンセル有無を含むサマリー。
    func execute(
        _ operation: Operation,
        onProgress: @MainActor (Int, Int) -> Void = { _, _ in }
    ) async -> ConnectionHistoryBatchResultSummary {
        let sessions = operation.sessions
        let totalCount = sessions.count
        guard totalCount > 0 else {
            return ExecutionAccumulator().makeSummary(kind: operation.kind, totalCount: 0)
        }
        var accumulator = ExecutionAccumulator()
        for (index, session) in sessions.enumerated() {
            if Task.isCancelled {
                accumulator.wasCancelled = true
                break
            }
            if let beforeStep {
                await beforeStep()
            }
            do {
                try Task.checkCancellation()
                try await executeSingle(session, operation: operation)
                accumulator.succeededCount += 1
            } catch is CancellationError {
                accumulator.wasCancelled = true
                break
            } catch {
                let reason = Self.failureReasonKey(for: error, kind: operation.kind)
                accumulator.recordFailure(sessionID: session.id, reasonKey: reason)
            }
            onProgress(index + 1, totalCount)
        }
        return accumulator.makeSummary(kind: operation.kind, totalCount: totalCount)
    }

    /// 送信可能なセッションを重複排除しながらアップロード待機キューへ順次追加します。
    ///
    /// 責務: 選択された送信対象を既存のFIFOアップロードキューへ安全な順序で積み、投入結果サマリーを返します。
    /// - Parameters:
    ///   - sessions: 送信対象候補の接続セッション一覧。
    ///   - queue: 追加先のFIFOアップロードキュー。
    ///   - currentlyUploadingID: 現在アップロード実行中の接続セッションID。
    ///   - pendingLocationTrackSessionIDs: 位置軌跡の送信または再送が必要なセッションID集合。
    /// - Returns: 待機キューへの投入結果サマリー。
    func enqueueUploads(
        sessions: [ConnectionSession],
        into queue: inout ConnectionHistoryUploadQueue,
        currentlyUploadingID: ConnectionSessionID?,
        pendingLocationTrackSessionIDs: Set<ConnectionSessionID> = []
    ) -> ConnectionHistoryBatchResultSummary {
        let policy = ConnectionHistorySessionActionPolicy()
        let eligibleSessions = sessions.filter {
            $0.status != .connected && policy.isEligibleForUpload(
                $0,
                pendingLocationTrackSessionIDs: pendingLocationTrackSessionIDs
            )
        }
        var enqueuedCount = 0
        for session in eligibleSessions where queue.enqueue(
            session.id,
            currentlyUploadingID: currentlyUploadingID
        ) {
            enqueuedCount += 1
        }
        return ConnectionHistoryBatchResultSummary(
            kind: .upload,
            totalCount: eligibleSessions.count,
            succeededCount: enqueuedCount,
            failedCount: 0,
            failedSessionIDs: [],
            wasCancelled: false,
            failureReasons: []
        )
    }

    /// 単一セッションに対して指定種別の処理を実行します。
    ///
    /// 責務: 記録中セッションを防御的に拒否した上で、削除の直列化またはローカル更新を1件分実行します。
    /// - Parameters:
    ///   - session: 処理対象の接続セッション。
    ///   - operation: 実行中の一括操作種別。
    private func executeSingle(_ session: ConnectionSession, operation: Operation) async throws {
        guard session.status != .connected, session.endedAt != nil else {
            throw ConnectionSessionRepositoryError.invalidState
        }
        switch operation {
        case .delete:
            guard let deleteSessionEverywhere else {
                throw ConnectionSessionRepositoryError.unavailable
            }
            try await synchronizationCoordinator.perform {
                try await deleteSessionEverywhere.execute(session: session)
            }
        case .releaseRawCache:
            guard let releaseRawCache else {
                throw ConnectionSessionRepositoryError.unavailable
            }
            try releaseRawCache.execute(session: session)
        case .reviewStop:
            guard let reviewInterruptedSession else {
                throw ConnectionSessionRepositoryError.unavailable
            }
            _ = try reviewInterruptedSession.execute(session: session)
        }
    }

    /// 発生したエラーと操作種別からユーザー表示用の代表失敗理由ローカライズキーを決定します。
    ///
    /// 責務: 永続化・同期・状態エラーを多言語対応の簡潔な理由キーへ分類します。
    /// - Parameters:
    ///   - error: 捕捉されたエラー。
    ///   - kind: 実行していた一括操作種別。
    /// - Returns: 代表失敗理由を示すローカライズキー。
    private static func failureReasonKey(
        for error: any Error,
        kind: ConnectionHistoryBatchOperationKind
    ) -> String {
        if let repositoryError = error as? ConnectionSessionRepositoryError {
            switch repositoryError {
            case .unavailable:
                return "history.batch.failure_reason.storage_unavailable"
            case .invalidState:
                return "history.batch.failure_reason.invalid_state"
            case .integrityConflict:
                return "history.batch.failure_reason.integrity_conflict"
            case .remotelyDeleted:
                return "history.batch.failure_reason.remotely_deleted"
            }
        }
        switch kind {
        case .delete:
            return "history.delete.error"
        case .upload:
            return "history.upload.error.message"
        case .releaseRawCache:
            return "history.error.local_removal"
        case .reviewStop:
            return "history.stop_review.error"
        }
    }
}
