import Observation

/// アカウント単位の接続セッション照会を履歴表示状態へ変換します。
@MainActor
@Observable
final class ConnectionHistoryModel {
    /// Platformが描画する現在の履歴状態です。
    var state: ConnectionHistoryState
    /// セッションの永続化照会境界です。
    @ObservationIgnored private let repository: any ConnectionSessionRepository
    /// セッション単位のCloudKit同期ユースケースです。
    @ObservationIgnored private let synchronizeSessions: SynchronizeConnectionSessionsUseCase?
    /// 現在端末のRawログ容量解放ユースケースです。
    @ObservationIgnored private let releaseRawCache: ReleaseConnectionSessionRawCacheUseCase?
    /// iCloudを含む全端末セッション削除ユースケースです。
    @ObservationIgnored private let deleteSessionEverywhere: DeleteConnectionSessionEverywhereUseCase?
    /// 自動判別できない停止をユーザー確認済みとして保存するユースケースです。
    @ObservationIgnored private let reviewInterruptedSession: ReviewInterruptedConnectionSessionUseCase?
    /// 期限切れRawログをCloudKit保管へ退避するユースケースです。
    @ObservationIgnored private let evictStaleRawLogs: EvictStaleConnectionSessionRawLogsUseCase?
    /// CloudKit同期・アップロード・削除をFIFO直列化する共有コーディネータです。
    @ObservationIgnored private let synchronizationCoordinator: LogHistoryCloudSynchronizationCoordinator
    /// 現在のAppleアカウント識別子です。
    @ObservationIgnored private var accountIdentifier: String?
    /// 古いアカウント同期完了を現在状態へ反映しないための世代です。
    @ObservationIgnored private var syncGeneration: UInt = 0
    /// 現在進行中のCloudKit同期タスクです。
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    /// 現在進行中の単一セッションアップロードタスクです。
    @ObservationIgnored private var uploadTask: Task<Void, Never>?
    /// 古いアカウントのアップロード完了を現在状態へ反映しないための世代です。
    @ObservationIgnored private var uploadGeneration: UInt = 0
    /// アップロード完了待ちのセッション識別子を保持するFIFOキューです。
    @ObservationIgnored private var uploadQueue = ConnectionHistoryUploadQueue()
    /// 現在進行中の全端末削除タスクです。
    @ObservationIgnored private var deletionTask: Task<Void, Never>?
    /// 古いアカウントまたは置換済み削除完了を反映しないための世代です。
    @ObservationIgnored private var deletionGeneration: UInt = 0

    /// 初期状態とセッション照会先を固定して生成します。
    ///
    /// 責務: 接続履歴表示状態を1件のセッション照会境界と排他コーディネータへ結び付けます。
    /// - Parameters:
    ///   - state: Platformへ公開する初期状態。
    ///   - repository: アカウント単位のセッション取得先。
    ///   - synchronizeSessions: セッション単位のCloudKit同期ユースケース。
    ///   - releaseRawCache: 現在端末のRawログ容量解放ユースケース。
    ///   - deleteSessionEverywhere: iCloudを含む全端末セッション削除ユースケース。
    ///   - reviewInterruptedSession: ユーザー操作による停止の確認結果を保存するユースケース。
    ///   - evictStaleRawLogs: 3日以上未閲覧のRawログを端末から退避するユースケース。
    ///   - synchronizationCoordinator: CloudKit同期・アップロード・削除を直列化する共有コーディネータ。
    init(
        state: ConnectionHistoryState,
        repository: any ConnectionSessionRepository,
        synchronizeSessions: SynchronizeConnectionSessionsUseCase? = nil,
        releaseRawCache: ReleaseConnectionSessionRawCacheUseCase? = nil,
        deleteSessionEverywhere: DeleteConnectionSessionEverywhereUseCase? = nil,
        reviewInterruptedSession: ReviewInterruptedConnectionSessionUseCase? = nil,
        evictStaleRawLogs: EvictStaleConnectionSessionRawLogsUseCase? = nil,
        synchronizationCoordinator: LogHistoryCloudSynchronizationCoordinator = LogHistoryCloudSynchronizationCoordinator()
    ) {
        self.state = state
        self.repository = repository
        self.synchronizeSessions = synchronizeSessions
        self.releaseRawCache = releaseRawCache
        self.deleteSessionEverywhere = deleteSessionEverywhere
        self.reviewInterruptedSession = reviewInterruptedSession
        self.evictStaleRawLogs = evictStaleRawLogs
        self.synchronizationCoordinator = synchronizationCoordinator
    }

