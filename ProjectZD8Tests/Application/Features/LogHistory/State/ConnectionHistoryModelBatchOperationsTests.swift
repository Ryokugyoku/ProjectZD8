import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ConnectionHistoryModel` の複数選択一括操作、同期割込みガード、短時間フィルタ連携、および世代・キャンセル制御を検証します。
@MainActor
final class ConnectionHistoryModelBatchOperationsTests: XCTestCase {
    private static let accountA = "account-a"
    private static let accountB = "account-b"

    /// 複数選択モード操作が記録中セッションを除外し、読込時に生存集合と整合することを検証します。
    ///
    /// 責務: `batchSelectionEntered/Toggled/Replaced/SelectAll/DeselectAll/Reconciled/Exited` および `loadSessions()` の選択整合を確認します。
    func testBatchSelectionModeAndActionsExcludeActiveAndReconcileOnLoad() throws {
        let s1 = makeSession(offset: 10, duration: 200)
        let s2 = makeSession(offset: 20, duration: 300)
        let active = makeSession(offset: 30, duration: 0, endReason: nil)
        let storage = ConnectionHistoryQueueTestStorageFake(sessions: [s1, s2, active])
        let model = makeModel(storage: storage, transfer: ConnectionHistoryQueueTransferFake())
        model.send(.accountIdentifierChanged(Self.accountA))

        model.send(.batchSelectionEntered)
        XCTAssertTrue(model.state.batchSelection.isSelectionMode)

        model.send(.batchSelectionToggled(active.id))
        model.send(.batchSelectionToggled(ConnectionSessionID()))
        XCTAssertTrue(model.state.batchSelection.selectedSessionIDs.isEmpty)

        model.send(.batchSelectionToggled(s1.id))
        XCTAssertEqual(model.state.batchSelection.selectedSessionIDs, [s1.id])

        model.send(.batchSelectionReplaced([s1.id, s2.id, active.id], anchor: active.id))
        XCTAssertEqual(model.state.batchSelection.selectedSessionIDs, [s1.id, s2.id])
        XCTAssertNil(model.state.batchSelection.anchorSessionID)

        model.send(.batchSelectionReplaced([s1.id, s2.id], anchor: s2.id))
        XCTAssertEqual(model.state.batchSelection.anchorSessionID, s2.id)

        model.send(.batchDeselectAllRequested)
        XCTAssertTrue(model.state.batchSelection.selectedSessionIDs.isEmpty)
        XCTAssertTrue(model.state.batchSelection.isSelectionMode)

        model.send(.batchSelectAllRequested([s1.id, s2.id, active.id]))
        XCTAssertEqual(model.state.batchSelection.selectedSessionIDs, [s1.id, s2.id])

        model.send(.batchSelectionReconciled([s2.id, active.id]))
        XCTAssertEqual(model.state.batchSelection.selectedSessionIDs, [s2.id])

        try storage.deleteSession(s2.id, for: Self.accountA)
        model.send(.localDataChanged)
        XCTAssertTrue(model.state.batchSelection.selectedSessionIDs.isEmpty)

        model.send(.batchSelectionToggled(s1.id))
        model.send(.batchSelectionExited)
        XCTAssertFalse(model.state.batchSelection.isSelectionMode)
        XCTAssertTrue(model.state.batchSelection.selectedSessionIDs.isEmpty)
    }

    /// 短時間フィルタが距離未取得の長時間セッションを誤非表示にせず、リセット連携および可否算出と連動することを検証します。
    ///
    /// 責務: `shortSessionsFilterChanged`、`hiddenShortSessionCount`、`hasActiveFilters`、`batchActionAvailability`、`.filtersReset` を確認します。
    func testShortSessionFilterPreservesNilDistanceAndResetsWithFiltersReset() {
        let shortTime = makeSession(offset: 10, duration: 90, distance: 2.0)
        let shortDist = makeSession(offset: 20, duration: 300, distance: 0.3)
        let longNilDist = makeSession(offset: 30, duration: 240, distance: nil)
        let longEnough = makeSession(offset: 40, duration: 120, distance: 0.5)
        let storage = ConnectionHistoryQueueTestStorageFake(sessions: [shortTime, shortDist, longNilDist, longEnough])
        let model = makeModel(storage: storage, transfer: ConnectionHistoryQueueTransferFake())
        model.send(.accountIdentifierChanged(Self.accountA))

        let groupID = ConnectionHistoryVehicleGroupID.unassigned
        XCTAssertFalse(model.state.hasActiveFilters)
        XCTAssertEqual(model.state.hiddenShortSessionCount(for: groupID), 0)
        XCTAssertEqual(model.state.filteredSessions(for: groupID).count, 4)

        model.send(.shortSessionsFilterChanged(true))
        XCTAssertTrue(model.state.hasActiveFilters)
        XCTAssertEqual(model.state.hiddenShortSessionCount(for: groupID), 2)
        XCTAssertEqual(Set(model.state.filteredSessions(for: groupID).map(\.id)), [longNilDist.id, longEnough.id])

        model.send(.batchSelectionEntered)
        model.send(.batchSelectAllRequested([shortTime.id, longNilDist.id, longEnough.id]))
        let availability = model.state.batchActionAvailability(for: groupID)
        XCTAssertEqual(Set(availability.deletableSessions.map(\.id)), [longNilDist.id, longEnough.id])

        model.send(.filtersReset)
        XCTAssertFalse(model.state.hidesShortSessions)
        XCTAssertFalse(model.state.hasActiveFilters)
        XCTAssertEqual(model.state.hiddenShortSessionCount(for: groupID), 0)
        XCTAssertEqual(model.state.filteredSessions(for: groupID).count, 4)
    }

    /// 一括削除が先行タスクを停止・キュー除外し、実行中の更新要求と単一操作をガードし、完了後に1回だけ同期再開することを検証します。
    ///
    /// 責務: `isBatchOperationRunning` 割込みガード、取消/確定、先行停止、追従同期、キュー再開、結果バナー消去を確認します。
    func testBatchDeleteCancelsPrecedingTasksGuardsRefreshAndReloadsOnce() async {
        let s1 = makeSession(offset: 10, duration: 200, cloudState: .notUploaded, recordCount: 3, byteCount: 300)
        let s2 = makeSession(offset: 20, duration: 200, cloudState: .notUploaded, recordCount: 5, byteCount: 500)
        let s3 = makeSession(offset: 25, duration: 200, cloudState: .notUploaded, recordCount: 2, byteCount: 200)
        let queued = makeSession(offset: 30, duration: 200, cloudState: .notUploaded)
        let storage = ConnectionHistoryQueueTestStorageFake(sessions: [s1, s2, s3, queued])
        let transfer = ConnectionHistoryQueueTransferFake()
        let model = makeModel(storage: storage, transfer: transfer)
        await activateAndSync(model)

        transfer.pauseOnUploadSessionIDs = [s1.id, s2.id]
        model.send(.sessionUploadRequested(s1.id))
        await transfer.waitUntilUploadPaused(for: s1.id)
        model.send(.sessionUploadRequested(s2.id))
        model.send(.sessionUploadRequested(s3.id))
        model.send(.sessionUploadRequested(queued.id))
        transfer.failPausedUpload(for: s1.id, error: NSError(domain: "BatchDeleteSetup", code: 1))
        await transfer.waitUntilUploadPaused(for: s2.id)
        XCTAssertEqual(model.state.uploadFailureSessionID, s1.id)

        model.send(.batchSelectionEntered)
        model.send(.batchSelectionReplaced([s1.id, s2.id, s3.id], anchor: s1.id))
        model.send(.batchOperationRequested(.delete))
        guard case let .delete(promptSessions, totalRecords, totalBytes) = model.state.batchOperation.confirmationPrompt else {
            return XCTFail("一括削除の確認プロンプトが生成されませんでした")
        }
        XCTAssertEqual(promptSessions.map(\.id), [s3.id, s2.id, s1.id])
        XCTAssertEqual(totalRecords, 10)
        XCTAssertEqual(totalBytes, 1_000)
        model.send(.batchOperationCancelled)
        XCTAssertNil(model.state.batchOperation.confirmationPrompt)

        model.send(.batchOperationRequested(.delete))
        transfer.pauseOnDeleteSessionIDs = [s3.id]
        let queryCountBefore = storage.sessionsQueryCount
        let fetchDeletedBefore = transfer.fetchDeletedCallCount
        model.send(.batchOperationConfirmed)
        await transfer.waitUntilDeletePaused(for: s3.id)

        XCTAssertTrue(model.state.isBatchOperationRunning)
        XCTAssertNil(model.state.uploadFailureSessionID)
        XCTAssertNil(model.state.uploadingSessionID)

        // バッチ実行中は refreshSessions・選択変更・個別操作をすべてガードし、追従同期フラグのみ保持する
        model.send(.refreshRequested)
        model.send(.batchSelectionToggled(queued.id))
        model.send(.sessionDeletionRequested(queued.id))
        model.send(.stopReviewRequested(queued.id))
        model.send(.localRawRemovalRequested(queued.id))
        model.send(.sessionUploadRequested(queued.id))
        XCTAssertEqual(model.state.syncPhase, .idle)
        XCTAssertNil(model.state.sessionDeletionPrompt)
        XCTAssertEqual(model.state.batchSelection.selectedSessionIDs, [s1.id, s2.id, s3.id])

        transfer.resumePausedDelete(for: s3.id)
        await LocationRecordingBoundedWaiter.waitUntil("一括削除完了と追従同期・待機キュー実行が完了") {
            !model.state.isBatchOperationRunning && model.state.syncPhase == .synchronized
                && transfer.uploadedSessionIDs.contains(queued.id) && model.state.uploadingSessionID == nil
        }

        XCTAssertEqual(model.state.sessions.map(\.id), [queued.id])
        XCTAssertFalse(model.state.batchSelection.isSelectionMode)
        XCTAssertEqual(model.state.batchOperation.resultBanner?.tone, .success)
        XCTAssertFalse(transfer.uploadedSessionIDs.contains(s3.id))
        XCTAssertEqual(storage.sessionsQueryCount, queryCountBefore + 8)
        XCTAssertEqual(transfer.fetchDeletedCallCount, fetchDeletedBefore + 2)

        model.send(.batchResultDismissed)
        XCTAssertNil(model.state.batchOperation.resultBanner)
        XCTAssertEqual(model.state.batchOperation.phase, .idle)
    }

    /// 一括削除の部分失敗時にUIがロック解除され、失敗件数バナー表示と生存失敗セッションのみ選択維持および再実行できることを検証します。
    ///
    /// 責務: 部分失敗時の `isBatchOperationRunning == false`、`.warning` バナー、失敗ID保持、バナー表示中の再実行可能性を確認します。
    func testBatchDeletePartialFailureSetsBannerUnlocksUIAndKeepsFailedSelection() async {
        let s1 = makeSession(offset: 10, duration: 200)
        let s2 = makeSession(offset: 20, duration: 200)
        let s3 = makeSession(offset: 30, duration: 200)
        let storage = ConnectionHistoryQueueTestStorageFake(sessions: [s1, s2, s3])
        let transfer = ConnectionHistoryQueueTransferFake()
        let model = makeModel(storage: storage, transfer: transfer)
        await activateAndSync(model)

        transfer.pauseOnDeleteSessionIDs = [s2.id]
        model.send(.batchSelectionEntered)
        model.send(.batchSelectionReplaced([s1.id, s2.id, s3.id], anchor: nil))
        model.send(.batchOperationRequested(.delete))
        model.send(.batchOperationConfirmed)
        await transfer.waitUntilDeletePaused(for: s2.id)

        transfer.failPausedDelete(for: s2.id, error: NSError(domain: "BatchDeleteTest", code: 9))
        await LocationRecordingBoundedWaiter.waitUntil("部分失敗の一括削除が完了する") {
            !model.state.isBatchOperationRunning && model.state.batchOperation.resultSummary != nil
        }

        let summary = model.state.batchOperation.resultSummary
        XCTAssertEqual(summary?.succeededCount, 2)
        XCTAssertEqual(summary?.failedCount, 1)
        XCTAssertEqual(summary?.failedSessionIDs, [s2.id])
        XCTAssertEqual(summary?.failureReasons, ["history.delete.error"])
        XCTAssertEqual(model.state.batchOperation.resultBanner?.tone, .warning)
        XCTAssertEqual(model.state.batchSelection.selectedSessionIDs, [s2.id])
        XCTAssertEqual(model.state.sessions.map(\.id), [s2.id])

        // 部分失敗バナーを残したままでも UI はロックされず、維持された失敗選択で再実行できる
        transfer.pauseOnDeleteSessionIDs = []
        model.send(.batchOperationRequested(.delete))
        XCTAssertEqual(model.state.batchOperation.confirmationPrompt, .delete(sessions: [s2], totalRecordCount: 1, totalByteCount: 100))
        model.send(.batchOperationConfirmed)
        await LocationRecordingBoundedWaiter.waitUntil("維持された失敗セッションの再削除が完了する") {
            !model.state.isBatchOperationRunning && model.state.batchOperation.resultSummary?.succeededCount == 1
        }
        XCTAssertEqual(model.state.batchOperation.resultBanner?.tone, .success)
        XCTAssertTrue(model.state.sessions.isEmpty)
        XCTAssertFalse(model.state.batchSelection.isSelectionMode)
    }

    /// 一括iCloud送信が対象のみ重複排除でFIFOキューへ積み、未送信軌跡も含め順次アップロードすることを検証します。
    ///
    /// 責務: `.batchOperationRequested(.upload)` の即時キュー投入・選択終了・順次送信完了を確認します。
    func testBatchUploadEnqueuesDeduplicatedAndPendingLocationTracks() async {
        let pendingRaw = makeSession(offset: 10, duration: 200, cloudState: .notUploaded)
        let failedRaw = makeSession(offset: 20, duration: 200, cloudState: .failed)
        let pendingTrack = makeSession(offset: 30, duration: 200, cloudState: .uploaded, localState: .removed)
        let uploadedDone = makeSession(offset: 40, duration: 200, cloudState: .uploaded, localState: .removed)
        let storage = ConnectionHistoryQueueTestStorageFake(sessions: [pendingRaw, failedRaw, pendingTrack, uploadedDone])
        let transfer = ConnectionHistoryQueueTransferFake()
        var uploadedTrackIDs: [ConnectionSessionID] = []
        let model = makeModel(
            storage: storage, transfer: transfer,
            pendingTracks: [pendingTrack.id], onUploadTrack: { uploadedTrackIDs.append($0) }
        )
        await activateAndSync(model)

        model.send(.batchSelectionEntered)
        model.send(.batchSelectionReplaced([pendingRaw.id, failedRaw.id, pendingTrack.id, uploadedDone.id], anchor: nil))
        model.send(.batchOperationRequested(.upload))

        XCTAssertNil(model.state.batchOperation.confirmationPrompt)
        XCTAssertFalse(model.state.batchSelection.isSelectionMode)
        XCTAssertEqual(model.state.batchOperation.resultSummary?.kind, .upload)
        XCTAssertEqual(model.state.batchOperation.resultSummary?.totalCount, 3)
        XCTAssertEqual(model.state.batchOperation.resultSummary?.succeededCount, 3)

        await LocationRecordingBoundedWaiter.waitUntil("一括投入された3件が順次アップロード完了する") {
            uploadedTrackIDs.count == 3 && model.state.uploadingSessionID == nil
        }

        XCTAssertEqual(Set(transfer.uploadedSessionIDs), [pendingRaw.id, failedRaw.id])
        XCTAssertEqual(Set(uploadedTrackIDs), [pendingRaw.id, failedRaw.id, pendingTrack.id])
    }

    /// 一括容量解放が `.safe` と `.requiresDataLossWarning` を分離確認し、確定後に1回だけ再読込することを検証します。
    ///
    /// 責務: `releaseRawCache` の確認プロンプト内訳（`.unavailable` 除外）と完了後 1 回再読込（追加同期 0 回）を確認します。
    func testBatchReleaseRawCacheSeparatesSafeAndWarningAndReloadsOnce() async {
        let safe = makeSession(offset: 10, duration: 200, cloudState: .uploaded, recordCount: 4, byteCount: 400)
        let warning = makeSession(offset: 20, duration: 200, cloudState: .notUploaded, recordCount: 6, byteCount: 600)
        let unavailable = makeSession(offset: 30, duration: 200, cloudState: .uploaded, localState: .removed)
        let storage = ConnectionHistoryQueueTestStorageFake(sessions: [safe, warning, unavailable])
        let transfer = ConnectionHistoryQueueTransferFake()
        let model = makeModel(storage: storage, transfer: transfer)
        await activateAndSync(model)

        model.send(.batchSelectionEntered)
        model.send(.batchSelectionReplaced([safe.id, warning.id, unavailable.id], anchor: nil))
        model.send(.batchOperationRequested(.releaseRawCache))

        XCTAssertEqual(
            model.state.batchOperation.confirmationPrompt,
            .releaseRawCache(sessions: [warning, safe], safeCount: 1, warningCount: 1, totalRecordCount: 10, totalByteCount: 1_000)
        )

        let queryCountBefore = storage.sessionsQueryCount
        let fetchDeletedBefore = transfer.fetchDeletedCallCount
        model.send(.batchOperationConfirmed)
        await LocationRecordingBoundedWaiter.waitUntil("一括容量解放が完了する") {
            !model.state.isBatchOperationRunning && model.state.batchOperation.resultSummary != nil
        }

        XCTAssertEqual(model.state.batchOperation.resultSummary?.succeededCount, 2)
        XCTAssertEqual(model.state.batchOperation.resultBanner?.tone, .success)
        XCTAssertFalse(model.state.batchSelection.isSelectionMode)
        XCTAssertTrue(model.state.sessions.allSatisfy { $0.rawLogSummary.localState == .removed })
        XCTAssertEqual(storage.sessionsQueryCount, queryCountBefore + 1)
        XCTAssertEqual(transfer.fetchDeletedCallCount, fetchDeletedBefore)
    }

    /// 一括停止確認が対象セッションのみを正式データ化し、完了後に1回だけCloudKit同期を起動することを検証します。
    ///
    /// 責務: `.reviewStop` の対象フィルタ、確定後の `stopReviewDecision == .userInitiated` 更新および1回限りの同期起動を確認します。
    func testBatchReviewStopSavesAndTriggersRefreshSyncOnce() async {
        let interrupted1 = makeSession(offset: 10, duration: 200, endReason: .connectionLost)
        let interrupted2 = makeSession(offset: 20, duration: 200, endReason: .vehicleNoResponse)
        let normal = makeSession(offset: 30, duration: 200, endReason: .userDisconnected)
        let storage = ConnectionHistoryQueueTestStorageFake(sessions: [interrupted1, interrupted2, normal])
        let transfer = ConnectionHistoryQueueTransferFake()
        let model = makeModel(storage: storage, transfer: transfer)
        await activateAndSync(model)

        model.send(.batchSelectionEntered)
        model.send(.batchSelectionReplaced([interrupted1.id, interrupted2.id, normal.id], anchor: nil))
        model.send(.batchOperationRequested(.reviewStop))

        XCTAssertEqual(model.state.batchOperation.confirmationPrompt, .reviewStop(sessions: [interrupted2, interrupted1]))

        let queryCountBefore = storage.sessionsQueryCount
        let fetchDeletedBefore = transfer.fetchDeletedCallCount
        model.send(.batchOperationConfirmed)
        await LocationRecordingBoundedWaiter.waitUntil("一括停止確認と追従同期が完了する") {
            !model.state.isBatchOperationRunning && model.state.batchOperation.resultSummary != nil && model.state.syncPhase == .synchronized
        }

        XCTAssertEqual(model.state.batchOperation.resultSummary?.succeededCount, 2)
        XCTAssertTrue(model.state.sessions.filter { $0.id != normal.id }.allSatisfy { $0.stopReviewDecision == .userInitiated })
        XCTAssertFalse(model.state.batchSelection.isSelectionMode)
        XCTAssertEqual(transfer.fetchDeletedCallCount, fetchDeletedBefore + 1)
        XCTAssertEqual(storage.sessionsQueryCount, queryCountBefore + 6)
    }

    /// 実行中の `.batchExecutionCancelled` により残件が中断され、UI非ロックかつキャンセルバナー表示となることを検証します。
    ///
    /// 責務: 途中キャンセル時の `wasCancelled == true`、生存セッションとの `reconcile`、キャンセルバナーを確認します。
    func testBatchExecutionCancelledStopsRemainingAndShowsCancelledBanner() async {
        let s1 = makeSession(offset: 10, duration: 200)
        let s2 = makeSession(offset: 20, duration: 200)
        let storage = ConnectionHistoryQueueTestStorageFake(sessions: [s1, s2])
        let transfer = ConnectionHistoryQueueTransferFake()
        let model = makeModel(storage: storage, transfer: transfer)
        await activateAndSync(model)

        transfer.pauseOnDeleteSessionIDs = [s1.id]
        model.send(.batchSelectionEntered)
        model.send(.batchSelectionReplaced([s1.id, s2.id], anchor: nil))
        model.send(.batchOperationRequested(.delete))
        model.send(.batchOperationConfirmed)
        await transfer.waitUntilDeletePaused(for: s1.id)

        model.send(.batchExecutionCancelled)
        await LocationRecordingBoundedWaiter.waitUntil("バッチキャンセルが完了する") {
            !model.state.isBatchOperationRunning && model.state.batchOperation.resultSummary != nil
        }

        let summary = model.state.batchOperation.resultSummary
        XCTAssertEqual(summary?.wasCancelled, true)
        XCTAssertEqual(summary?.succeededCount, 1)
        XCTAssertEqual(model.state.batchOperation.resultBanner?.tone, .warning)
        XCTAssertEqual(model.state.batchOperation.resultBanner?.titleKey, "history.batch.result.cancelled.title")
        XCTAssertEqual(model.state.batchSelection.selectedSessionIDs, [s1.id])
    }

    /// 先行タスク停止待機中のバッチキャンセルでもキャンセルサマリーが確定し、UIがロックしないことを検証します。
    ///
    /// 責務: `confirmBatchOperation()` 内の `Task.isCancelled` 早期分岐を確認します。
    func testBatchCancelledWhileWaitingPrecedingTaskReportsCancelled() async {
        let s1 = makeSession(offset: 10, duration: 200, cloudState: .notUploaded)
        let storage = ConnectionHistoryQueueTestStorageFake(sessions: [s1])
        let transfer = ConnectionHistoryQueueTransferFake()
        let model = makeModel(storage: storage, transfer: transfer)
        await activateAndSync(model)

        transfer.pauseOnUploadSessionIDs = [s1.id]
        model.send(.sessionUploadRequested(s1.id))
        await transfer.waitUntilUploadPaused(for: s1.id)

        model.send(.batchSelectionEntered)
        model.send(.batchSelectionReplaced([s1.id], anchor: nil))
        model.send(.batchOperationRequested(.delete))
        model.send(.batchOperationConfirmed)
        XCTAssertTrue(model.state.isBatchOperationRunning)

        model.send(.batchExecutionCancelled)
        await LocationRecordingBoundedWaiter.waitUntil("先行待機中キャンセルが完了する") {
            !model.state.isBatchOperationRunning && model.state.batchOperation.resultSummary != nil
        }

        XCTAssertEqual(model.state.batchOperation.resultSummary?.wasCancelled, true)
        XCTAssertEqual(model.state.batchOperation.resultSummary?.succeededCount, 0)
        XCTAssertEqual(model.state.sessions.map(\.id), [s1.id])
    }

    /// アカウント切替・サインアウト時に進行中バッチが即停止され、選択・プロンプト・結果が全消去されることを検証します。
    ///
    /// 責務: `activateAccount(_:)` の「停止→消去」順序および `batchGeneration` による旧結果混入防止を確認します。
    func testAccountSwitchCancelsRunningBatchAndClearsAllBatchState() async {
        let s1 = makeSession(offset: 10, duration: 200)
        let sOther = makeSession(account: Self.accountB, offset: 20, duration: 200)
        let storage = ConnectionHistoryQueueTestStorageFake(sessions: [s1, sOther])
        let transfer = ConnectionHistoryQueueTransferFake()
        let model = makeModel(storage: storage, transfer: transfer)
        await activateAndSync(model)

        transfer.pauseOnDeleteSessionIDs = [s1.id]
        model.send(.batchSelectionEntered)
        model.send(.batchSelectionReplaced([s1.id], anchor: nil))
        model.send(.batchOperationRequested(.delete))
        model.send(.batchOperationConfirmed)
        await transfer.waitUntilDeletePaused(for: s1.id)

        model.send(.accountIdentifierChanged(Self.accountB))
        XCTAssertFalse(model.state.isBatchOperationRunning)
        XCTAssertFalse(model.state.batchSelection.isSelectionMode)
        XCTAssertTrue(model.state.batchSelection.selectedSessionIDs.isEmpty)
        XCTAssertNil(model.state.batchOperation.confirmationPrompt)
        XCTAssertNil(model.state.batchOperation.resultSummary)

        await LocationRecordingBoundedWaiter.waitUntil("新アカウントの同期が完了する") { model.state.syncPhase == .synchronized }
        XCTAssertEqual(model.state.sessions.map(\.id), [sOther.id])
        XCTAssertNil(model.state.batchOperation.resultSummary)
    }

    /// テスト対象の `ConnectionHistoryModel` を生成します。
    ///
    /// 責務: 必要に応じた依存の有無を切り替えてモデルを組み立てます。
    private func makeModel(
        storage: ConnectionHistoryQueueTestStorageFake, transfer: ConnectionHistoryQueueTransferFake,
        pendingTracks: Set<ConnectionSessionID> = [], onUploadTrack: (@MainActor (ConnectionSessionID) -> Void)? = nil,
        includeSync: Bool = true, includeDelete: Bool = true, includeRaw: Bool = true, includeReview: Bool = true
    ) -> ConnectionHistoryModel {
        let sync = includeSync ? SynchronizeConnectionSessionsUseCase(
            sessionRepository: storage, rawLogRepository: storage, sessionErasureRepository: storage,
            transferRepository: transfer, role: .iPhone
        ) : nil
        let deleteEverywhere = includeDelete ? DeleteConnectionSessionEverywhereUseCase(
            localRepository: storage, transferRepository: transfer
        ) : nil
        return ConnectionHistoryModel(
            repository: storage, synchronizeSessions: sync,
            releaseRawCache: includeRaw ? ReleaseConnectionSessionRawCacheUseCase(repository: storage) : nil,
            deleteSessionEverywhere: deleteEverywhere,
            reviewInterruptedSession: includeReview ? ReviewInterruptedConnectionSessionUseCase(repository: storage) : nil,
            uploadLocationTrack: onUploadTrack.map { handler in { id, _ in handler(id) } },
            loadPendingLocationTrackSessionIDs: pendingTracks.isEmpty ? nil : { _ in pendingTracks }
        )
    }

    /// テスト用の接続セッションを生成します。
    ///
    /// 責務: 指定条件を満たすセッションを返します。
    private func makeSession(
        account: String = accountA, offset: TimeInterval, duration: TimeInterval,
        distance: Double? = 5.0, endReason: ConnectionSessionEndReason? = .userDisconnected,
        cloudState: ConnectionSessionCloudSyncState = .uploaded, localState: ConnectionSessionLocalRawState = .available,
        recordCount: Int64 = 1, byteCount: Int64 = 100
    ) -> ConnectionSession {
        let start = Date(timeIntervalSince1970: 1_000 + offset)
        var session = ConnectionSession(accountIdentifier: account, startedAt: start)
        if let endReason {
            session.endedAt = start.addingTimeInterval(duration)
            session.endReason = endReason
        }
        if let distance {
            session.startingOdometerKilometers = 100
            session.endingOdometerKilometers = 100 + distance
        }
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: recordCount, byteCount: byteCount, localState: localState, cloudState: cloudState,
            manifestDigest: cloudState == .uploaded ? "digest-\(session.id.rawValue.uuidString)" : nil, macImportReceipt: nil
        )
        return session
    }

    /// 指定アカウントを有効化し初回同期完了まで待機します。
    ///
    /// 責務: 非同期テスト開始前の同期済み前提を揃えます。
    private func activateAndSync(_ model: ConnectionHistoryModel) async {
        model.send(.accountIdentifierChanged(Self.accountA))
        await LocationRecordingBoundedWaiter.waitUntil("初回同期完了") { model.state.syncPhase == .synchronized && model.syncTask == nil }
    }
}
