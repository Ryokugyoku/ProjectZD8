import Observation
import ZD8Domain

/// アカウント単位の接続セッション照会を履歴表示状態へ変換します。
@MainActor
@Observable
final class ConnectionHistoryModel {
    /// Platformが描画する現在の履歴状態です。
    var state: ConnectionHistoryState
    /// セッションの永続化照会境界です。
    @ObservationIgnored let repository: any ConnectionSessionRepository
    /// セッション単位のCloudKit同期ユースケースです。
    @ObservationIgnored let synchronizeSessions: SynchronizeConnectionSessionsUseCase?
    /// 現在端末のRawログ容量解放ユースケースです。
    @ObservationIgnored let releaseRawCache: ReleaseConnectionSessionRawCacheUseCase?
    /// iCloudを含む全端末セッション削除ユースケースです。
    @ObservationIgnored let deleteSessionEverywhere: DeleteConnectionSessionEverywhereUseCase?
    /// 自動判別できない停止をユーザー確認済みとして保存するユースケースです。
    @ObservationIgnored let reviewInterruptedSession: ReviewInterruptedConnectionSessionUseCase?
    /// 期限切れRawログをCloudKit保管へ退避するユースケースです。
    @ObservationIgnored let evictStaleRawLogs: EvictStaleConnectionSessionRawLogsUseCase?
    /// 単一セッションの位置軌跡をiCloudへアップロードする処理です。
    @ObservationIgnored let uploadLocationTrack: (@MainActor (ConnectionSessionID, String) async throws -> Void)?
    /// iCloud未送信または要再送の位置軌跡を持つセッションID集合を返す処理です。
    @ObservationIgnored let loadPendingLocationTrackSessionIDs: (@MainActor (String) throws -> Set<ConnectionSessionID>)?
    /// 走行環境（気象）データの保留再送・差分同期を実行する処理です。
    @ObservationIgnored let synchronizeDrivingEnvironment: (@MainActor (String) async throws -> (downloadedCount: Int, firstError: (any Error)?))?
    /// 走行環境データの新規ダウンロード反映後に車両総括キャッシュ等へ通知する処理です。
    @ObservationIgnored let drivingEnvironmentDidSync: (@MainActor () -> Void)?
    /// CloudKit同期・アップロード・削除をFIFO直列化する共有コーディネータです。
    @ObservationIgnored let synchronizationCoordinator: LogHistoryCloudSynchronizationCoordinator
    /// 複数セッション一括操作ユースケースです。
    @ObservationIgnored let executeBatchOperation: ExecuteConnectionSessionBatchOperationUseCase
    /// 現在のAppleアカウント識別子です。
    @ObservationIgnored var accountIdentifier: String?
    /// 古いアカウント同期完了を現在状態へ反映しないための世代です。
    @ObservationIgnored var syncGeneration: UInt = 0
    /// 現在進行中のCloudKit同期タスクです。
    @ObservationIgnored var syncTask: Task<Void, Never>?
    /// 同期中に再同期要求が届いた場合に完了直後へ追従同期を実行するフラグです。
    @ObservationIgnored var needsFollowUpSync = false
    /// 現在進行中の単一セッションアップロードタスクです。
    @ObservationIgnored var uploadTask: Task<Void, Never>?
    /// 古いアカウントのアップロード完了を現在状態へ反映しないための世代です。
    @ObservationIgnored var uploadGeneration: UInt = 0
    /// アップロード完了待ちのセッション識別子を保持するFIFOキューです。
    @ObservationIgnored var uploadQueue = ConnectionHistoryUploadQueue()
    /// 現在進行中の全端末削除タスクです。
    @ObservationIgnored var deletionTask: Task<Void, Never>?
    /// 古いアカウントまたは置換済み削除完了を反映しないための世代です。
    @ObservationIgnored var deletionGeneration: UInt = 0
    /// 現在進行中の一括操作タスクです。
    @ObservationIgnored var batchTask: Task<Void, Never>?
    /// 古いアカウントまたは置換済み一括操作完了を反映しないための世代です。
    @ObservationIgnored var batchGeneration: UInt = 0