    /// 空の履歴状態と指定セッション照会先を使って生成します。
    ///
    /// 責務: 1件のセッション照会境界を標準的な接続履歴モデルへ変換します。
    /// - Parameters:
    ///   - repository: アカウント単位のセッション取得先。
    ///   - synchronizeSessions: セッション単位のCloudKit同期ユースケース。
    ///   - releaseRawCache: 現在端末のRawログ容量解放ユースケース。
    ///   - deleteSessionEverywhere: iCloudを含む全端末セッション削除ユースケース。
    ///   - reviewInterruptedSession: ユーザー操作による停止の確認結果を保存するユースケース。
    ///   - evictStaleRawLogs: 3日以上未閲覧のRawログを端末から退避するユースケース。
    ///   - synchronizationCoordinator: CloudKit同期・アップロード・削除を直列化する共有コーディネータ。
    convenience init(
        repository: any ConnectionSessionRepository,
        synchronizeSessions: SynchronizeConnectionSessionsUseCase? = nil,
        releaseRawCache: ReleaseConnectionSessionRawCacheUseCase? = nil,
        deleteSessionEverywhere: DeleteConnectionSessionEverywhereUseCase? = nil,
        reviewInterruptedSession: ReviewInterruptedConnectionSessionUseCase? = nil,
        evictStaleRawLogs: EvictStaleConnectionSessionRawLogsUseCase? = nil,
        synchronizationCoordinator: LogHistoryCloudSynchronizationCoordinator = LogHistoryCloudSynchronizationCoordinator()
    ) {
        self.init(
            state: ConnectionHistoryState(),
            repository: repository,
            synchronizeSessions: synchronizeSessions,
            releaseRawCache: releaseRawCache,
            deleteSessionEverywhere: deleteSessionEverywhere,
            reviewInterruptedSession: reviewInterruptedSession,
            evictStaleRawLogs: evictStaleRawLogs,
            synchronizationCoordinator: synchronizationCoordinator
        )
    }

    /// 型付き操作を履歴照会へ変換します。
    ///
    /// 責務: 1件のLogHistory操作を対応する履歴状態変更またはユースケースへ振り分けます。
    /// - Parameter action: AppまたはPlatformから通知された操作。
    func send(_ action: ConnectionHistoryAction) {
        switch action {
        case let .accountIdentifierChanged(identifier): activateAccount(identifier)
        case .refreshRequested: refreshSessions()
        case .localDataChanged: loadSessions()
        case let .automaticUploadChanged(isEnabled): updateAutomaticUpload(isEnabled)
        case let .sessionUploadRequested(sessionID): uploadSession(sessionID)
        case .sessionUploadFailureDismissed: state.uploadFailureSessionID = nil
        case let .filterStartDateChanged(date): state.filterStartDate = date
        case let .filterEndDateChanged(date): state.filterEndDate = date
        case let .endReasonFilterChanged(filter): state.endReasonFilter = filter
        case let .sortOrderChanged(order): state.sortOrder = order
        case .filtersReset:
            state.filterStartDate = nil
            state.filterEndDate = nil
            state.endReasonFilter = .all
        case let .stopReviewRequested(sessionID): prepareStopReview(sessionID: sessionID)
        case .stopReviewConfirmed: confirmStopReview()
        case .stopReviewCancelled: state.stopReviewPrompt = nil
        case .stopReviewFailureDismissed: state.stopReviewFailureKey = nil
        case let .localRawRemovalRequested(sessionID): prepareRawRemoval(sessionID: sessionID)
        case .localRawRemovalConfirmed: confirmRawRemoval()
        case .localRawRemovalCancelled: state.rawRemovalPrompt = nil
        case let .sessionDeletionRequested(sessionID): prepareSessionDeletion(sessionID: sessionID)
        case .sessionDeletionConfirmed: confirmSessionDeletion()
        case .sessionDeletionCancelled: state.sessionDeletionPrompt = nil
        case .sessionDeletionFailureDismissed: state.sessionDeletionFailureKey = nil
        }
    }

