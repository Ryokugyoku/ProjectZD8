import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ConnectionHistoryModel` の停止確認同期起動・自動送信設定追従・気象同期部分成功通知・世代ガードを検証します。
@MainActor
final class ConnectionHistoryModelSyncAndStopReviewTests: XCTestCase {
    private enum TestError: Error, Equatable {
        case uploadFailed
        case weatherSyncFailed
        case deleteLookupFailed
    }

    private static let account = "account-a"

    /// `confirmStopReview()` が停止確認保存後に `refreshSessions()` を起動し、CloudKit へ再公開します。
    ///
    /// 責務: `stopReviewConfirmed` がローカル保存だけでなく同期を起動し、`.userInitiated` を公開して CAS 解除まで完了することを確認します。
    func testConfirmStopReviewSavesAndTriggersCloudSynchronization() async throws {
        var session = makeEndedSession(
            endReason: .vehicleNoResponse,
            cloudState: .uploaded,
            manifestDigest: "digest-stop"
        )
        session.rawLogSummary.localState = .removed
        var remote = session
        remote.stopReviewDecision = nil

        let storage = StopReviewSyncLocalFake(sessions: [session])
        let transfer = StopReviewSyncTransferFake()
        transfer.manifestDigests[session.id] = "digest-stop"
        transfer.remoteMetadata = [ConnectionSessionCloudMetadata(session: remote, manifestDigest: "digest-stop")]

        let model = ConnectionHistoryModel(
            repository: storage,
            synchronizeSessions: makeSyncUseCase(storage: storage, transfer: transfer),
            reviewInterruptedSession: ReviewInterruptedConnectionSessionUseCase(repository: storage)
        )
        model.send(.accountIdentifierChanged(Self.account))
        await waitUntilSyncIdle(model)

        model.send(.stopReviewRequested(session.id))
        XCTAssertNotNil(model.state.stopReviewPrompt)
        model.send(.stopReviewConfirmed)
        XCTAssertNil(model.state.stopReviewPrompt)
        XCTAssertEqual(model.state.sessions.first?.stopReviewDecision, .userInitiated)

        await waitUntilSyncIdle(model)

        XCTAssertEqual(transfer.publishedMetadata.last?.session.stopReviewDecision, .userInitiated)
        XCTAssertFalse(storage.pendingPublishIDs.contains(session.id))
        XCTAssertEqual(model.state.syncPhase, .synchronized)
    }

    /// `refreshSessions()` が `state.automaticUploadEnabled` に応じて未送信セッションの送信要否を切り替えます。
    ///
    /// 責務: OFF 時は未送信 Raw を送信せず、ON 時は送信すること、および `updateAutomaticUpload` 単体では同期暴発しないことを確認します。
    func testRefreshSessionsFollowsAutomaticUploadEnabledWithoutDoubleSyncOnToggle() async {
        let pending = makeEndedSession(endReason: .userDisconnected, cloudState: .notUploaded, manifestDigest: nil)
        let storage = StopReviewSyncLocalFake(sessions: [pending])
        let transfer = StopReviewSyncTransferFake()

        let model = ConnectionHistoryModel(
            repository: storage,
            synchronizeSessions: makeSyncUseCase(storage: storage, transfer: transfer)
        )
        model.send(.accountIdentifierChanged(Self.account))
        await waitUntilSyncIdle(model)

        XCTAssertFalse(model.state.automaticUploadEnabled)
        XCTAssertTrue(transfer.uploadedSessionIDs.isEmpty)
        XCTAssertEqual(transfer.deletedQueryCallCount, 1)

        // updateAutomaticUpload のみでは同期が暴発しない
        model.send(.automaticUploadChanged(true))
        await LocationRecordingBoundedWaiter.settle(polls: 5)
        XCTAssertEqual(transfer.deletedQueryCallCount, 1)
        XCTAssertTrue(transfer.uploadedSessionIDs.isEmpty)

        // refreshRequested で uploadsPendingSessions: true として送信する
        model.send(.refreshRequested)
        await waitUntilSyncIdle(model)
        XCTAssertEqual(transfer.deletedQueryCallCount, 2)
        XCTAssertEqual(transfer.uploadedSessionIDs, [pending.id])
    }

    /// 気象同期の部分成功（`downloadedCount > 0` かつ `firstError != nil`）でも世代ガード内で `drivingEnvironmentDidSync` が発火します。
    ///
    /// 責務: 部分成功時は `reloads: true`・`syncPhase == .failed`・`drivingEnvironmentDidSync` 発火となり、
    /// `downloadedCount == 0` 時や世代不一致（アカウント切替）時は発火しないことを確認します。
    func testDrivingEnvironmentSyncNotifiesOnPartialSuccessAndRespectsGenerationGuard() async {
        let session = makeEndedSession(endReason: .userDisconnected, cloudState: .uploaded, manifestDigest: "d1")
        let storage = StopReviewSyncLocalFake(sessions: [session])
        let transfer = StopReviewSyncTransferFake()
        transfer.remoteMetadata = [ConnectionSessionCloudMetadata(session: session, manifestDigest: "d1")]

        var didSyncCount = 0
        var envOutcome: (downloadedCount: Int, firstError: (any Error)?) = (2, TestError.weatherSyncFailed)

        let model = ConnectionHistoryModel(
            repository: storage,
            synchronizeSessions: makeSyncUseCase(storage: storage, transfer: transfer),
            synchronizeDrivingEnvironment: { _ in envOutcome },
            drivingEnvironmentDidSync: { didSyncCount += 1 }
        )
        model.send(.accountIdentifierChanged(Self.account))
        await waitUntilSyncIdle(model)

        XCTAssertEqual(didSyncCount, 1)
        XCTAssertEqual(model.state.syncPhase, .failed)

        // downloadedCount == 0 のエラーでは通知されない
        envOutcome = (0, TestError.weatherSyncFailed)
        model.send(.refreshRequested)
        await waitUntilSyncIdle(model)
        XCTAssertEqual(didSyncCount, 1)

        // 世代不一致（アカウント切替割り込み）時は通知されない
        envOutcome = (3, nil)
        transfer.pauseDeletedQuery()
        model.send(.refreshRequested)
        await transfer.waitForDeletedQueryPause()
        model.send(.accountIdentifierChanged(nil))
        transfer.resumeDeletedQuery()
        await LocationRecordingBoundedWaiter.settle(polls: 10)
        XCTAssertEqual(didSyncCount, 1)
    }

    /// 基盤失敗時は気象同期をスキップし、部分アップロード失敗時は一覧反映・気象同期完走の上で `.failed` になります。
    ///
    /// 責務: 基盤失敗と部分アップロード失敗の切り分けを確認します。
    func testBaseFailureSkipsDrivingEnvironmentWhilePartialUploadFailureReloadsAndRunsDrivingEnvironment() async {
        let failing = makeEndedSession(endReason: .userDisconnected, cloudState: .notUploaded, manifestDigest: nil)
        let storage = StopReviewSyncLocalFake(sessions: [failing])
        let transfer = StopReviewSyncTransferFake()
        transfer.uploadErrorsBySessionID[failing.id] = TestError.uploadFailed

        var envSyncCallCount = 0
        var didSyncCount = 0
        let model = ConnectionHistoryModel(
            repository: storage,
            synchronizeSessions: makeSyncUseCase(storage: storage, transfer: transfer),
            synchronizeDrivingEnvironment: { _ in
                envSyncCallCount += 1
                return (1, nil)
            },
            drivingEnvironmentDidSync: { didSyncCount += 1 }
        )
        model.send(.automaticUploadChanged(true))
        model.send(.accountIdentifierChanged(Self.account))
        await waitUntilSyncIdle(model)

        XCTAssertEqual(envSyncCallCount, 1)
        XCTAssertEqual(didSyncCount, 1)
        XCTAssertEqual(model.state.syncPhase, .failed)
        XCTAssertEqual(model.state.sessions.first?.rawLogSummary.cloudState, .failed)

        // 基盤失敗時は気象同期へ進まない
        transfer.deletedLookupError = TestError.deleteLookupFailed
        model.send(.refreshRequested)
        await waitUntilSyncIdle(model)
        XCTAssertEqual(envSyncCallCount, 1)
        XCTAssertEqual(model.state.syncPhase, .failed)
    }

    private func makeSyncUseCase(
        storage: StopReviewSyncLocalFake,
        transfer: StopReviewSyncTransferFake
    ) -> SynchronizeConnectionSessionsUseCase {
        SynchronizeConnectionSessionsUseCase(
            sessionRepository: storage,
            rawLogRepository: storage,
            sessionErasureRepository: storage,
            transferRepository: transfer,
            role: .iPhone
        )
    }

    private func makeEndedSession(
        endReason: ConnectionSessionEndReason,
        cloudState: ConnectionSessionCloudSyncState,
        manifestDigest: String?
    ) -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: Self.account,
            startedAt: Date(timeIntervalSince1970: 1_000)
        )
        session.endedAt = Date(timeIntervalSince1970: 1_100)
        session.endReason = endReason
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 1,
            byteCount: 1,
            localState: .available,
            cloudState: cloudState,
            manifestDigest: manifestDigest,
            macImportReceipt: nil,
            lastAccessedAt: nil
        )
        return session
    }

    private func waitUntilSyncIdle(_ model: ConnectionHistoryModel) async {
        await LocationRecordingBoundedWaiter.waitUntil("履歴同期完了") {
            model.syncTask == nil && model.state.syncPhase != .syncing
        }
    }
}
