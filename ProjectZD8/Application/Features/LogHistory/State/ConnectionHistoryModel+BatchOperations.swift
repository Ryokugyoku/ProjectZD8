import Foundation
import ZD8Domain

extension ConnectionHistoryModel {
    /// 一括実行開始前に待機対象となる先行非同期タスクの組です。
    private struct PrecedingBatchTasks {
        let syncTask: Task<Void, Never>?
        let uploadTask: Task<Void, Never>?
        let deletionTask: Task<Void, Never>?
    }

    /// 複数選択および一括操作領域のアクションを振り分けます。
    ///
    /// 責務: 選択状態更新系と一括操作実行系のアクションを対応ハンドラへ委譲します。
    /// - Parameter action: 複数選択・一括操作に関する操作。
    func handleBatchAction(_ action: ConnectionHistoryAction) {
        switch action {
        case .batchSelectionEntered, .batchSelectionExited, .batchSelectionToggled,
             .batchSelectionReplaced, .batchSelectAllRequested, .batchDeselectAllRequested,
             .batchSelectionReconciled:
            handleBatchSelectionAction(action)
        case .batchOperationRequested, .batchOperationConfirmed,
             .batchOperationCancelled, .batchExecutionCancelled, .batchResultDismissed:
            handleBatchExecutionAction(action)
        default:
            break
        }
    }

    /// 複数選択モードおよび選択集合に関する操作を処理します。
    ///
    /// 責務: 一括処理実行中の変更をガードしつつ、記録中セッションを除外して選択状態を更新します。
    /// - Parameter action: 複数選択領域の操作。
    private func handleBatchSelectionAction(_ action: ConnectionHistoryAction) {
        guard !state.isBatchOperationRunning else { return }
        switch action {
        case .batchSelectionEntered:
            state.batchSelection.enterSelectionMode()
        case .batchSelectionExited:
            state.batchSelection.exitSelectionMode()
        case let .batchSelectionToggled(sessionID):
            guard isSelectableClosedSession(sessionID) else { return }
            state.batchSelection.toggle(sessionID)
        case let .batchSelectionReplaced(ids, anchor):
            replaceBatchSelection(ids, anchor: anchor)
        case let .batchSelectAllRequested(visibleSessionIDs):
            selectAllBatchSessions(visibleSessionIDs)
        case .batchDeselectAllRequested:
            state.batchSelection.deselectAll()
        case let .batchSelectionReconciled(validSessionIDs):
            let closedIDs = Set(state.closedSessions.map(\.id))
            state.batchSelection.reconcile(validSessionIDs: validSessionIDs.intersection(closedIDs))
        default:
            break
        }
    }

    /// 範囲選択などにより指定されたID集合で現在の選択状態を置換します。
    ///
    /// 責務: 終了済みセッションのみを許容して選択集合とアンカーを更新します。
    /// - Parameters:
    ///   - ids: 新たに選択状態とするセッションID集合。
    ///   - anchor: 範囲選択の起点セッションID。
    private func replaceBatchSelection(
        _ ids: Set<ConnectionSessionID>,
        anchor: ConnectionSessionID?
    ) {
        let validIDs = Set(state.closedSessions.map(\.id))
        let filteredIDs = ids.intersection(validIDs)
        let validAnchor = anchor.flatMap { filteredIDs.contains($0) ? $0 : nil }
        state.batchSelection.replaceSelection(filteredIDs, anchor: validAnchor)
    }

    /// 表示中一覧のセッションIDから終了済みセッションのみを選択状態へ設定します。
    ///
    /// 責務: 未終了セッションを除外して全選択を実行します。
    /// - Parameter visibleSessionIDs: 現在画面に表示されているセッションID配列。
    private func selectAllBatchSessions(_ visibleSessionIDs: [ConnectionSessionID]) {
        let validIDs = Set(state.closedSessions.map(\.id))
        state.batchSelection.selectAll(visibleSessionIDs: visibleSessionIDs.filter { validIDs.contains($0) })
    }

