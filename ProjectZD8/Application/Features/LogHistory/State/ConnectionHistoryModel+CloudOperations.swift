import Foundation
import ZD8Domain

extension ConnectionHistoryModel {
    /// 全端末削除・単一アップロードの結果区分です。
    enum AsyncStepOutcome {
        case succeeded
        case cancelled
        case failed
        case remotelyDeleted
    }

    /// 排他同期 1 回の結果集約です。
    private struct SynchronizationRunOutcome {
        /// 終了後に設定する同期状態。
        let phase: ConnectionHistorySyncPhase
        /// セッション一覧を再読込すべきか。
        let reloads: Bool
        /// 新規ダウンロードされた走行環境データの件数。
        let drivingEnvironmentDownloadedCount: Int
        /// 自動退避失敗時のローカライズキー。
        let rawEvictionFailureKey: String?
    }

    /// 指定セッションの全端末物理削除確認を準備します。
    ///
    /// 責務: 1件の終了済みセッションIDを全端末削除警告の表示状態へ変換します。
    /// - Parameter sessionID: 削除候補の接続セッションID。
    func prepareSessionDeletion(sessionID: ConnectionSessionID) {
        guard !state.isBatchOperationRunning,
              deleteSessionEverywhere != nil,
              state.deletingSessionID == nil,
              let session = state.sessions.first(where: { $0.id == sessionID }),
              session.endedAt != nil else { return }
        state.sessionDeletionPrompt = ConnectionSessionDeletionPrompt(
            sessionID: sessionID,
            recordCount: session.rawLogSummary.recordCount,
            byteCount: session.rawLogSummary.byteCount
        )
    }

    /// 確認済みセッションを全端末削除処理へ渡します。
    ///
    /// 責務: 現在の削除確認状態を先行同期・アップロード停止後の排他的なCloudKit削除伝播とローカル物理削除へ変換します。
    func confirmSessionDeletion() {
        guard !state.isBatchOperationRunning,
              let prompt = state.sessionDeletionPrompt,
              let session = state.sessions.first(where: { $0.id == prompt.sessionID }),
              let deleteSessionEverywhere,
              state.deletingSessionID == nil else { return }
        uploadQueue.remove(session.id)
        if state.uploadFailureSessionID == session.id {
            state.uploadFailureSessionID = nil
        }
        state.sessionDeletionPrompt = nil
        state.sessionDeletionFailureKey = nil
        state.deletingSessionID = session.id
        // 別セッションの大容量アップロード完了を待たずユーザー操作の削除即時性を優先するため、進行中の sync/upload は中断する。
        // 中断された未アップロードセッションは次回同期または BGProcessingTask で自動補完される。
        let precedingSyncTask = syncTask
        let precedingUploadTask = uploadTask
        needsFollowUpSync = false
        syncTask?.cancel()
        syncTask = nil
        uploadTask?.cancel()
        uploadTask = nil
        syncGeneration &+= 1
        uploadGeneration &+= 1
        deletionGeneration &+= 1
        let generation = deletionGeneration
        let expectedAccount = accountIdentifier
        let coordinator = synchronizationCoordinator
        state.syncPhase = .idle
        state.uploadingSessionID = nil
        state.uploadProgress = nil
        deletionTask = Task { [weak self] in
            await precedingSyncTask?.value
            await precedingUploadTask?.value
            do {
                try await coordinator.perform {
                    try await deleteSessionEverywhere.execute(session: session)
                }
                self?.finishDeletion(generation: generation, accountIdentifier: expectedAccount, outcome: .succeeded)
            } catch is CancellationError {
                self?.finishDeletion(generation: generation, accountIdentifier: expectedAccount, outcome: .cancelled)
            } catch {
                self?.finishDeletion(generation: generation, accountIdentifier: expectedAccount, outcome: .failed)
            }
        }
    }

