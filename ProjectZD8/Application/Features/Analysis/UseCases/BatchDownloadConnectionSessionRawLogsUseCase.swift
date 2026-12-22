import Foundation
import ZD8Domain

/// 指定車両の未ダウンロード Raw ログを 1 セッション単位の排他区間で順次復元します。
@MainActor
struct BatchDownloadConnectionSessionRawLogsUseCase {
    /// 履歴同期や削除処理と直列化して 1 セッション分の処理を実行する排他境界です。
    typealias PerformSynchronized = @MainActor (@escaping @MainActor () async throws -> Void) async throws -> Void
    /// CloudKit 上の削除墓石セッション ID 集合を提供する境界です。
    typealias DeletedSessionIDsProvider = @MainActor (String) async throws -> Set<ConnectionSessionID>

    /// 1 セッション分の排他実行結果です。
    private enum SingleSessionOutcome {
        /// CloudKit から復元し最終閲覧日時を更新しました。
        case restored
        /// 直前の最新状態確認で対象外（既復元・墓石・別車両・削除済み）だったためスキップしました。
        case skipped
    }

    /// 実行ループ間で引き回す可変状態です。
    private struct BatchExecutionState {
        /// 復元成功したセッション ID 一覧です。
        var restoredSessionIDs: [ConnectionSessionID] = []
        /// スキップしたセッション ID 一覧です。
        var skippedSessionIDs: [ConnectionSessionID] = []
        /// 失敗したセッション ID 一覧です。
        var failedSessionIDs: [ConnectionSessionID] = []
        /// 直近までに観測した削除墓石セッション ID 集合です。
        var lastKnownDeletedIDs: Set<ConnectionSessionID> = []
    }

    /// 接続セッション一覧のローカル保存先です。
    private let sessionRepository: any ConnectionSessionRepository
    /// Raw ログのローカル保存先です。
    private let rawLogRepository: any ConnectionSessionRawLogRepository
    /// CloudKit のオンデマンド転送境界です。
    private let transferRepository: any ConnectionSessionTransferRepository
    /// CloudKit 削除済みセッション ID を提供する境界です。未設定時は空集合として扱います。
    private let deletedSessionIDsProvider: DeletedSessionIDsProvider?
    /// 1 セッション単位のダウンロード・復元・閲覧日時更新を直列化する排他ラッパーです。
    private let performSynchronized: PerformSynchronized
    /// 1 件以上の Raw ログを復元した直後に履歴モデル等へ通知するクロージャです。
    private let rawLogRestored: @MainActor () -> Void
    /// 最終閲覧日時を生成するクロックです。
    private let now: () -> Date

    /// 必要な保存先・転送境界・排他境界・通知クロージャを固定して生成します。
    ///
    /// 責務: 一括ダウンロードの見積りと 1 セッション単位排他復元の依存関係を結び付けます。
    /// - Parameters:
    ///   - sessionRepository: 接続セッションのローカル保存先。
    ///   - rawLogRepository: Raw ログのローカル保存先。
    ///   - transferRepository: CloudKit のオンデマンド転送境界。
    ///   - deletedSessionIDsProvider: 削除墓石セッション ID 集合の取得境界。省略時は墓石なしとして扱います。
    ///   - performSynchronized: 履歴同期・削除処理と直列化する排他ラッパー。省略時はそのまま実行します。
    ///   - rawLogRestored: 1 件以上の復元成功時に通知するクロージャ。
    ///   - now: 最終閲覧日時を生成するクロック。
    init(
        sessionRepository: any ConnectionSessionRepository,
        rawLogRepository: any ConnectionSessionRawLogRepository,
        transferRepository: any ConnectionSessionTransferRepository,
        deletedSessionIDsProvider: DeletedSessionIDsProvider? = nil,
        performSynchronized: @escaping PerformSynchronized = { operation in
            try await operation()
        },
        rawLogRestored: @escaping @MainActor () -> Void = {},
        now: @escaping () -> Date = Date.init
    ) {
        self.sessionRepository = sessionRepository
        self.rawLogRepository = rawLogRepository
        self.transferRepository = transferRepository
        self.deletedSessionIDsProvider = deletedSessionIDsProvider
        self.performSynchronized = performSynchronized
        self.rawLogRestored = rawLogRestored
        self.now = now
    }