    /// 自動アップロード設定を更新し、有効から無効へ切り替わった瞬間のみ待機キューを破棄します。
    ///
    /// 責務: アカウント削除開始や設定オフ切替時に自動送信待ちキューをクリアし、手動アップロード連続押下時は維持します。
    /// - Parameter isEnabled: 新しい自動アップロード設定。
    private func updateAutomaticUpload(_ isEnabled: Bool) {
        let wasEnabled = state.automaticUploadEnabled
        state.automaticUploadEnabled = isEnabled
        if wasEnabled && !isEnabled {
            uploadQueue.removeAll()
        }
    }

    /// 指定セッションのユーザー操作停止確認を準備します。
    ///
    /// 責務: 1件の確認可能なセッションIDを観測済み終了理由を含む確認表示へ変換します。
    /// - Parameter sessionID: 確認対象の接続セッションID。
    private func prepareStopReview(sessionID: ConnectionSessionID) {
        guard reviewInterruptedSession != nil,
              let session = state.sessions.first(where: { $0.id == sessionID }),
              session.needsStopReview,
              let reason = session.endReason else { return }
        state.stopReviewFailureKey = nil
        state.stopReviewPrompt = ConnectionSessionStopReviewPrompt(
            sessionID: sessionID,
            observedReason: reason
        )
    }

    /// 表示中の停止確認を正式データ扱いとして保存します。
    ///
    /// 責務: 現在の停止確認内容をユーザー操作停止の永続化と履歴再読込へ変換します。
    private func confirmStopReview() {
        guard let prompt = state.stopReviewPrompt,
              let session = state.sessions.first(where: { $0.id == prompt.sessionID }),
              let reviewInterruptedSession else { return }
        do {
            _ = try reviewInterruptedSession.execute(session: session)
            state.stopReviewPrompt = nil
            loadSessions()
        } catch {
            state.stopReviewPrompt = nil
            state.stopReviewFailureKey = "history.stop_review.error"
        }
    }

    /// 新しいアカウントへ履歴読込範囲を切り替えます。
    ///
    /// 責務: 1件の認証識別子変更を履歴状態と待機キューの初期化および再読込へ反映します。
    /// - Parameter identifier: 新しいAppleアカウント識別子。
    private func activateAccount(_ identifier: String?) {
        guard identifier != accountIdentifier else { return }
        accountIdentifier = identifier
        uploadQueue.removeAll()
        syncTask?.cancel()
        syncTask = nil
        uploadTask?.cancel()
        uploadTask = nil
        deletionTask?.cancel()
        deletionTask = nil
        syncGeneration &+= 1
        uploadGeneration &+= 1
        deletionGeneration &+= 1
        state = ConnectionHistoryState()
        guard identifier?.isEmpty == false else { return }
        refreshSessions()
    }

    /// 指定セッションの全端末物理削除確認を準備します。
    ///
    /// 責務: 1件の終了済みセッションIDを全端末削除警告の表示状態へ変換します。
    /// - Parameter sessionID: 削除候補の接続セッションID。
    private func prepareSessionDeletion(sessionID: ConnectionSessionID) {
        guard deleteSessionEverywhere != nil,
              state.deletingSessionID == nil,
              let session = state.sessions.first(where: { $0.id == sessionID }),
              session.endedAt != nil else { return }
        state.sessionDeletionPrompt = ConnectionSessionDeletionPrompt(
            sessionID: sessionID,
            recordCount: session.rawLogSummary.recordCount,
            byteCount: session.rawLogSummary.byteCount
        )
    }

    /// 全端末削除の結果区分です。
    private enum AsyncStepOutcome {
        case succeeded
        case cancelled
        case failed
    }

    /// 確認済みセッションを全端末削除処理へ渡します。
    ///
    /// 責務: 現在の削除確認状態を先行同期・アップロード停止後の排他的なCloudKit削除伝播とローカル物理削除へ変換します。
    private func confirmSessionDeletion() {
        guard let prompt = state.sessionDeletionPrompt,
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
    private func finishDeletion(generation: UInt, accountIdentifier: String?, outcome: AsyncStepOutcome) {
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
        case .cancelled: break
        }
    }