    /// 全端末削除の完了・失敗・キャンセル状態を現在世代へ安全に反映します。
    ///
    /// 責務: 削除タスク参照と削除中表示を解放し、非キャンセル終了時は待機中の次アップロードを消化します。
    /// - Parameters:
    ///   - generation: 削除開始時の世代番号。
    ///   - accountIdentifier: 削除開始時のアカウント識別子。
    ///   - outcome: 削除タスクの終了結果。
    func finishDeletion(generation: UInt, accountIdentifier: String?, outcome: AsyncStepOutcome) {
        guard deletionGeneration == generation, self.accountIdentifier == accountIdentifier else { return }
        deletionTask = nil
        state.deletingSessionID = nil
        switch outcome {
        case .succeeded:
            loadSessions()
            startNextQueuedUploadIfNeeded()
        case .failed:
            state.sessionDeletionFailureKey = "history.delete.error"
            startNextQueuedUploadIfNeeded()
        case .cancelled, .remotelyDeleted:
            break
        }
    }

    /// ローカル履歴を即時反映してからCloudKit同期と期限切れRaw退避を開始します。
    ///
    /// 責務: 現在アカウントの更新要求をローカル表示と排他直列化された最新世代の端末間同期へ変換します。
    func refreshSessions() {
        guard !state.isBatchOperationRunning else {
            needsFollowUpSync = true
            return
        }
        state.rawEvictionFailureKey = nil
        loadSessions()
        guard let accountIdentifier, let synchronizeSessions else { return }
        if syncTask != nil {
            needsFollowUpSync = true
            return
        }
        syncGeneration &+= 1
        let generation = syncGeneration
        let uploadsPendingSessions = state.automaticUploadEnabled
        state.syncPhase = .syncing
        syncTask = Task { [weak self] in
            await self?.runSynchronizationTask(
                generation: generation,
                accountIdentifier: accountIdentifier,
                synchronizeSessions: synchronizeSessions,
                uploadsPendingSessions: uploadsPendingSessions
            )
        }
    }

    /// 排他コーディネータ経由でセッション同期・走行環境同期・自動退避を順次実行します。
    ///
    /// 責務: 基盤同期とメタデータ取込後に走行環境同期と期限切れRaw退避を実行し、
    /// 部分失敗時も取得済み一覧を反映しつつ失敗段階を明示します。
    /// - Parameters:
    ///   - generation: 同期開始時の世代番号。
    ///   - accountIdentifier: 同期対象のアカウント識別子。
    ///   - synchronizeSessions: セッション同期ユースケース。
    ///   - uploadsPendingSessions: 自動アップロード設定に基づき未送信セッションを送信するか。
    private func runSynchronizationTask(
        generation: UInt,
        accountIdentifier: String,
        synchronizeSessions: SynchronizeConnectionSessionsUseCase,
        uploadsPendingSessions: Bool
    ) async {
        let evictStaleRawLogs = evictStaleRawLogs
        let synchronizeDrivingEnvironment = synchronizeDrivingEnvironment
        do {
            let outcome: SynchronizationRunOutcome = try await synchronizationCoordinator.perform {
                let partialUploadError = try await synchronizeSessions.executeReturningPartialUploadError(
                    accountIdentifier: accountIdentifier,
                    uploadsPendingSessions: uploadsPendingSessions
                )
                let envOutcome = try await Self.runDrivingEnvironmentSyncIfNeeded(
                    synchronizeDrivingEnvironment,
                    accountIdentifier: accountIdentifier
                )
                let evictionFailureKey = try Self.runRawEvictionIfNeeded(
                    evictStaleRawLogs,
                    accountIdentifier: accountIdentifier
                )
                let hasSyncFailure = partialUploadError != nil || envOutcome.hasError
                return SynchronizationRunOutcome(
                    phase: hasSyncFailure ? .failed : .synchronized,
                    reloads: true,
                    drivingEnvironmentDownloadedCount: envOutcome.downloadedCount,
                    rawEvictionFailureKey: evictionFailureKey
                )
            }
            finishSync(
                generation: generation,
                accountIdentifier: accountIdentifier,
                phase: outcome.phase,
                reloads: outcome.reloads,
                drivingEnvironmentDownloadedCount: outcome.drivingEnvironmentDownloadedCount,
                rawEvictionFailureKey: outcome.rawEvictionFailureKey
            )
        } catch is CancellationError {
            finishSync(generation: generation, accountIdentifier: accountIdentifier, phase: .idle, reloads: false)
        } catch {
            finishSync(generation: generation, accountIdentifier: accountIdentifier, phase: .failed, reloads: false)
        }
    }