    /// 確認アラート用に、対象車両の未ダウンロード件数・推定合計容量・対象 ID 一覧を算出します。
    ///
    /// 責務: CloudKit 削除墓石を除外した上で `.removed` セッションの件数と合計推定バイト数を集計します。
    /// - Parameters:
    ///   - vehicleID: 集計対象の登録車両識別子。
    ///   - accountIdentifier: セッションを所有する Apple アカウント識別子。
    /// - Returns: 未ダウンロード対象セッション一覧と推定容量の見積り。
    /// - Throws: セッション読込エラーまたは `CancellationError`。
    func estimatePendingDownloads(
        for vehicleID: VehicleID,
        accountIdentifier: String
    ) async throws -> BatchRawDownloadEstimate {
        try Task.checkCancellation()
        let deletedIDs = try await loadDeletedSessionIDs(accountIdentifier: accountIdentifier)
        try Task.checkCancellation()
        return try localPendingEstimate(
            for: vehicleID,
            accountIdentifier: accountIdentifier,
            excluding: deletedIDs
        )
    }

    /// 同期的なローカル状態のみから未ダウンロード残件数と推定容量を再計算します。
    ///
    /// 責務: キャンセル発生時など非同期墓石取得を行えない場面でも最新ローカル状態に基づく残件数を算出します。
    /// - Parameters:
    ///   - vehicleID: 集計対象の登録車両識別子。
    ///   - accountIdentifier: セッションを所有する Apple アカウント識別子。
    ///   - deletedSessionIDs: 除外する削除墓石セッション ID 集合。
    /// - Returns: ローカル状態に基づく未ダウンロード残見積り。
    /// - Throws: ローカルセッション読込エラー。
    func localPendingEstimate(
        for vehicleID: VehicleID,
        accountIdentifier: String,
        excluding deletedSessionIDs: Set<ConnectionSessionID> = []
    ) throws -> BatchRawDownloadEstimate {
        let targets = try sessionRepository
            .sessions(for: accountIdentifier)
            .filter { session in
                session.vehicle?.id == vehicleID
                    && session.rawLogSummary.localState == .removed
                    && !deletedSessionIDs.contains(session.id)
            }
            .sorted { lhs, rhs in
                if lhs.startedAt != rhs.startedAt {
                    return lhs.startedAt > rhs.startedAt
                }
                return lhs.id.rawValue.uuidString < rhs.id.rawValue.uuidString
            }
        let totalBytes = targets.reduce(into: Int64(0)) { partial, session in
            partial += max(0, session.rawLogSummary.byteCount)
        }
        return BatchRawDownloadEstimate(
            targetSessionIDs: targets.map(\.id),
            totalEstimatedBytes: totalBytes
        )
    }

    /// 対象車両の未ダウンロードセッションを 1 セッション単位の排他区間で順次復元します。
    ///
    /// 責務: 開始時と完了（部分完了・キャンセル含む）時に最新ローカル状態から未 DL 残件数を再集計しつつ、
    /// 各セッションを直列排他内で復元・閲覧日時更新し、部分失敗を許容して進捗と結果を返します。
    /// - Parameters:
    ///   - vehicleID: 一括ダウンロード対象の登録車両識別子。
    ///   - accountIdentifier: セッションを所有する Apple アカウント識別子。
    ///   - progress: セッション進捗および全体進捗を受け取る通知クロージャ。
    ///   - remainingEstimateDidUpdate: 開始時・完了時・キャンセル時に再集計された未 DL 残見積りを受け取る通知クロージャ。
    /// - Returns: 復元成功・スキップ・失敗セッションおよび最新残見積りを含む結果。
    /// - Throws: 開始時・終了時の致命的リポジトリエラーまたは `CancellationError`（失敗エラー扱いせず即座に中断）。
    func execute(
        for vehicleID: VehicleID,
        accountIdentifier: String,
        progress: @escaping @MainActor (BatchRawDownloadProgress) -> Void = { _ in },
        remainingEstimateDidUpdate: @escaping @MainActor (BatchRawDownloadEstimate) -> Void = { _ in }
    ) async throws -> BatchRawDownloadResult {
        try Task.checkCancellation()
        let initialDeletedIDs = try await loadDeletedSessionIDs(accountIdentifier: accountIdentifier)
        try Task.checkCancellation()
        let initialEstimate = try localPendingEstimate(
            for: vehicleID,
            accountIdentifier: accountIdentifier,
            excluding: initialDeletedIDs
        )
        remainingEstimateDidUpdate(initialEstimate)
        guard !initialEstimate.isEmpty else {
            return BatchRawDownloadResult(
                initialEstimate: initialEstimate,
                restoredSessionIDs: [],
                skippedSessionIDs: [],
                failedSessionIDs: [],
                remainingEstimate: initialEstimate
            )
        }

        var executionState = BatchExecutionState(lastKnownDeletedIDs: initialDeletedIDs)
        do {
            try await processTargets(
                initialEstimate.targetSessionIDs,
                vehicleID: vehicleID,
                accountIdentifier: accountIdentifier,
                executionState: &executionState,
                progress: progress
            )
            let remainingEstimate = try await finalizeAfterCompletion(
                vehicleID: vehicleID,
                accountIdentifier: accountIdentifier,
                initialEstimate: initialEstimate,
                executionState: executionState,
                progress: progress,
                remainingEstimateDidUpdate: remainingEstimateDidUpdate
            )
            return BatchRawDownloadResult(
                initialEstimate: initialEstimate,
                restoredSessionIDs: executionState.restoredSessionIDs,
                skippedSessionIDs: executionState.skippedSessionIDs,
                failedSessionIDs: executionState.failedSessionIDs,
                remainingEstimate: remainingEstimate
            )
        } catch is CancellationError {
            handleCancellation(
                vehicleID: vehicleID,
                accountIdentifier: accountIdentifier,
                executionState: executionState,
                remainingEstimateDidUpdate: remainingEstimateDidUpdate
            )
            throw CancellationError()
        }
    }