    /// 初期状態とセッション照会先を固定して生成します。
    ///
    /// 責務: 接続履歴表示状態をセッション照会境界・各ユースケース・排他コーディネータへ結び付けます。
    /// - Parameters:
    ///   - state: Platformへ公開する初期状態。
    ///   - repository: アカウント単位のセッション取得先。
    ///   - synchronizeSessions: セッション単位のCloudKit同期ユースケース。
    ///   - releaseRawCache: 現在端末のRawログ容量解放ユースケース。
    ///   - deleteSessionEverywhere: iCloudを含む全端末セッション削除ユースケース。
    ///   - reviewInterruptedSession: ユーザー操作による停止の確認結果を保存するユースケース。
    ///   - evictStaleRawLogs: 3日以上未閲覧のRawログを端末から退避するユースケース。
    ///   - synchronizationCoordinator: CloudKit同期・アップロード・削除を直列化する共有コーディネータ。
    ///   - uploadLocationTrack: 単一セッションの位置軌跡をiCloudへ送信する処理。
    ///   - loadPendingLocationTrackSessionIDs: 未送信・要再送の位置軌跡セッションID集合を取得する処理。
    ///   - synchronizeDrivingEnvironment: 走行環境データの保留再送・差分ダウンロード処理。
    ///   - drivingEnvironmentDidSync: 走行環境データの保存完了後に車両総括等へ更新を伝える通知処理。
    init(
        state: ConnectionHistoryState,
        repository: any ConnectionSessionRepository,
        synchronizeSessions: SynchronizeConnectionSessionsUseCase? = nil,
        releaseRawCache: ReleaseConnectionSessionRawCacheUseCase? = nil,
        deleteSessionEverywhere: DeleteConnectionSessionEverywhereUseCase? = nil,
        reviewInterruptedSession: ReviewInterruptedConnectionSessionUseCase? = nil,
        evictStaleRawLogs: EvictStaleConnectionSessionRawLogsUseCase? = nil,
        synchronizationCoordinator: LogHistoryCloudSynchronizationCoordinator = LogHistoryCloudSynchronizationCoordinator(),
        executeBatchOperation: ExecuteConnectionSessionBatchOperationUseCase? = nil,
        uploadLocationTrack: (@MainActor (ConnectionSessionID, String) async throws -> Void)? = nil,
        loadPendingLocationTrackSessionIDs: (@MainActor (String) throws -> Set<ConnectionSessionID>)? = nil,
        synchronizeDrivingEnvironment: (@MainActor (String) async throws -> (downloadedCount: Int, firstError: (any Error)?))? = nil,
        drivingEnvironmentDidSync: (@MainActor () -> Void)? = nil
    ) {
        self.state = state
        self.repository = repository
        self.synchronizeSessions = synchronizeSessions
        self.releaseRawCache = releaseRawCache
        self.deleteSessionEverywhere = deleteSessionEverywhere
        self.reviewInterruptedSession = reviewInterruptedSession
        self.evictStaleRawLogs = evictStaleRawLogs
        self.synchronizationCoordinator = synchronizationCoordinator
        self.executeBatchOperation = executeBatchOperation ?? ExecuteConnectionSessionBatchOperationUseCase(
            deleteSessionEverywhere: deleteSessionEverywhere,
            releaseRawCache: releaseRawCache,
            reviewInterruptedSession: reviewInterruptedSession,
            synchronizationCoordinator: synchronizationCoordinator
        )
        self.uploadLocationTrack = uploadLocationTrack
        self.loadPendingLocationTrackSessionIDs = loadPendingLocationTrackSessionIDs
        self.synchronizeDrivingEnvironment = synchronizeDrivingEnvironment
        self.drivingEnvironmentDidSync = drivingEnvironmentDidSync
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
    ///   - uploadLocationTrack: 単一セッションの位置軌跡をiCloudへ送信する処理。
    ///   - loadPendingLocationTrackSessionIDs: 未送信・要再送の位置軌跡セッションID集合を取得する処理。
    ///   - synchronizeDrivingEnvironment: 走行環境データの保留再送・差分ダウンロード処理。
    ///   - drivingEnvironmentDidSync: 走行環境データの保存完了後に車両総括等へ更新を伝える通知処理。
    convenience init(
        repository: any ConnectionSessionRepository,
        synchronizeSessions: SynchronizeConnectionSessionsUseCase? = nil,
        releaseRawCache: ReleaseConnectionSessionRawCacheUseCase? = nil,
        deleteSessionEverywhere: DeleteConnectionSessionEverywhereUseCase? = nil,
        reviewInterruptedSession: ReviewInterruptedConnectionSessionUseCase? = nil,
        evictStaleRawLogs: EvictStaleConnectionSessionRawLogsUseCase? = nil,
        synchronizationCoordinator: LogHistoryCloudSynchronizationCoordinator = LogHistoryCloudSynchronizationCoordinator(),
        executeBatchOperation: ExecuteConnectionSessionBatchOperationUseCase? = nil,
        uploadLocationTrack: (@MainActor (ConnectionSessionID, String) async throws -> Void)? = nil,
        loadPendingLocationTrackSessionIDs: (@MainActor (String) throws -> Set<ConnectionSessionID>)? = nil,
        synchronizeDrivingEnvironment: (@MainActor (String) async throws -> (downloadedCount: Int, firstError: (any Error)?))? = nil,
        drivingEnvironmentDidSync: (@MainActor () -> Void)? = nil
    ) {
        self.init(
            state: ConnectionHistoryState(),
            repository: repository,
            synchronizeSessions: synchronizeSessions,
            releaseRawCache: releaseRawCache,
            deleteSessionEverywhere: deleteSessionEverywhere,
            reviewInterruptedSession: reviewInterruptedSession,
            evictStaleRawLogs: evictStaleRawLogs,
            synchronizationCoordinator: synchronizationCoordinator,
            executeBatchOperation: executeBatchOperation,
            uploadLocationTrack: uploadLocationTrack,
            loadPendingLocationTrackSessionIDs: loadPendingLocationTrackSessionIDs,
            synchronizeDrivingEnvironment: synchronizeDrivingEnvironment,
            drivingEnvironmentDidSync: drivingEnvironmentDidSync
        )
    }

    /// 型付き操作を履歴照会へ変換します。
    ///
    /// 責務: 1件のLogHistory操作を領域別サブハンドラへ振り分けます。
    /// - Parameter action: AppまたはPlatformから通知された操作。
    func send(_ action: ConnectionHistoryAction) {
        switch action {
        case let .accountIdentifierChanged(identifier):
            activateAccount(identifier)
        case .refreshRequested, .localDataChanged, .sessionDrivingKPIUpdated,
             .sessionAcquisitionLoadSummaryUpdated, .automaticUploadChanged,
             .sessionUploadRequested, .sessionUploadFailureDismissed, .syncFailureDismissed:
            handleSyncAndUploadAction(action)
        case .filterStartDateChanged, .filterEndDateChanged, .endReasonFilterChanged,
             .sortOrderChanged, .shortSessionsFilterChanged, .filtersReset:
            handleFilterAction(action)
        case .stopReviewRequested, .stopReviewConfirmed, .stopReviewCancelled, .stopReviewFailureDismissed:
            handleStopReviewAction(action)
        case .localRawRemovalRequested, .localRawRemovalConfirmed, .localRawRemovalCancelled,
             .rawRemovalFailureDismissed, .rawEvictionFailureDismissed:
            handleRawMaintenanceAction(action)
        case .sessionDeletionRequested, .sessionDeletionConfirmed,
             .sessionDeletionCancelled, .sessionDeletionFailureDismissed:
            handleSessionDeletionAction(action)
        case .batchSelectionEntered, .batchSelectionExited, .batchSelectionToggled,
             .batchSelectionReplaced, .batchSelectAllRequested, .batchDeselectAllRequested,
             .batchSelectionReconciled, .batchOperationRequested, .batchOperationConfirmed,
             .batchOperationCancelled, .batchExecutionCancelled, .batchResultDismissed:
            handleBatchAction(action)
        }
    }

    /// 同期・ローカル更新・アップロード関連の操作を処理します。
    ///
    /// 責務: 同期要求、ローカルデータ再読込、アップロード関連アクションを対応処理へ変換します。
    /// - Parameter action: 同期・アップロード領域の操作。
    private func handleSyncAndUploadAction(_ action: ConnectionHistoryAction) {
        switch action {
        case .refreshRequested: refreshSessions()
        case .localDataChanged: loadSessions()
        case let .sessionDrivingKPIUpdated(updatedSession): applyUpdatedDrivingKPI(updatedSession)
        case let .sessionAcquisitionLoadSummaryUpdated(updatedSession): applyUpdatedAcquisitionLoadSummary(updatedSession)
        case let .automaticUploadChanged(isEnabled): updateAutomaticUpload(isEnabled)
        case let .sessionUploadRequested(sessionID): uploadSession(sessionID)
        case .sessionUploadFailureDismissed: state.uploadFailureSessionID = nil
        case .syncFailureDismissed:
            if state.syncPhase == .failed { state.syncPhase = .idle }
        default: break
        }
    }

    /// 絞り込み条件・並び順の変更操作を処理します。
    ///
    /// 責務: 日付・終了理由・並び順フィルタおよびリセット操作を履歴状態へ反映します。
    /// - Parameter action: 絞り込み領域の操作。
    private func handleFilterAction(_ action: ConnectionHistoryAction) {
        switch action {
        case let .filterStartDateChanged(date): state.filterStartDate = date
        case let .filterEndDateChanged(date): state.filterEndDate = date
        case let .endReasonFilterChanged(filter): state.endReasonFilter = filter
        case let .sortOrderChanged(order): state.sortOrder = order
        case let .shortSessionsFilterChanged(hidesShort): state.hidesShortSessions = hidesShort
        case .filtersReset:
            state.filterStartDate = nil
            state.filterEndDate = nil
            state.endReasonFilter = .all
            state.hidesShortSessions = false
        default: break
        }
    }

    /// ユーザー停止確認に関する操作を処理します。
    ///
    /// 責務: 停止確認のプロンプト準備・確定・取消・失敗消去を実行します。
    /// - Parameter action: 停止確認領域の操作。
    private func handleStopReviewAction(_ action: ConnectionHistoryAction) {
        switch action {
        case let .stopReviewRequested(sessionID): prepareStopReview(sessionID: sessionID)
        case .stopReviewConfirmed: confirmStopReview()
        case .stopReviewCancelled: state.stopReviewPrompt = nil
        case .stopReviewFailureDismissed: state.stopReviewFailureKey = nil
        default: break
        }
    }

    /// ローカルRaw容量解放および自動退避失敗バナーに関する操作を処理します。
    ///
    /// 責務: Raw除去確認の準備・確定・取消およびRawエラーバナー消去を実行します。
    /// - Parameter action: Raw管理領域の操作。
    private func handleRawMaintenanceAction(_ action: ConnectionHistoryAction) {
        switch action {
        case let .localRawRemovalRequested(sessionID): prepareRawRemoval(sessionID: sessionID)
        case .localRawRemovalConfirmed: confirmRawRemoval()
        case .localRawRemovalCancelled: state.rawRemovalPrompt = nil
        case .rawRemovalFailureDismissed: state.rawRemovalFailureKey = nil
        case .rawEvictionFailureDismissed: state.rawEvictionFailureKey = nil
        default: break
        }
    }

    /// 全端末セッション物理削除に関する操作を処理します。
    ///
    /// 責務: 削除確認のプロンプト準備・確定・取消・失敗消去を実行します。
    /// - Parameter action: 全端末削除領域の操作。
    private func handleSessionDeletionAction(_ action: ConnectionHistoryAction) {
        switch action {
        case let .sessionDeletionRequested(sessionID): prepareSessionDeletion(sessionID: sessionID)
        case .sessionDeletionConfirmed: confirmSessionDeletion()
        case .sessionDeletionCancelled: state.sessionDeletionPrompt = nil
        case .sessionDeletionFailureDismissed: state.sessionDeletionFailureKey = nil
        default: break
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
        guard !state.isBatchOperationRunning,
              reviewInterruptedSession != nil,
              let session = state.sessions.first(where: { $0.id == sessionID }),
              session.needsStopReview,
              let reason = session.endReason else { return }
        state.stopReviewFailureKey = nil
        state.stopReviewPrompt = ConnectionSessionStopReviewPrompt(
            sessionID: sessionID,
            observedReason: reason
        )
    }

    /// 表示中の停止確認を正式データ扱いとして保存し、CloudKit同期を起動します。
    ///
    /// 責務: 現在の停止確認内容をユーザー操作停止として保存し、即座の一覧反映と端末間同期へ変換します。
    private func confirmStopReview() {
        guard !state.isBatchOperationRunning,
              let prompt = state.stopReviewPrompt,
              let session = state.sessions.first(where: { $0.id == prompt.sessionID }),
              let reviewInterruptedSession else { return }
        do {
            _ = try reviewInterruptedSession.execute(session: session)
            state.stopReviewPrompt = nil
            refreshSessions()
        } catch {
            state.stopReviewPrompt = nil
            state.stopReviewFailureKey = "history.stop_review.error"
        }
    }

    /// 新しいアカウントへ履歴読込範囲を切り替えます。
    ///
    /// 責務: 1件の認証識別子変更を履歴状態と待機キュー・追従同期フラグの初期化および再読込へ反映します。
    /// 未設定からの初回サインインのみ先行設定済み `automaticUploadEnabled` を維持し、別アカウント切替時は漏洩防止のためリセットします。
    /// - Parameter identifier: 新しいAppleアカウント識別子。
    private func activateAccount(_ identifier: String?) {
        guard identifier != accountIdentifier else { return }
        let previousIdentifier = accountIdentifier
        let preservedAutomaticUpload = (previousIdentifier == nil && identifier?.isEmpty == false)
            ? state.automaticUploadEnabled
            : false
        accountIdentifier = identifier
        needsFollowUpSync = false
        uploadQueue.removeAll()
        syncTask?.cancel()
        syncTask = nil
        uploadTask?.cancel()
        uploadTask = nil
        deletionTask?.cancel()
        deletionTask = nil
        batchTask?.cancel()
        batchTask = nil
        syncGeneration &+= 1
        uploadGeneration &+= 1
        deletionGeneration &+= 1
        batchGeneration &+= 1
        state = ConnectionHistoryState(automaticUploadEnabled: preservedAutomaticUpload)
        guard identifier?.isEmpty == false else { return }
        refreshSessions()
    }

    /// 指定セッションのローカルRawログ除去確認を準備します。
    ///
    /// 責務: 1件のセッションIDをiCloud保管証跡付きの端末容量解放確認状態へ変換します。
    /// - Parameter sessionID: 除去候補の接続セッションID。
    private func prepareRawRemoval(sessionID: ConnectionSessionID) {
        guard !state.isBatchOperationRunning,
              let releaseRawCache,
              let session = state.sessions.first(where: { $0.id == sessionID }) else { return }
        let decision = releaseRawCache.decision(for: session)
        guard decision != .unavailable else { return }
        state.rawRemovalFailureKey = nil
        state.rawRemovalPrompt = ConnectionSessionRawRemovalPrompt(
            sessionID: sessionID,
            decision: decision,
            recordCount: session.rawLogSummary.recordCount,
            byteCount: session.rawLogSummary.byteCount
        )
    }

    /// ユーザー確認済みのRawログを現在端末から除去します。
    ///
    /// 責務: 現在の除去確認状態をローカルRawログ削除と履歴再読込または専用エラー通知へ変換します。
    private func confirmRawRemoval() {
        guard !state.isBatchOperationRunning,
              let prompt = state.rawRemovalPrompt,
              let session = state.sessions.first(where: { $0.id == prompt.sessionID }),
              let releaseRawCache else { return }
        do {
            try releaseRawCache.execute(session: session)
            state.rawRemovalPrompt = nil
            state.rawRemovalFailureKey = nil
            loadSessions()
        } catch {
            state.rawRemovalPrompt = nil
            state.rawRemovalFailureKey = "history.error.local_removal"
        }
    }

    /// 現在アカウントの接続履歴と未送信位置軌跡一覧を保存先から読み込みます。
    ///
    /// 責務: 現在の1件のアカウントスコープへ接続履歴と位置軌跡送信待ち照会結果を反映します。
    func loadSessions() {
        guard let accountIdentifier else { return }
        state.phase = .loading
        do {
            state.sessions = try repository.sessions(for: accountIdentifier)
            state.pendingLocationTrackSessionIDs = try loadPendingLocationTrackSessionIDs?(accountIdentifier) ?? []
            state.batchSelection.reconcile(validSessionIDs: Set(state.closedSessions.map(\.id)))
            state.phase = .loaded
            state.failureKey = nil
        } catch {
            state.phase = .failed
            state.failureKey = "history.error.storage"
        }
    }

    /// 遅延計算された走行KPIを現在アカウントの一覧状態へ非破壊に部分反映します。
    ///
    /// 責務: `state.phase` を `.loading` に遷移させず、該当セッションの `drivingKPI` だけを非破壊マージで更新します。
    /// - Parameter updatedSession: 集計済みの `drivingKPI` を持つ最新セッション。
    private func applyUpdatedDrivingKPI(_ updatedSession: ConnectionSession) {
        guard let accountIdentifier,
              updatedSession.accountIdentifier == accountIdentifier,
              let updatedKPI = updatedSession.drivingKPI,
              let index = state.sessions.firstIndex(where: { $0.id == updatedSession.id }) else {
            return
        }
        let merged = ConnectionSessionMetadataReconciliationPolicy.reconcileDrivingKPI(
            existing: state.sessions[index].drivingKPI,
            transferred: updatedKPI
        )
        if state.sessions[index].drivingKPI != merged {
            state.sessions[index].drivingKPI = merged
        }
    }

    /// 終了後に算出されたローカル取得負荷要約を現在アカウントの一覧状態へ非破壊に部分反映します。
    ///
    /// 責務: `state.phase` を `.loading` に遷移させず、該当セッションの `acquisitionLoadSummary` だけを更新します。
    /// - Parameter updatedSession: 集計済みの `acquisitionLoadSummary` を持つ最新セッション。
    private func applyUpdatedAcquisitionLoadSummary(_ updatedSession: ConnectionSession) {
        guard let accountIdentifier,
              updatedSession.accountIdentifier == accountIdentifier,
              let updatedSummary = updatedSession.acquisitionLoadSummary,
              let index = state.sessions.firstIndex(where: { $0.id == updatedSession.id }) else {
            return
        }
        if state.sessions[index].acquisitionLoadSummary != updatedSummary {
            state.sessions[index].acquisitionLoadSummary = updatedSummary
        }
    }
}