    /// 走行環境同期を実行し、キャンセル以外のエラーは部分失敗として捕捉します。
    ///
    /// 責務: セッション同期確定後に気象データの保留再送・差分復元を行い、`CancellationError` 以外はセッション一覧反映を止めません。
    private static func runDrivingEnvironmentSyncIfNeeded(
        _ synchronizeDrivingEnvironment: (@MainActor (String) async throws -> (downloadedCount: Int, firstError: (any Error)?))?,
        accountIdentifier: String
    ) async throws -> (downloadedCount: Int, hasError: Bool) {
        guard let synchronizeDrivingEnvironment else {
            return (0, false)
        }
        do {
            let result = try await synchronizeDrivingEnvironment(accountIdentifier)
            return (result.downloadedCount, result.firstError != nil)
        } catch let cancellation as CancellationError {
            throw cancellation
        } catch {
            return (0, true)
        }
    }

    /// 期限切れ Raw ログの自動退避を実行し、非キャンセルエラーをエラーキーへ変換します。
    ///
    /// 責務: `CancellationError` は再送出し、その他の退避失敗は専用エラーキーとして分離します。
    private static func runRawEvictionIfNeeded(
        _ evictStaleRawLogs: EvictStaleConnectionSessionRawLogsUseCase?,
        accountIdentifier: String
    ) throws -> String? {
        guard let evictStaleRawLogs else { return nil }
        do {
            try evictStaleRawLogs.execute(accountIdentifier: accountIdentifier)
            return nil
        } catch let cancellation as CancellationError {
            throw cancellation
        } catch {
            return "history.error.raw_eviction"
        }
    }

    /// CloudKit 同期タスクの終了結果を現在世代へ反映し、保留中の追従同期があれば起動します。
    ///
    /// 責務: 世代・アカウント一致時のみタスク参照を解放し、一覧再読込・気象同期通知・退避失敗反映・キャンセル復帰・追従同期を行います。
    /// - Parameters:
    ///   - generation: 同期開始時の世代番号。
    ///   - accountIdentifier: 同期対象のアカウント識別子。
    ///   - phase: 同期終了後に設定する同期表示段階。
    ///   - reloads: ローカル一覧を再読込するか。
    ///   - drivingEnvironmentDownloadedCount: 新規ダウンロードされた走行環境データの件数。
    ///   - rawEvictionFailureKey: 自動退避が失敗した場合のエラーキー。
    private func finishSync(
        generation: UInt,
        accountIdentifier: String,
        phase: ConnectionHistorySyncPhase,
        reloads: Bool,
        drivingEnvironmentDownloadedCount: Int = 0,
        rawEvictionFailureKey: String? = nil
    ) {
        guard syncGeneration == generation, self.accountIdentifier == accountIdentifier else { return }
        syncTask = nil
        if deferSyncIfBatchRunning(reloads: reloads, phase: phase) { return }
        if reloads { loadSessions() }
        if drivingEnvironmentDownloadedCount > 0 {
            drivingEnvironmentDidSync?()
        }
        state.syncPhase = phase
        if let rawEvictionFailureKey {
            state.rawEvictionFailureKey = rawEvictionFailureKey
        }
        let shouldFollowUp = needsFollowUpSync && phase != .idle
        needsFollowUpSync = false
        if shouldFollowUp {
            refreshSessions()
        }
    }