    /// ローカル履歴を即時反映してからCloudKit同期を開始します。
    ///
    /// 責務: 現在アカウントの更新要求をローカル表示と排他直列化された最新世代の端末間同期へ変換します。
    private func refreshSessions() {
        loadSessions()
        guard let accountIdentifier, let synchronizeSessions else { return }
        guard syncTask == nil else { return }
        syncGeneration &+= 1
        let generation = syncGeneration
        let evictStaleRawLogs = evictStaleRawLogs
        let coordinator = synchronizationCoordinator
        state.syncPhase = .syncing
        syncTask = Task { [weak self] in
            do {
                try await coordinator.perform {
                    try await synchronizeSessions.execute(
                        accountIdentifier: accountIdentifier,
                        uploadsPendingSessions: false
                    )
                    try evictStaleRawLogs?.execute(accountIdentifier: accountIdentifier)
                }
                self?.finishSync(generation: generation, accountIdentifier: accountIdentifier, phase: .synchronized, reloads: true)
            } catch is CancellationError {
                self?.finishSync(generation: generation, accountIdentifier: accountIdentifier, phase: .idle, reloads: false)
            } catch {
                self?.finishSync(generation: generation, accountIdentifier: accountIdentifier, phase: .failed, reloads: false)
            }
        }
    }

    /// CloudKit 同期タスクの終了結果を現在世代へ反映します。
    ///
    /// 責務: 世代・アカウント一致時のみタスク参照を解放し、成功時の再読込とキャンセル時の `.idle` 復帰を行います。
    private func finishSync(generation: UInt, accountIdentifier: String, phase: ConnectionHistorySyncPhase, reloads: Bool) {
        guard syncGeneration == generation, self.accountIdentifier == accountIdentifier else { return }
        syncTask = nil
        if reloads { loadSessions() }
        state.syncPhase = phase
    }

    /// 指定された未送信セッションのiCloudアップロードを開始または待機キューへ積みます。
    ///
    /// 責務: 1件の送信可能な終了済みセッションIDを重複排除の上、実行中ならFIFO待機列へ積み、空いていれば即開始します。
    /// - Parameter sessionID: アップロード対象の接続セッションID。
    private func uploadSession(_ sessionID: ConnectionSessionID) {
        guard let accountIdentifier, let synchronizeSessions else { return }
        guard state.deletingSessionID != sessionID,
              let session = state.sessions.first(where: { $0.id == sessionID }),
              ConnectionHistorySessionActionPolicy().isEligibleForUpload(session) else { return }
        if uploadTask != nil || deletionTask != nil {
            _ = uploadQueue.enqueue(sessionID, currentlyUploadingID: state.uploadingSessionID)
            return
        }
        startUpload(sessionID, accountIdentifier: accountIdentifier, synchronizeSessions: synchronizeSessions, clearsPreviousFailure: true)
    }

    /// 個別セッションのアップロードタスクを排他コーディネータ経由で起動します。
    ///
    /// 責務: 世代管理付きアップロードを実行し、完了・失敗・キャンセル時の状態片付けと次キュー消化へ繋ぎます。
    private func startUpload(
        _ sessionID: ConnectionSessionID,
        accountIdentifier: String,
        synchronizeSessions: SynchronizeConnectionSessionsUseCase,
        clearsPreviousFailure: Bool
    ) {
        uploadGeneration &+= 1
        let generation = uploadGeneration
        let coordinator = synchronizationCoordinator
        state.uploadingSessionID = sessionID
        state.uploadProgress = 0
        if clearsPreviousFailure { state.uploadFailureSessionID = nil }
        uploadTask = Task { [weak self] in
            do {
                try await coordinator.perform {
                    try await synchronizeSessions.upload(
                        sessionID: sessionID,
                        accountIdentifier: accountIdentifier,
                        progress: { [weak self] progress in
                            guard let self,
                                  self.uploadGeneration == generation,
                                  self.accountIdentifier == accountIdentifier else { return }
                            self.state.uploadProgress = min(max(progress, 0), 1)
                        }
                    )
                }
                self?.finishUpload(sessionID: sessionID, generation: generation, accountIdentifier: accountIdentifier, outcome: .succeeded)
            } catch is CancellationError {
                self?.finishUpload(sessionID: sessionID, generation: generation, accountIdentifier: accountIdentifier, outcome: .cancelled)
            } catch {
                self?.finishUpload(sessionID: sessionID, generation: generation, accountIdentifier: accountIdentifier, outcome: .failed)
            }
        }
    }