    /// 一括操作の確認・実行・キャンセル・結果消去アクションを処理します。
    ///
    /// 責務: 選択中セッションに対する一括確認準備、実行開始、キャンセル要求、バナー消去を振り分けます。
    /// - Parameter action: 一括操作領域の操作。
    private func handleBatchExecutionAction(_ action: ConnectionHistoryAction) {
        switch action {
        case let .batchOperationRequested(kind):
            requestBatchOperation(kind)
        case .batchOperationConfirmed:
            confirmBatchOperation()
        case .batchOperationCancelled:
            state.batchOperation.confirmationPrompt = nil
        case .batchExecutionCancelled:
            guard state.isBatchOperationRunning else { return }
            batchTask?.cancel()
        case .batchResultDismissed:
            state.batchOperation.dismissResult()
        default:
            break
        }
    }

    /// 指定セッションIDが選択可能な終了済みセッションであるかを判定します。
    ///
    /// 責務: 記録中または終了日時未確定のセッションが選択状態へ混入するのを防ぎます。
    /// - Parameter sessionID: 判定するセッションID。
    /// - Returns: 選択可能な終了済みセッションであれば `true`。
    private func isSelectableClosedSession(_ sessionID: ConnectionSessionID) -> Bool {
        guard let session = state.sessions.first(where: { $0.id == sessionID }) else {
            return false
        }
        return session.status != .connected && session.endedAt != nil
    }

    /// 指定種別の一括操作について確認プロンプト準備または即時キュー投入を行います。
    ///
    /// 責務: 実行可否と対象内訳を算出し、アップロードは待機キューへ即追加、他操作は確認プロンプトを設定します。
    /// - Parameter kind: 要求された一括操作の種類。
    private func requestBatchOperation(_ kind: ConnectionHistoryBatchOperationKind) {
        guard !state.isBatchOperationRunning, state.deletingSessionID == nil else { return }
        let selected = state.batchSelection.selectedSessions(in: state.closedSessions)
        let availability = ConnectionHistoryBatchActionAvailability(
            selectedSessions: selected,
            pendingLocationTrackSessionIDs: state.pendingLocationTrackSessionIDs,
            isBatchRunning: false
        )
        if kind == .upload {
            requestBatchUpload(availability: availability)
            return
        }
        prepareBatchConfirmationPrompt(kind: kind, availability: availability)
    }

    /// 選択済みセッションのうちアップロード対象を待機キューへ一括投入します。
    ///
    /// 責務: 送信依存と対象の存在を確認し、待機キューへの投入を実行します。
    /// - Parameter availability: 選択済みセッションの一括操作可否集計。
    private func requestBatchUpload(availability: ConnectionHistoryBatchActionAvailability) {
        guard accountIdentifier != nil,
              synchronizeSessions != nil || uploadLocationTrack != nil,
              availability.canUpload else { return }
        enqueueBatchUploads(availability.uploadableSessions)
    }

    /// 確認ダイアログが必要な一括操作（削除・容量解放・停止確認）のプロンプトを設定します。
    ///
    /// 責務: 操作種別に応じた依存確認と可否判定を行い、確認プロンプトを生成します。
    /// - Parameters:
    ///   - kind: 確認対象の一括操作種別。
    ///   - availability: 選択済みセッションの一括操作可否集計。
    private func prepareBatchConfirmationPrompt(
        kind: ConnectionHistoryBatchOperationKind,
        availability: ConnectionHistoryBatchActionAvailability
    ) {
        switch kind {
        case .delete where deleteSessionEverywhere != nil && availability.canDelete:
            state.batchOperation.confirmationPrompt = .delete(
                sessions: availability.deletableSessions,
                totalRecordCount: availability.totalDeletionRecordCount,
                totalByteCount: availability.totalDeletionByteCount
            )
        case .releaseRawCache where releaseRawCache != nil && availability.canReleaseRawCache:
            state.batchOperation.confirmationPrompt = .releaseRawCache(
                sessions: availability.releasableRawSessions,
                safeCount: availability.safeCount,
                warningCount: availability.warningCount,
                totalRecordCount: availability.totalRawRemovalRecordCount,
                totalByteCount: availability.totalRawRemovalByteCount
            )
        case .reviewStop where reviewInterruptedSession != nil && availability.canReviewStop:
            state.batchOperation.confirmationPrompt = .reviewStop(
                sessions: availability.stopReviewableSessions
            )
        default:
            break
        }
    }