    /// 指定された未送信セッションのiCloudアップロードを開始または待機キューへ積みます。
    ///
    /// 責務: 1件の送信可能な終了済みセッションを重複排除の上、実行中ならFIFO待機列へ積み、空いていれば即開始します。
    /// - Parameter sessionID: アップロード対象の接続セッションID。
    func uploadSession(_ sessionID: ConnectionSessionID) {
        guard !state.isBatchOperationRunning,
              let accountIdentifier,
              synchronizeSessions != nil || uploadLocationTrack != nil else { return }
        guard state.deletingSessionID != sessionID,
              let session = state.sessions.first(where: { $0.id == sessionID }),
              ConnectionHistorySessionActionPolicy().isEligibleForUpload(
                  session,
                  pendingLocationTrackSessionIDs: state.pendingLocationTrackSessionIDs
              ) else { return }
        if uploadTask != nil || deletionTask != nil {
            _ = uploadQueue.enqueue(sessionID, currentlyUploadingID: state.uploadingSessionID)
            return
        }
        startUpload(session, accountIdentifier: accountIdentifier, clearsPreviousFailure: true)
    }

    /// 個別セッションのアップロードタスクを排他コーディネータ経由で起動します。
    ///
    /// 責務: 世代管理付きアップロードを実行し、完了・他端末削除・失敗・キャンセル時の状態片付けと次キュー消化へ繋ぎます。
    /// - Parameters:
    ///   - session: アップロード開始時点の対象セッション。
    ///   - accountIdentifier: 対象アカウント識別子。
    ///   - clearsPreviousFailure: 開始時に既存の失敗セッション表示を消去するか。
    private func startUpload(
        _ session: ConnectionSession,
        accountIdentifier: String,
        clearsPreviousFailure: Bool
    ) {
        uploadGeneration &+= 1
        let generation = uploadGeneration
        state.uploadingSessionID = session.id
        state.uploadProgress = 0
        if clearsPreviousFailure { state.uploadFailureSessionID = nil }
        uploadTask = Task { [weak self] in
            await self?.runSingleUploadTask(
                session: session,
                generation: generation,
                accountIdentifier: accountIdentifier
            )
        }
    }

    /// 排他コーディネータ経由でRawアップロード（未完了時のみ）と位置軌跡アップロードを実行します。
    ///
    /// 責務: Raw完了済みセッションではRaw送信をスキップして位置軌跡のみ送信し、結果を `finishUpload` へ引き渡します。
    /// - Parameters:
    ///   - session: 送信対象のセッション。
    ///   - generation: アップロード開始時の世代番号。
    ///   - accountIdentifier: 対象アカウント識別子。
    private func runSingleUploadTask(
        session: ConnectionSession,
        generation: UInt,
        accountIdentifier: String
    ) async {
        let synchronizeSessions = synchronizeSessions
        let uploadLocationTrack = uploadLocationTrack
        let needsRawUpload = session.rawLogSummary.cloudState != .uploaded
            && session.rawLogSummary.localState != .removed
        do {
            try await synchronizationCoordinator.perform {
                if needsRawUpload, let synchronizeSessions {
                    try await synchronizeSessions.upload(
                        sessionID: session.id,
                        accountIdentifier: accountIdentifier,
                        progress: { [weak self] progress in
                            guard let self,
                                  self.uploadGeneration == generation,
                                  self.accountIdentifier == accountIdentifier else { return }
                            self.state.uploadProgress = min(max(progress, 0), 1)
                        }
                    )
                }
                try await uploadLocationTrack?(session.id, accountIdentifier)
            }
            finishUpload(sessionID: session.id, generation: generation, accountIdentifier: accountIdentifier, outcome: .succeeded)
        } catch is CancellationError {
            finishUpload(sessionID: session.id, generation: generation, accountIdentifier: accountIdentifier, outcome: .cancelled)
        } catch ConnectionSessionRepositoryError.remotelyDeleted {
            finishUpload(sessionID: session.id, generation: generation, accountIdentifier: accountIdentifier, outcome: .remotelyDeleted)
        } catch {
            finishUpload(sessionID: session.id, generation: generation, accountIdentifier: accountIdentifier, outcome: .failed)
        }
    }

