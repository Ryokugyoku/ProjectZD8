import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ConnectionHistoryModel` のアップロード待機キュー、重複排除、削除除外、および `LogHistoryCloudSynchronizationCoordinator` による排他・キャンセル復帰を検証します。
@MainActor
final class ConnectionHistoryModelUploadQueueAndExclusionTests: XCTestCase {
    /// 複数連続のアップロード要求が重複排除付き FIFO で順次実行され、先行失敗後も後続継続と再試行成功時の失敗消去が行われることを検証します。
    ///
    /// 責務: 複数未終了セッション回復時の黙殺解消、失敗表示保持、およびキュー経由再試行成功時の失敗表示クリアを確認します。
    func testMultipleQueuedUploadsRunSequentiallyInFIFODeduplicatedAndKeepFailureHighlight() async {
        let s1 = makeClosedSession(offset: 10)
        let s2 = makeClosedSession(offset: 20)
        let s3 = makeClosedSession(offset: 30)
        let s4 = makeClosedSession(offset: 40)
        let harness = ConnectionHistoryUploadQueueTestHarness(sessions: [s1, s2, s3, s4])
        harness.transfer.pauseOnUploadSessionIDs = [s1.id, s4.id]
        await harness.activateAccount("account-a")

        harness.model.send(.sessionUploadRequested(s1.id))
        await harness.transfer.waitUntilUploadPaused(for: s1.id)
        harness.model.send(.sessionUploadRequested(s2.id))
        harness.model.send(.sessionUploadRequested(s2.id))
        harness.model.send(.sessionUploadRequested(s3.id))

        harness.transfer.failPausedUpload(for: s1.id, error: NSError(domain: "UploadQueueTest", code: 1))
        await LocationRecordingBoundedWaiter.waitUntil("S2, S3 が順次アップロード完了する") {
            harness.transfer.uploadedSessionIDs == [s1.id, s2.id, s3.id]
                && harness.model.state.uploadingSessionID == nil
        }
        XCTAssertEqual(harness.model.state.uploadFailureSessionID, s1.id)

        harness.model.send(.sessionUploadRequested(s4.id))
        await harness.transfer.waitUntilUploadPaused(for: s4.id)
        harness.transfer.pauseOnUploadSessionIDs.remove(s1.id)
        harness.model.send(.sessionUploadRequested(s1.id))
        harness.transfer.resumePausedUpload(for: s4.id)

        await LocationRecordingBoundedWaiter.waitUntil("キュー経由で S1 再試行が完了する") {
            harness.transfer.uploadedSessionIDs == [s1.id, s2.id, s3.id, s4.id, s1.id]
                && harness.model.state.uploadingSessionID == nil
        }
        XCTAssertNil(harness.model.state.uploadFailureSessionID)
    }

    /// 全端末削除中のアップロード要求が削除完了後に実行され、削除対象セッションの待機キュー除外と失敗表示消去が行われることを検証します。
    ///
    /// 責務: 削除中セッションの拒否、待機キューの削除後実行、待機中セッション削除時の先行キャンセルとキュー除外を確認します。
    func testUploadQueuedDuringDeletionRunsAfterCompletionAndExcludesDeletedSession() async throws {
        let s1 = makeClosedSession(offset: 10)
        let s2 = makeClosedSession(offset: 20)
        let s3 = makeClosedSession(offset: 30)
        let harness = ConnectionHistoryUploadQueueTestHarness(sessions: [s1, s2, s3])
        harness.transfer.pauseOnDeleteSessionIDs = [s2.id, s3.id]
        await harness.activateAccount("account-a")

        harness.model.send(.sessionDeletionRequested(s2.id))
        harness.model.send(.sessionDeletionConfirmed)
        await harness.transfer.waitUntilDeletePaused(for: s2.id)

        harness.model.send(.sessionUploadRequested(s2.id))
        harness.model.send(.sessionUploadRequested(s3.id))
        harness.transfer.resumePausedDelete(for: s2.id)

        await LocationRecordingBoundedWaiter.waitUntil("S2 削除後に S3 がアップロード完了する") {
            harness.transfer.uploadedSessionIDs == [s3.id]
                && harness.model.state.deletingSessionID == nil
                && harness.model.state.uploadingSessionID == nil
        }

        let s4 = makeClosedSession(offset: 40)
        try harness.storage.save(s4)
        harness.model.send(.localDataChanged)
        harness.transfer.pauseOnUploadSessionIDs = [s1.id]
        harness.transfer.pauseOnDeleteSessionIDs = [s4.id]

        harness.model.send(.sessionUploadRequested(s1.id))
        await harness.transfer.waitUntilUploadPaused(for: s1.id)
        harness.model.send(.sessionUploadRequested(s4.id))

        // S4 削除確定により先行アップロード中の S1 がキャンセルされ、S4 はキューから除外されて削除へ進む
        harness.model.send(.sessionDeletionRequested(s4.id))
        harness.model.send(.sessionDeletionConfirmed)
        await harness.transfer.waitUntilDeletePaused(for: s4.id)
        XCTAssertNil(harness.model.state.uploadingSessionID)
        harness.transfer.resumePausedDelete(for: s4.id)

        await LocationRecordingBoundedWaiter.waitUntil("S4 削除完了後にアイドルへ戻る") {
            harness.model.state.deletingSessionID == nil
        }
        await LocationRecordingBoundedWaiter.settle()
        XCTAssertEqual(harness.transfer.uploadedSessionIDs, [s3.id, s1.id])
    }

    /// 失敗表示が付いたセッションを削除確定すると `uploadFailureSessionID` が消去されることを検証します。
    ///
    /// 責務: 削除確定時の失敗ハイライト整合を確認します。
    func testDeletionClearsUploadFailureHighlightForDeletedSession() async {
        let s1 = makeClosedSession(offset: 10)
        let harness = ConnectionHistoryUploadQueueTestHarness(sessions: [s1])
        harness.transfer.pauseOnUploadSessionIDs = [s1.id]
        await harness.activateAccount("account-a")

        harness.model.send(.sessionUploadRequested(s1.id))
        await harness.transfer.waitUntilUploadPaused(for: s1.id)
        harness.transfer.failPausedUpload(for: s1.id, error: NSError(domain: "UploadQueueTest", code: 2))
        await LocationRecordingBoundedWaiter.waitUntil("失敗状態が反映される") {
            harness.model.state.uploadFailureSessionID == s1.id
        }

        harness.model.send(.sessionDeletionRequested(s1.id))
        harness.model.send(.sessionDeletionConfirmed)
        await LocationRecordingBoundedWaiter.waitUntil("削除が完了する") {
            harness.model.state.deletingSessionID == nil && harness.model.state.sessions.isEmpty
        }
        XCTAssertNil(harness.model.state.uploadFailureSessionID)
    }

    /// 自動アップロードが有効から無効へ切り替わった時のみキューを破棄し、手動モード中は維持することを検証します。
    ///
    /// 責務: `automaticUploadChanged(false)` のエッジ検出（`true -> false` のみクリア）を確認します。
    func testAutomaticUploadOffClearsQueueWhileManualModeRetainsQueue() async throws {
        let s1 = makeClosedSession(offset: 10)
        let s2 = makeClosedSession(offset: 20)
        let harness = ConnectionHistoryUploadQueueTestHarness(sessions: [s1, s2])
        harness.transfer.pauseOnUploadSessionIDs = [s1.id]
        await harness.activateAccount("account-a")

        harness.model.send(.automaticUploadChanged(true))
        harness.model.send(.sessionUploadRequested(s1.id))
        await harness.transfer.waitUntilUploadPaused(for: s1.id)
        harness.model.send(.sessionUploadRequested(s2.id))

        harness.model.send(.automaticUploadChanged(false))
        harness.transfer.resumePausedUpload(for: s1.id)
        await LocationRecordingBoundedWaiter.waitUntil("S1 完了後にアイドルになる") {
            harness.model.state.uploadingSessionID == nil
        }
        await LocationRecordingBoundedWaiter.settle()
        XCTAssertEqual(harness.transfer.uploadedSessionIDs, [s1.id])

        let s3 = makeClosedSession(offset: 30)
        try harness.storage.save(s3)
        harness.model.send(.localDataChanged)
        harness.transfer.pauseOnUploadSessionIDs = [s2.id]

        harness.model.send(.sessionUploadRequested(s2.id))
        await harness.transfer.waitUntilUploadPaused(for: s2.id)
        harness.model.send(.sessionUploadRequested(s3.id))
        harness.model.send(.automaticUploadChanged(false))
        harness.transfer.resumePausedUpload(for: s2.id)

        await LocationRecordingBoundedWaiter.waitUntil("手動キューの S3 もアップロード完了する") {
            harness.transfer.uploadedSessionIDs == [s1.id, s2.id, s3.id]
        }
    }

    /// アカウント切替時にキューを破棄し、取り出し時点で送信不可となったセッションを読み飛ばすことを検証します。
    ///
    /// 責務: アカウント分離と `isEligibleForUpload` 再判定によるスキップを確認します。
    func testAccountChangeClearsQueueAndSkipsIneligibleSessions() async throws {
        let s1 = makeClosedSession(offset: 10)
        let s2 = makeClosedSession(offset: 20)
        let s3 = makeClosedSession(offset: 30)
        let harness = ConnectionHistoryUploadQueueTestHarness(sessions: [s1, s2, s3])
        harness.transfer.pauseOnUploadSessionIDs = [s1.id]
        await harness.activateAccount("account-a")

        harness.model.send(.sessionUploadRequested(s1.id))
        await harness.transfer.waitUntilUploadPaused(for: s1.id)
        harness.model.send(.sessionUploadRequested(s2.id))
        harness.model.send(.sessionUploadRequested(s3.id))

        var removedS2 = s2
        removedS2.rawLogSummary.localState = .removed
        try harness.storage.save(removedS2)
        harness.model.send(.localDataChanged)
        harness.transfer.resumePausedUpload(for: s1.id)

        await LocationRecordingBoundedWaiter.waitUntil("S2 をスキップして S3 が完了する") {
            harness.transfer.uploadedSessionIDs == [s1.id, s3.id]
                && harness.model.state.uploadingSessionID == nil
        }

        let s4 = makeClosedSession(offset: 40)
        let s5 = makeClosedSession(offset: 50)
        try harness.storage.save(s4)
        try harness.storage.save(s5)
        harness.model.send(.localDataChanged)
        harness.transfer.pauseOnUploadSessionIDs = [s4.id]
        harness.model.send(.sessionUploadRequested(s4.id))
        await harness.transfer.waitUntilUploadPaused(for: s4.id)
        harness.model.send(.sessionUploadRequested(s5.id))

        await harness.activateAccount("account-b")
        await harness.activateAccount("account-a")
        await LocationRecordingBoundedWaiter.settle()

        XCTAssertEqual(harness.transfer.uploadedSessionIDs, [s1.id, s3.id, s4.id])
    }

    /// 共有コーディネータが同期とアップロードを直列化し、`CancellationError` 捕捉時に状態とタスク参照を確実に解放することを検証します。
    ///
    /// 責務: 同期/アップロードの排他、`syncPhase == .idle`・`uploadingSessionID == nil`・`deletingSessionID == nil` 復帰を確認します。
    func testCoordinatorSerializesAndCancellationResetsSyncUploadAndDeletionState() async {
        let s1 = makeClosedSession(offset: 10)
        let harness = ConnectionHistoryUploadQueueTestHarness(sessions: [s1])
        harness.transfer.pauseOnFetchDeletedSessionIDs = true
        harness.model.send(.accountIdentifierChanged("account-a"))
        await LocationRecordingBoundedWaiter.waitUntil("同期が CloudKit 照会で停止する") {
            harness.transfer.isFetchDeletedPaused
        }

        harness.model.send(.sessionUploadRequested(s1.id))
        await LocationRecordingBoundedWaiter.settle()
        XCTAssertTrue(harness.transfer.uploadedSessionIDs.isEmpty)

        await harness.coordinator.suspendAndDrain()
        await LocationRecordingBoundedWaiter.waitUntil("同期が idle へ戻る") {
            harness.model.state.syncPhase == .idle
        }
        XCTAssertNil(harness.model.state.uploadingSessionID)

        harness.coordinator.resume()
        harness.transfer.pauseOnFetchDeletedSessionIDs = false
        harness.transfer.pauseOnUploadSessionIDs = [s1.id]
        harness.model.send(.sessionUploadRequested(s1.id))
        await harness.transfer.waitUntilUploadPaused(for: s1.id)

        await harness.coordinator.suspendAndDrain()
        await LocationRecordingBoundedWaiter.waitUntil("アップロード中キャンセルで解放される") {
            harness.model.state.uploadingSessionID == nil && harness.model.state.uploadProgress == nil
        }

        harness.coordinator.resume()
        harness.transfer.pauseOnDeleteSessionIDs = [s1.id]
        harness.model.send(.sessionDeletionRequested(s1.id))
        harness.model.send(.sessionDeletionConfirmed)
        await harness.transfer.waitUntilDeletePaused(for: s1.id)

        await harness.coordinator.suspendAndDrain()
        await LocationRecordingBoundedWaiter.waitUntil("削除中キャンセルで deletingSessionID が解放される") {
            harness.model.state.deletingSessionID == nil
        }

        harness.coordinator.resume()
        harness.transfer.pauseOnDeleteSessionIDs = []
        harness.model.send(.refreshRequested)
        await LocationRecordingBoundedWaiter.waitUntil("再開後の同期が成功する") {
            harness.model.state.syncPhase == .synchronized
        }
    }

    /// 全端末削除が非キャンセルエラーで失敗した時、`deletingSessionID` 解放・失敗キー設定・待機キュー再開が行われることを検証します。
    ///
    /// 責務: `finishDeletion(..., outcome: .failed)` 経路の状態解放と `startNextQueuedUploadIfNeeded()` 再開を確認します。
    func testDeletionFailureSetsErrorKeyReleasesDeletingIDAndResumesQueuedUploads() async {
        let s2 = makeClosedSession(offset: 20)
        let s3 = makeClosedSession(offset: 30)
        let harness = ConnectionHistoryUploadQueueTestHarness(sessions: [s2, s3])
        harness.transfer.pauseOnDeleteSessionIDs = [s2.id]
        await harness.activateAccount("account-a")

        harness.model.send(.sessionDeletionRequested(s2.id))
        harness.model.send(.sessionDeletionConfirmed)
        await harness.transfer.waitUntilDeletePaused(for: s2.id)

        harness.model.send(.sessionUploadRequested(s3.id))
        harness.transfer.failPausedDelete(for: s2.id, error: NSError(domain: "DeleteTest", code: 55))

        await LocationRecordingBoundedWaiter.waitUntil("削除失敗後にキューの S3 がアップロード完了する") {
            harness.model.state.deletingSessionID == nil
                && harness.model.state.sessionDeletionFailureKey == "history.delete.error"
                && harness.transfer.uploadedSessionIDs == [s3.id]
                && harness.model.state.uploadingSessionID == nil
        }
    }

    /// 同期タスク実行中に全端末削除を確定すると、先行同期がキャンセル完了してから削除へ進むことを検証します。
    ///
    /// 責務: `confirmSessionDeletion()` における `precedingSyncTask` 中断・待機と `syncPhase == .idle` 遷移を確認します。
    func testDeletionCancelsPrecedingSyncTaskBeforeExecutingDeletion() async {
        let s1 = makeClosedSession(offset: 10)
        let harness = ConnectionHistoryUploadQueueTestHarness(sessions: [s1])
        await harness.activateAccount("account-a")

        harness.transfer.pauseOnFetchDeletedSessionIDs = true
        harness.model.send(.refreshRequested)
        await LocationRecordingBoundedWaiter.waitUntil("同期タスクが CloudKit 照会で停止する") {
            harness.transfer.isFetchDeletedPaused && harness.model.state.syncPhase == .syncing
        }

        harness.transfer.pauseOnDeleteSessionIDs = [s1.id]
        harness.model.send(.sessionDeletionRequested(s1.id))
        harness.model.send(.sessionDeletionConfirmed)
        await harness.transfer.waitUntilDeletePaused(for: s1.id)

        XCTAssertEqual(harness.model.state.syncPhase, .idle)
        XCTAssertFalse(harness.transfer.isFetchDeletedPaused)

        harness.transfer.resumePausedDelete(for: s1.id)
        await LocationRecordingBoundedWaiter.waitUntil("削除が完了する") {
            harness.model.state.deletingSessionID == nil && harness.model.state.sessions.isEmpty
        }
    }

    /// 待機中に既に `cloudState == .uploaded` へ変わったセッションをスキップし、後続のみ実行することを検証します。
    ///
    /// 責務: `startNextQueuedUploadIfNeeded()` が `cloudState == .uploaded` を送信不可として読み飛ばすことを確認します。
    func testQueuedUploadSkipsAlreadyUploadedSession() async throws {
        let s1 = makeClosedSession(offset: 10)
        let s2 = makeClosedSession(offset: 20)
        let s3 = makeClosedSession(offset: 30)
        let harness = ConnectionHistoryUploadQueueTestHarness(sessions: [s1, s2, s3])
        harness.transfer.pauseOnUploadSessionIDs = [s1.id]
        await harness.activateAccount("account-a")

        harness.model.send(.sessionUploadRequested(s1.id))
        await harness.transfer.waitUntilUploadPaused(for: s1.id)
        harness.model.send(.sessionUploadRequested(s2.id))
        harness.model.send(.sessionUploadRequested(s3.id))

        try harness.storage.markCloudUploaded(sessionID: s2.id, manifestDigest: "already-uploaded")
        harness.model.send(.localDataChanged)
        harness.transfer.resumePausedUpload(for: s1.id)

        await LocationRecordingBoundedWaiter.waitUntil("S2 をスキップして S3 がアップロード完了する") {
            harness.transfer.uploadedSessionIDs == [s1.id, s3.id]
                && harness.model.state.uploadingSessionID == nil
        }
    }

    /// 終了済みの未アップロードテストセッションを作成します。
    ///
    /// 責務: 一意な開始時刻と送信可能 Raw 要約を持つセッションを返します。
    private func makeClosedSession(offset: TimeInterval) -> ConnectionSession {
        let start = Date(timeIntervalSince1970: 1_000 + offset)
        var session = ConnectionSession(accountIdentifier: "account-a", startedAt: start)
        session.endedAt = start.addingTimeInterval(60)
        session.endReason = .userDisconnected
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 1,
            byteCount: 10,
            localState: .available,
            cloudState: .pending,
            manifestDigest: nil,
            macImportReceipt: nil
        )
        return session
    }
}