    /// 対象セッション配列を順に処理し、部分失敗を蓄積しつつ進捗を通知します。
    ///
    /// 責務: 1 セッション単位の試行と `CancellationError` 即時中断・非キャンセル失敗継続を制御します。
    private func processTargets(
        _ targetIDs: [ConnectionSessionID],
        vehicleID: VehicleID,
        accountIdentifier: String,
        executionState: inout BatchExecutionState,
        progress: @escaping @MainActor (BatchRawDownloadProgress) -> Void
    ) async throws {
        let totalCount = targetIDs.count
        for (index, sessionID) in targetIDs.enumerated() {
            try Task.checkCancellation()
            let completedCount = executionState.restoredSessionIDs.count + executionState.skippedSessionIDs.count
            let failedCount = executionState.failedSessionIDs.count
            emitProgress(
                totalCount: totalCount,
                completedCount: completedCount,
                failedCount: failedCount,
                currentSessionID: sessionID,
                currentSessionFraction: 0,
                sessionIndex: index,
                progress: progress
            )
            do {
                let outcome = try await downloadSingleSession(
                    sessionID: sessionID,
                    vehicleID: vehicleID,
                    accountIdentifier: accountIdentifier,
                    lastKnownDeletedIDs: &executionState.lastKnownDeletedIDs,
                    sessionProgress: { fraction in
                        emitProgress(
                            totalCount: totalCount,
                            completedCount: completedCount,
                            failedCount: failedCount,
                            currentSessionID: sessionID,
                            currentSessionFraction: fraction,
                            sessionIndex: index,
                            progress: progress
                        )
                    }
                )
                recordOutcome(outcome, sessionID: sessionID, into: &executionState)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                executionState.failedSessionIDs.append(sessionID)
            }
        }
    }

    /// 1 セッションの成功・スキップ結果を状態へ記録します。
    ///
    /// 責務: `SingleSessionOutcome` に応じたリスト振り分けを行います。
    private func recordOutcome(
        _ outcome: SingleSessionOutcome,
        sessionID: ConnectionSessionID,
        into executionState: inout BatchExecutionState
    ) {
        switch outcome {
        case .restored:
            executionState.restoredSessionIDs.append(sessionID)
        case .skipped:
            executionState.skippedSessionIDs.append(sessionID)
        }
    }

    /// 完了時の復元通知・最終進捗通知・`evictStaleRawLogs` 対策の残件数再集計を実行します。
    ///
    /// 責務: 1 件以上の復元成功時の通知と、完了時点での最新未ダウンロード残件数算出を確定させます。
    private func finalizeAfterCompletion(
        vehicleID: VehicleID,
        accountIdentifier: String,
        initialEstimate: BatchRawDownloadEstimate,
        executionState: BatchExecutionState,
        progress: @escaping @MainActor (BatchRawDownloadProgress) -> Void,
        remainingEstimateDidUpdate: @escaping @MainActor (BatchRawDownloadEstimate) -> Void
    ) async throws -> BatchRawDownloadEstimate {
        let remainingEstimate = try await estimatePendingDownloads(
            for: vehicleID,
            accountIdentifier: accountIdentifier
        )
        if !executionState.restoredSessionIDs.isEmpty {
            rawLogRestored()
        }
        progress(
            BatchRawDownloadProgress(
                totalCount: initialEstimate.totalCount,
                completedCount: executionState.restoredSessionIDs.count + executionState.skippedSessionIDs.count,
                failedCount: executionState.failedSessionIDs.count,
                currentSessionID: nil,
                currentSessionFraction: 1,
                overallFraction: 1
            )
        )
        remainingEstimateDidUpdate(remainingEstimate)
        return remainingEstimate
    }