    /// 個別セッションアップロードの終了結果を現在世代へ反映し、必要なら次の待機アイテムを開始します。
    ///
    /// 責務: タスク参照と進捗表示を解放し、他端末削除済みまたは一覧消失時は汎用再試行アラートを出さず次キューへ進みます。
    /// - Parameters:
    ///   - sessionID: 対象セッションID。
    ///   - generation: 開始時の世代番号。
    ///   - accountIdentifier: 開始時のアカウント識別子。
    ///   - outcome: アップロード終了結果。
    private func finishUpload(
        sessionID: ConnectionSessionID,
        generation: UInt,
        accountIdentifier: String,
        outcome: AsyncStepOutcome
    ) {
        guard uploadGeneration == generation, self.accountIdentifier == accountIdentifier else { return }
        uploadTask = nil
        state.uploadingSessionID = nil
        state.uploadProgress = nil
        if deferUploadDuringBatchIfNeeded(sessionID: sessionID, outcome: outcome) { return }
        switch outcome {
        case .succeeded, .remotelyDeleted:
            if state.uploadFailureSessionID == sessionID { state.uploadFailureSessionID = nil }
            loadSessions()
            startNextQueuedUploadIfNeeded()
        case .failed:
            handleFailedUploadCompletion(sessionID: sessionID)
        case .cancelled:
            break
        }
    }

    /// 一括処理中に先行同期が完了した場合に追従同期フラグだけを保持して反映を先送りします。
    ///
    /// 責務: 一括処理ループ中の意図しない一覧再読込や追従同期連発を防ぎます。
    /// - Parameters:
    ///   - reloads: 同期完了時に一覧再読込が必要だったか。
    ///   - phase: 同期タスクの終了段階。
    /// - Returns: 一括処理中のため反映を先送りした場合は `true`。
    private func deferSyncIfBatchRunning(reloads: Bool, phase: ConnectionHistorySyncPhase) -> Bool {
        guard state.isBatchOperationRunning else { return false }
        if reloads || phase == .failed {
            needsFollowUpSync = true
        }
        return true
    }

    /// 一括処理中に先行アップロードが完了した場合に一覧再読込と次キュー起動を先送りします。
    ///
    /// 責務: 一括処理完了後に1回だけ行う再読込とキュー再開へ集約します。
    /// - Parameters:
    ///   - sessionID: 完了したアップロードのセッションID。
    ///   - outcome: アップロード終了結果。
    /// - Returns: 一括処理中のため後続処理を保留した場合は `true`。
    private func deferUploadDuringBatchIfNeeded(
        sessionID: ConnectionSessionID,
        outcome: AsyncStepOutcome
    ) -> Bool {
        guard state.isBatchOperationRunning else { return false }
        if outcome == .failed, state.sessions.contains(where: { $0.id == sessionID }) {
            state.uploadFailureSessionID = sessionID
        }
        return true
    }

    /// 単一アップロード失敗時の一覧更新・失敗表示設定・次キュー起動を行います。
    ///
    /// 責務: 一覧へセッションが残存する場合のみ失敗通知を出し、次の待機アイテムへ進みます。
    /// - Parameter sessionID: 失敗したセッションID。
    private func handleFailedUploadCompletion(sessionID: ConnectionSessionID) {
        loadSessions()
        if state.sessions.contains(where: { $0.id == sessionID }) {
            state.uploadFailureSessionID = sessionID
        } else if state.uploadFailureSessionID == sessionID {
            state.uploadFailureSessionID = nil
        }
        startNextQueuedUploadIfNeeded()
    }

    /// 待機キューから送信可能な次のセッションを取り出してアップロードを開始します。
    ///
    /// 責務: 削除済み・送信不要となった項目を読み飛ばしつつ、FIFO順で次件を起動します。
    func startNextQueuedUploadIfNeeded() {
        guard uploadTask == nil,
              deletionTask == nil,
              let accountIdentifier,
              synchronizeSessions != nil || uploadLocationTrack != nil else { return }
        let policy = ConnectionHistorySessionActionPolicy()
        while let nextID = uploadQueue.dequeueNext() {
            guard state.deletingSessionID != nextID,
                  let session = state.sessions.first(where: { $0.id == nextID }),
                  policy.isEligibleForUpload(
                      session,
                      pendingLocationTrackSessionIDs: state.pendingLocationTrackSessionIDs
                  ) else { continue }
            startUpload(session, accountIdentifier: accountIdentifier, clearsPreviousFailure: false)
            return
        }
    }
}