    /// 個別セッションアップロードの終了結果を現在世代へ反映し、必要なら次の待機アイテムを開始します。
    ///
    /// 責務: タスク参照と進捗表示を解放し、再試行成功時の失敗表示消去や非キャンセル終了時の次キュー起動を行います。
    private func finishUpload(sessionID: ConnectionSessionID, generation: UInt, accountIdentifier: String, outcome: AsyncStepOutcome) {
        guard uploadGeneration == generation, self.accountIdentifier == accountIdentifier else { return }
        uploadTask = nil
        state.uploadingSessionID = nil
        state.uploadProgress = nil
        switch outcome {
        case .succeeded:
            if state.uploadFailureSessionID == sessionID { state.uploadFailureSessionID = nil }
            loadSessions()
            startNextQueuedUploadIfNeeded()
        case .failed:
            state.uploadFailureSessionID = sessionID
            loadSessions()
            startNextQueuedUploadIfNeeded()
        case .cancelled: break
        }
    }

    /// 待機キューから送信可能な次のセッションを取り出してアップロードを開始します。
    ///
    /// 責務: 削除済み・既にアップロード済み・ローカル除去済みの項目を読み飛ばしつつ、FIFO 順で次件を起動します。
    private func startNextQueuedUploadIfNeeded() {
        guard uploadTask == nil,
              deletionTask == nil,
              let accountIdentifier,
              let synchronizeSessions else { return }
        let policy = ConnectionHistorySessionActionPolicy()
        while let nextID = uploadQueue.dequeueNext() {
            guard state.deletingSessionID != nextID,
                  let session = state.sessions.first(where: { $0.id == nextID }),
                  policy.isEligibleForUpload(session) else { continue }
            startUpload(nextID, accountIdentifier: accountIdentifier, synchronizeSessions: synchronizeSessions, clearsPreviousFailure: false)
            return
        }
    }

    /// 指定セッションのローカルRawログ除去確認を準備します。
    ///
    /// 責務: 1件のセッションIDをiCloud保管証跡付きの端末容量解放確認状態へ変換します。
    /// - Parameter sessionID: 除去候補の接続セッションID。
    private func prepareRawRemoval(sessionID: ConnectionSessionID) {
        guard let releaseRawCache,
              let session = state.sessions.first(where: { $0.id == sessionID }) else { return }
        let decision = releaseRawCache.decision(for: session)
        guard decision != .unavailable else { return }
        state.rawRemovalPrompt = ConnectionSessionRawRemovalPrompt(
            sessionID: sessionID,
            decision: decision,
            recordCount: session.rawLogSummary.recordCount,
            byteCount: session.rawLogSummary.byteCount
        )
    }

    /// ユーザー確認済みのRawログを現在端末から除去します。
    ///
    /// 責務: 現在の除去確認状態をローカルRawログ削除と履歴再読込へ変換します。
    private func confirmRawRemoval() {
        guard let prompt = state.rawRemovalPrompt,
              let session = state.sessions.first(where: { $0.id == prompt.sessionID }),
              let releaseRawCache else { return }
        do {
            try releaseRawCache.execute(session: session)
            state.rawRemovalPrompt = nil
            loadSessions()
        } catch {
            state.failureKey = "history.error.local_removal"
        }
    }

    /// 現在アカウントの接続履歴を保存先から読み込みます。
    ///
    /// 責務: 現在の1件のアカウントスコープへ接続履歴照会結果を反映します。
    private func loadSessions() {
        guard let accountIdentifier else { return }
        state.phase = .loading
        do {
            state.sessions = try repository.sessions(for: accountIdentifier)
            state.phase = .loaded
            state.failureKey = nil
        } catch {
            state.phase = .failed
            state.failureKey = "history.error.storage"
        }
    }
}