    /// 選択済みアップロード対象をFIFO待機キューへ順次追加し、先頭未開始ならアップロードを起動します。
    ///
    /// 責務: 既存アップロードキューへ重複排除で投入し、完了サマリー設定・選択解除・次キュー起動を1回だけ行います。
    /// - Parameter sessions: 送信対象として抽出されたセッション一覧。
    private func enqueueBatchUploads(_ sessions: [ConnectionSession]) {
        let summary = executeBatchOperation.enqueueUploads(
            sessions: sessions,
            into: &uploadQueue,
            currentlyUploadingID: state.uploadingSessionID,
            pendingLocationTrackSessionIDs: state.pendingLocationTrackSessionIDs
        )
        state.batchOperation.finish(with: summary)
        state.batchSelection.exitSelectionMode()
        startNextQueuedUploadIfNeeded()
    }

    /// 確認済みプロンプトに基づく一括処理タスクを起動します。
    ///
    /// 責務: 削除時は先行タスク停止と待機キュー除外を行った上で、一括実行ユースケースの進捗・完了を現在世代へ結び付けます。
    private func confirmBatchOperation() {
        guard !state.isBatchOperationRunning,
              state.deletingSessionID == nil,
              let prompt = state.batchOperation.confirmationPrompt else { return }
        let operation = makeBatchOperation(from: prompt)
        let preceding = preparePrecedingTasksForBatch(kind: operation.kind, sessions: operation.sessions)
        batchGeneration &+= 1
        let generation = batchGeneration
        let expectedAccount = accountIdentifier
        let useCase = executeBatchOperation
        state.batchOperation.begin(kind: operation.kind, totalCount: operation.sessions.count)
        batchTask = Task { [weak self] in
            await preceding.syncTask?.value
            await preceding.uploadTask?.value
            await preceding.deletionTask?.value
            if Task.isCancelled {
                let cancelledSummary = ConnectionHistoryBatchResultSummary(
                    kind: operation.kind,
                    totalCount: operation.sessions.count,
                    succeededCount: 0,
                    failedCount: 0,
                    failedSessionIDs: [],
                    wasCancelled: true,
                    failureReasons: []
                )
                self?.finishBatchOperation(
                    generation: generation,
                    accountIdentifier: expectedAccount,
                    summary: cancelledSummary
                )
                return
            }
            let summary = await useCase.execute(operation) { [weak self] completed, total in
                guard let self,
                      self.batchGeneration == generation,
                      self.accountIdentifier == expectedAccount else { return }
                self.state.batchOperation.updateProgress(completedCount: completed, totalCount: total)
            }
            self?.finishBatchOperation(
                generation: generation,
                accountIdentifier: expectedAccount,
                summary: summary
            )
        }
    }

    /// 確認プロンプトから実行用の一括操作値へ変換します。
    ///
    /// 責務: 確認ダイアログ表示用のプロンプト種別をユースケース入力へ写像します。
    /// - Parameter prompt: 確認済みのバッチ操作プロンプト。
    /// - Returns: ユースケースが実行する操作値。
    private func makeBatchOperation(
        from prompt: ConnectionHistoryBatchConfirmationPrompt
    ) -> ExecuteConnectionSessionBatchOperationUseCase.Operation {
        switch prompt {
        case let .delete(sessions, _, _):
            .delete(sessions)
        case let .releaseRawCache(sessions, _, _, _, _):
            .releaseRawCache(sessions)
        case let .reviewStop(sessions):
            .reviewStop(sessions)
        }
    }