    /// キャンセル発生時に復元済み分の通知とローカル残見積りの再集計を行います。
    ///
    /// 責務: キャンセル前までに復元完了したセッションを履歴へ反映し、最新のローカル未 DL 残件数を通知します。
    private func handleCancellation(
        vehicleID: VehicleID,
        accountIdentifier: String,
        executionState: BatchExecutionState,
        remainingEstimateDidUpdate: @escaping @MainActor (BatchRawDownloadEstimate) -> Void
    ) {
        if !executionState.restoredSessionIDs.isEmpty {
            rawLogRestored()
        }
        if let localRemaining = try? localPendingEstimate(
            for: vehicleID,
            accountIdentifier: accountIdentifier,
            excluding: executionState.lastKnownDeletedIDs
        ) {
            remainingEstimateDidUpdate(localRemaining)
        }
    }

    /// 1 セッションだけを排他区間内で再検証・取得・復元・閲覧日時更新します。
    ///
    /// 責務: 全件を一括ロックせず 1 セッション単位で `performSynchronized` を取得して復元を完了します。
    private func downloadSingleSession(
        sessionID: ConnectionSessionID,
        vehicleID: VehicleID,
        accountIdentifier: String,
        lastKnownDeletedIDs: inout Set<ConnectionSessionID>,
        sessionProgress: @escaping @MainActor (Double) -> Void
    ) async throws -> SingleSessionOutcome {
        var outcome: SingleSessionOutcome = .skipped
        var updatedDeletedIDs = lastKnownDeletedIDs
        defer { lastKnownDeletedIDs = updatedDeletedIDs }
        try await performSynchronized {
            let result = try await downloadSingleSessionInsideLock(
                sessionID: sessionID,
                vehicleID: vehicleID,
                accountIdentifier: accountIdentifier,
                sessionProgress: sessionProgress
            )
            outcome = result.outcome
            updatedDeletedIDs = result.deletedIDs
        }
        return outcome
    }

    /// 排他ロック内部で最新セッション・墓石を再確認し、必要時のみ取得と復元を行います。
    ///
    /// 責務: `.removed` かつ墓石非該当のセッションに限り取得・整合性検証・復元・閲覧日時記録を一括実行します。
    private func downloadSingleSessionInsideLock(
        sessionID: ConnectionSessionID,
        vehicleID: VehicleID,
        accountIdentifier: String,
        sessionProgress: @escaping @MainActor (Double) -> Void
    ) async throws -> (outcome: SingleSessionOutcome, deletedIDs: Set<ConnectionSessionID>) {
        try Task.checkCancellation()
        let latestDeletedIDs = try await loadDeletedSessionIDs(accountIdentifier: accountIdentifier)
        try Task.checkCancellation()
        guard let currentSession = try sessionRepository
            .sessions(for: accountIdentifier)
            .first(where: { $0.id == sessionID }),
            currentSession.vehicle?.id == vehicleID,
            !latestDeletedIDs.contains(sessionID),
            currentSession.rawLogSummary.localState == .removed else {
            return (.skipped, latestDeletedIDs)
        }
        let transfer = try await transferRepository.downloadTransfer(
            sessionID: currentSession.id,
            for: currentSession.accountIdentifier,
            progress: sessionProgress
        )
        try Task.checkCancellation()
        guard transfer.package.sessionID == currentSession.id,
              transfer.package.accountIdentifier == currentSession.accountIdentifier else {
            throw ConnectionSessionRepositoryError.integrityConflict
        }
        try rawLogRepository.restoreVerifiedTransfer(transfer)
        try rawLogRepository.markRawLogAccessed(at: now(), sessionID: currentSession.id)
        return (.restored, latestDeletedIDs)
    }

    /// 進捗モデルを構築してコールバックへ通知します。
    ///
    /// 責務: セッション単体進捗を全体進捗率へ正規化して通知します。
    private func emitProgress(
        totalCount: Int,
        completedCount: Int,
        failedCount: Int,
        currentSessionID: ConnectionSessionID,
        currentSessionFraction: Double,
        sessionIndex: Int,
        progress: @escaping @MainActor (BatchRawDownloadProgress) -> Void
    ) {
        let clampedFraction = min(max(currentSessionFraction, 0), 1)
        let overall = totalCount > 0 ? (Double(sessionIndex) + clampedFraction) / Double(totalCount) : 1
        progress(
            BatchRawDownloadProgress(
                totalCount: totalCount,
                completedCount: completedCount,
                failedCount: failedCount,
                currentSessionID: currentSessionID,
                currentSessionFraction: clampedFraction,
                overallFraction: overall
            )
        )
    }

    /// 削除済みセッション ID 集合を安全に取得します。
    ///
    /// 責務: `CancellationError` は即座に再送出し、オフライン等の他エラー時は空集合へフォールバックします。
    private func loadDeletedSessionIDs(accountIdentifier: String) async throws -> Set<ConnectionSessionID> {
        guard let deletedSessionIDsProvider else { return [] }
        do {
            return try await deletedSessionIDsProvider(accountIdentifier)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return []
        }
    }
}
