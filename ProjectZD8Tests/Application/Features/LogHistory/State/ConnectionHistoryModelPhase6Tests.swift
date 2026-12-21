import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ConnectionHistoryModel` の自動退避失敗分離・Raw 削除エラー・追従同期・軌跡単独送信・他端末削除抑止を検証します。
@MainActor
final class ConnectionHistoryModelPhase6Tests: XCTestCase {
    private enum TestFailure: Error, Equatable {
        case evictionFailed
        case removalFailed
        case trackUploadFailed
    }

    private let account = "account"

    /// `refreshSessions()` は開始時に `rawEvictionFailureKey` をクリアし、同期後の自動退避失敗を同期失敗から分離します。
    ///
    /// 責務: 退避失敗でも `syncPhase == .synchronized`、再読込実行、`rawEvictionFailureKey` 設定となり、再更新・dismiss・アカウント切替で消えることを確認します。
    func testRefreshClearsAndIsolatesEvictionFailureAndDismissOrAccountSwitchClearsKey() async {
        let stale = makeEvictableSession(daysAgo: 5)
        let storage = ConnectionHistoryModelPhase6StorageFake(sessions: [stale])
        storage.removeLocalError = TestFailure.evictionFailed
        let transfer = ConnectionHistoryModelPhase6TransferFake()
        let model = makeModel(storage: storage, transfer: transfer)

        model.send(.accountIdentifierChanged(account))
        await waitUntilSyncFinished(model)

        XCTAssertEqual(model.state.syncPhase, .synchronized)
        XCTAssertEqual(model.state.rawEvictionFailureKey, "history.error.raw_eviction")
        XCTAssertGreaterThanOrEqual(storage.loadCallCount, 2)

        storage.removeLocalError = nil
        model.send(.refreshRequested)
        XCTAssertNil(model.state.rawEvictionFailureKey)
        await waitUntilSyncFinished(model)
        XCTAssertNil(model.state.rawEvictionFailureKey)
        XCTAssertEqual(storage.removedLocalSessionIDs, [stale.id])

        model.state.rawEvictionFailureKey = "history.error.raw_eviction"
        model.send(.rawEvictionFailureDismissed)
        XCTAssertNil(model.state.rawEvictionFailureKey)

        model.state.rawEvictionFailureKey = "history.error.raw_eviction"
        model.send(.accountIdentifierChanged(nil))
        XCTAssertNil(model.state.rawEvictionFailureKey)
    }

    /// 自動退避が `CancellationError` を投げた場合は `syncPhase == .idle` となり退避エラーキーを残しません。
    ///
    /// 責務: 退避中のキャンセル伝播が誤ってエラー扱いにならないことを確認します。
    func testRefreshPropagatesCancellationFromEvictStaleRawLogs() async {
        let stale = makeEvictableSession(daysAgo: 5)
        let storage = ConnectionHistoryModelPhase6StorageFake(sessions: [stale])
        storage.removeLocalError = CancellationError()
        let model = makeModel(storage: storage, transfer: ConnectionHistoryModelPhase6TransferFake())

        model.send(.accountIdentifierChanged(account))
        await LocationRecordingBoundedWaiter.waitUntil("同期キャンセル反映") {
            model.syncTask == nil && model.state.syncPhase == .idle
        }

        XCTAssertNil(model.state.rawEvictionFailureKey)
    }

    /// `confirmRawRemoval()` 失敗で `rawRemovalFailureKey` が設定され、成功・再準備・dismiss・同期失敗消去が正しく動作します。
    ///
    /// 責務: Raw 削除失敗表示と各クリア経路を確認します。
    func testConfirmRawRemovalFailureAndClearLifecycle() {
        let session = makeEvictableSession(daysAgo: 1)
        let storage = ConnectionHistoryModelPhase6StorageFake(sessions: [session])
        storage.removeLocalError = TestFailure.removalFailed
        let model = ConnectionHistoryModel(
            repository: storage,
            releaseRawCache: ReleaseConnectionSessionRawCacheUseCase(repository: storage)
        )
        model.send(.accountIdentifierChanged(account))

        model.send(.localRawRemovalRequested(session.id))
        model.send(.localRawRemovalConfirmed)
        XCTAssertNil(model.state.rawRemovalPrompt)
        XCTAssertEqual(model.state.rawRemovalFailureKey, "history.error.local_removal")

        model.send(.rawRemovalFailureDismissed)
        XCTAssertNil(model.state.rawRemovalFailureKey)

        model.send(.localRawRemovalRequested(session.id))
        model.send(.localRawRemovalConfirmed)
        XCTAssertEqual(model.state.rawRemovalFailureKey, "history.error.local_removal")

        storage.removeLocalError = nil
        model.send(.localRawRemovalRequested(session.id))
        XCTAssertNil(model.state.rawRemovalFailureKey)
        model.send(.localRawRemovalConfirmed)
        XCTAssertNil(model.state.rawRemovalFailureKey)
        XCTAssertEqual(model.state.sessions.first?.rawLogSummary.localState, .removed)

        model.state.syncPhase = .failed
        model.send(.syncFailureDismissed)
        XCTAssertEqual(model.state.syncPhase, .idle)
    }

    /// 同期実行中に `.refreshRequested` が届いた場合は、完了直後に追従同期が自動実行されます。
    ///
    /// 責務: `needsFollowUpSync` により後付け変更の即時同期が取りこぼされないことを確認します。
    func testInFlightRefreshSchedulesFollowUpSyncUponCompletion() async {
        let storage = ConnectionHistoryModelPhase6StorageFake(sessions: [])
        let transfer = ConnectionHistoryModelPhase6TransferFake()
        transfer.pauseDeletedQueryUpToCallCount = 1
        let model = makeModel(storage: storage, transfer: transfer)

        model.send(.accountIdentifierChanged(account))
        await transfer.waitForDeletedQueryPause()

        model.send(.refreshRequested)
        transfer.resumeDeletedQuery()

        await LocationRecordingBoundedWaiter.waitUntil("追従同期完了") {
            transfer.deletedQueryCallCount >= 2 && model.state.syncPhase == .synchronized
        }
        XCTAssertEqual(transfer.deletedQueryCallCount, 2)
    }

    /// Raw `.uploaded` 済または `.removed` 済で軌跡未送信のセッションは、Raw 送信を飛ばして軌跡送信だけを実行・再試行します。
    ///
    /// 責務: Raw 完了後・ローカル除去後の `LocationTrack` 単独送信と失敗からの再試行成功を確認します。
    func testStartUploadSkipsRawAndUploadsOrRetriesLocationTrackOnly() async {
        let uploadedRaw = makeEvictableSession(daysAgo: 1, localState: .available, cloudState: .uploaded)
        let removedRaw = makeEvictableSession(daysAgo: 1, localState: .removed, cloudState: .uploaded)
        let storage = ConnectionHistoryModelPhase6StorageFake(sessions: [uploadedRaw, removedRaw])
        let transfer = ConnectionHistoryModelPhase6TransferFake()
        var pendingTrackIDs: Set<ConnectionSessionID> = [uploadedRaw.id, removedRaw.id]
        var trackAttempts: [ConnectionSessionID] = []
        var shouldFailFirstAttempt = true

        let model = ConnectionHistoryModel(
            repository: storage,
            synchronizeSessions: makeSyncUseCase(storage: storage, transfer: transfer),
            uploadLocationTrack: { sessionID, _ in
                trackAttempts.append(sessionID)
                if shouldFailFirstAttempt {
                    shouldFailFirstAttempt = false
                    throw TestFailure.trackUploadFailed
                }
                pendingTrackIDs.remove(sessionID)
            },
            loadPendingLocationTrackSessionIDs: { _ in pendingTrackIDs }
        )
        model.send(.accountIdentifierChanged(account))
        await waitUntilSyncFinished(model)

        model.send(.sessionUploadRequested(uploadedRaw.id))
        await waitUntilUploadFinished(model)
        XCTAssertEqual(model.state.uploadFailureSessionID, uploadedRaw.id)

        model.send(.sessionUploadRequested(uploadedRaw.id))
        await waitUntilUploadFinished(model)
        XCTAssertNil(model.state.uploadFailureSessionID)

        model.send(.sessionUploadRequested(removedRaw.id))
        await waitUntilUploadFinished(model)

        XCTAssertTrue(transfer.uploadedSessionIDs.isEmpty)
        XCTAssertEqual(trackAttempts, [uploadedRaw.id, uploadedRaw.id, removedRaw.id])
        XCTAssertTrue(model.state.pendingLocationTrackSessionIDs.isEmpty)
    }

    /// 手動アップロード中の `.remotelyDeleted` または再読込後の一覧消失時は `uploadFailureSessionID` を残しません。
    ///
    /// 責務: 存在しないセッションへの汎用再試行アラートが残らないことを確認します。
    func testManualUploadClearsOrSuppressesFailureAlertWhenDeletedOrMissing() async {
        let remotelyDeleted = makeEvictableSession(daysAgo: 1, localState: .available, cloudState: .pending)
        let missingAfterFailure = makeEvictableSession(daysAgo: 1, localState: .available, cloudState: .uploaded)
        let storage = ConnectionHistoryModelPhase6StorageFake(sessions: [remotelyDeleted, missingAfterFailure])
        let transfer = ConnectionHistoryModelPhase6TransferFake()

        let model = ConnectionHistoryModel(
            repository: storage,
            synchronizeSessions: makeSyncUseCase(storage: storage, transfer: transfer),
            uploadLocationTrack: { sessionID, account in
                try storage.deleteSession(sessionID, for: account)
                throw TestFailure.trackUploadFailed
            },
            loadPendingLocationTrackSessionIDs: { _ in [missingAfterFailure.id] }
        )
        model.send(.accountIdentifierChanged(account))
        await waitUntilSyncFinished(model)

        transfer.deletedIDs = [remotelyDeleted.id]
        model.send(.sessionUploadRequested(remotelyDeleted.id))
        await waitUntilUploadFinished(model)
        XCTAssertNil(model.state.uploadFailureSessionID)
        XCTAssertFalse(model.state.sessions.contains { $0.id == remotelyDeleted.id })

        model.send(.sessionUploadRequested(missingAfterFailure.id))
        await waitUntilUploadFinished(model)
        XCTAssertNil(model.state.uploadFailureSessionID)
        XCTAssertFalse(model.state.sessions.contains { $0.id == missingAfterFailure.id })
    }

    /// 検証用の `ConnectionHistoryModel` を組み立てます。
    ///
    /// 責務: 同期と3日自動退避ユースケースを接続したモデルを返します。
    private func makeModel(
        storage: ConnectionHistoryModelPhase6StorageFake,
        transfer: ConnectionHistoryModelPhase6TransferFake
    ) -> ConnectionHistoryModel {
        let eviction = EvictStaleConnectionSessionRawLogsUseCase(
            sessionRepository: storage,
            rawLogRepository: storage,
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )
        return ConnectionHistoryModel(
            repository: storage,
            synchronizeSessions: makeSyncUseCase(storage: storage, transfer: transfer),
            evictStaleRawLogs: eviction
        )
    }

    /// 同期ユースケースを生成します。
    ///
    /// 責務: Storage Fake と Transfer Fake から同期ユースケースを構築します。
    private func makeSyncUseCase(
        storage: ConnectionHistoryModelPhase6StorageFake,
        transfer: ConnectionHistoryModelPhase6TransferFake
    ) -> SynchronizeConnectionSessionsUseCase {
        SynchronizeConnectionSessionsUseCase(
            sessionRepository: storage,
            rawLogRepository: storage,
            sessionErasureRepository: storage,
            transferRepository: transfer,
            role: .iPhone
        )
    }

    /// 退避・アップロード判定対象となる終了済みセッションを生成します。
    ///
    /// 責務: 基準時刻から指定日数前に終了したセッションを返します。
    private func makeEvictableSession(
        daysAgo: Int,
        localState: ConnectionSessionLocalRawState = .available,
        cloudState: ConnectionSessionCloudSyncState = .uploaded
    ) -> ConnectionSession {
        let ended = Date(timeIntervalSince1970: 1_800_000_000 - TimeInterval(daysAgo * 24 * 60 * 60))
        var session = ConnectionSession(accountIdentifier: account, startedAt: ended.addingTimeInterval(-60))
        session.endedAt = ended
        session.endReason = .userDisconnected
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 3,
            byteCount: 256,
            localState: localState,
            cloudState: cloudState,
            manifestDigest: cloudState == .uploaded ? "digest-1" : nil,
            macImportReceipt: nil
        )
        return session
    }

    /// 同期完了（`.synchronized` かつ `syncTask == nil`）まで待機します。
    ///
    /// 責務: 非同期同期タスクの完了を決定的に待ちます。
    private func waitUntilSyncFinished(_ model: ConnectionHistoryModel) async {
        await LocationRecordingBoundedWaiter.waitUntil("同期完了") {
            model.syncTask == nil && model.state.syncPhase == .synchronized
        }
    }

    /// 単一アップロード完了（`uploadTask == nil`）まで待機します。
    ///
    /// 責務: 非同期アップロードタスクの完了を決定的に待ちます。
    private func waitUntilUploadFinished(_ model: ConnectionHistoryModel) async {
        await LocationRecordingBoundedWaiter.waitUntil("アップロード完了") {
            model.uploadTask == nil && model.state.uploadingSessionID == nil
        }
    }
}