    /// 一括削除開始前にアップロードキュー除外と先行sync/upload/deletionタスク停止を行います。
    ///
    /// 責務: 削除操作と競合する先行非同期処理の完了待ちハンドルを返し、削除対象が後からアップロードされるのを防ぎます。
    /// - Parameters:
    ///   - kind: 開始する一括操作種別。
    ///   - sessions: 操作対象の接続セッション一覧。
    /// - Returns: バッチループ開始前に待機すべき先行タスク参照。
    private func preparePrecedingTasksForBatch(
        kind: ConnectionHistoryBatchOperationKind,
        sessions: [ConnectionSession]
    ) -> PrecedingBatchTasks {
        guard kind == .delete else {
            return PrecedingBatchTasks(syncTask: nil, uploadTask: nil, deletionTask: nil)
        }
        for session in sessions {
            uploadQueue.remove(session.id)
            if state.uploadFailureSessionID == session.id {
                state.uploadFailureSessionID = nil
            }
        }
        let precedingSync = syncTask
        let precedingUpload = uploadTask
        let precedingDeletion = deletionTask
        needsFollowUpSync = false
        syncTask?.cancel()
        syncTask = nil
        uploadTask?.cancel()
        uploadTask = nil
        deletionTask?.cancel()
        deletionTask = nil
        syncGeneration &+= 1
        uploadGeneration &+= 1
        deletionGeneration &+= 1
        state.syncPhase = .idle
        state.uploadingSessionID = nil
        state.uploadProgress = nil
        return PrecedingBatchTasks(
            syncTask: precedingSync,
            uploadTask: precedingUpload,
            deletionTask: precedingDeletion
        )
    }

    /// 一括操作完了時の結果反映、1回だけの再読込・追従同期、および待機キュー再開を行います。
    ///
    /// 責務: 世代・アカウント一致を確認した上でUIロックを解除し、部分失敗サマリー表示・選択整理・再読込・キュー消化を実行します。
    /// - Parameters:
    ///   - generation: バッチ開始時の世代番号。
    ///   - accountIdentifier: バッチ開始時のアカウント識別子。
    ///   - summary: 集約された一括操作結果サマリー。
    private func finishBatchOperation(
        generation: UInt,
        accountIdentifier: String?,
        summary: ConnectionHistoryBatchResultSummary
    ) {
        guard batchGeneration == generation, self.accountIdentifier == accountIdentifier else { return }
        batchTask = nil
        state.batchOperation.finish(with: summary)
        let shouldFollowUpSync = needsFollowUpSync || (summary.kind == .reviewStop && summary.succeededCount > 0)
        needsFollowUpSync = false
        if shouldFollowUpSync {
            refreshSessions()
        } else {
            loadSessions()
        }
        updateSelectionAfterBatchOperation(summary: summary)
        startNextQueuedUploadIfNeeded()
    }

    /// 一括操作終了後の成否に応じて複数選択状態を整理します。
    ///
    /// 責務: 全件成功時は選択モードを終了し、部分失敗時は生存する失敗セッションのみ残し、キャンセル時は現存セッションと整合します。
    /// - Parameter summary: 完了した一括操作の結果サマリー。
    private func updateSelectionAfterBatchOperation(summary: ConnectionHistoryBatchResultSummary) {
        if summary.isFullySucceeded {
            state.batchSelection.exitSelectionMode()
            return
        }
        let closedIDs = Set(state.closedSessions.map(\.id))
        if summary.hasFailures && !summary.wasCancelled {
            let validFailedIDs = Set(summary.failedSessionIDs).intersection(closedIDs)
            state.batchSelection.replaceSelection(validFailedIDs)
        } else {
            state.batchSelection.reconcile(validSessionIDs: closedIDs)
        }
    }
}
