import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SynchronizeConnectionSessionsUseCase` の停止確認同期・旧版救済・先祖返り防止・3引数CAS・部分継続を検証します。
@MainActor
final class SynchronizeConnectionSessionsStopReviewTests: XCTestCase {
    private enum TestError: Error, Equatable {
        case uploadFailed
    }

    private static let account = "account-a"
    private static let vehicleOld = ConnectionSessionVehicle(
        id: VehicleID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!),
        name: "BRZ",
        displayIdentifier: "ZD8-OLD"
    )
    private static let vehicleNew = ConnectionSessionVehicle(
        id: VehicleID(rawValue: UUID(uuidString: "ffffffff-0000-0000-0000-000000000002")!),
        name: "GR86",
        displayIdentifier: "ZN8-NEW"
    )

    /// 停止確認公開時に `.userInitiated` が公開され、3 引数 CAS で再公開待ちが解除され、他端末受信で反映されます。
    ///
    /// 責務: `pendingMetadataPublishSessionIDs` 経由の再公開、3 引数 CAS 引数一致、および未確認端末への受信反映を確認します。
    func testStopReviewPublishesWithThreeArgCASAndPropagatesToOtherDevice() async throws {
        let updatedAt = Date(timeIntervalSince1970: 2_000)
        var local = makeEndedSession(
            endReason: .vehicleNoResponse,
            stopReviewDecision: .userInitiated,
            vehicle: Self.vehicleOld,
            vehicleUpdatedAt: updatedAt,
            cloudState: .uploaded,
            manifestDigest: "digest-1"
        )
        local.rawLogSummary.localState = .removed
        var remoteOnly = local
        remoteOnly.stopReviewDecision = nil

        let localFake = StopReviewSyncLocalFake(sessions: [local], pendingPublishIDs: [local.id])
        let transferFake = StopReviewSyncTransferFake()
        transferFake.manifestDigests[local.id] = "digest-1"
        transferFake.remoteMetadata = [ConnectionSessionCloudMetadata(session: remoteOnly, manifestDigest: "digest-1")]

        let useCase = makeUseCase(local: localFake, transfer: transferFake)
        try await useCase.execute(accountIdentifier: Self.account)

        XCTAssertEqual(transferFake.publishedMetadata.count, 1)
        XCTAssertEqual(transferFake.publishedMetadata.first?.session.stopReviewDecision, .userInitiated)
        XCTAssertEqual(localFake.clearPendingCalls.count, 1)
        XCTAssertEqual(localFake.clearPendingCalls.first?.expectedVehicleUpdatedAt, updatedAt)
        XCTAssertEqual(localFake.clearPendingCalls.first?.expectedStopReviewDecision, .userInitiated)
        XCTAssertFalse(localFake.pendingPublishIDs.contains(local.id))

        // 他端末受信: ローカルは nil、リモートは .userInitiated
        let receiverLocal = StopReviewSyncLocalFake(sessions: [remoteOnly], pendingPublishIDs: [])
        let receiverUseCase = makeUseCase(local: receiverLocal, transfer: transferFake)
        try await receiverUseCase.execute(accountIdentifier: Self.account)
        XCTAssertEqual(receiverLocal.importedMetadata.last?.session.stopReviewDecision, .userInitiated)
    }

    /// 旧版で停止確認済みの `metadataPendingPublish == false` セッションを `needsStopReviewPublish` で救済再公開します。
    ///
    /// 責務: `isPendingPublish == false` でも再公開され、CAS クリアは呼ばれず、2 回目は再公開されないことを確認します。
    func testLegacyStopReviewWithoutPendingFlagRepublishesOnceWithoutClearingCAS() async throws {
        var local = makeEndedSession(
            endReason: .connectionLost,
            stopReviewDecision: .userInitiated,
            cloudState: .uploaded,
            manifestDigest: "digest-legacy"
        )
        local.rawLogSummary.localState = .removed
        var remote = local
        remote.stopReviewDecision = nil

        let localFake = StopReviewSyncLocalFake(sessions: [local], pendingPublishIDs: [])
        let transferFake = StopReviewSyncTransferFake()
        transferFake.manifestDigests[local.id] = "digest-legacy"
        transferFake.remoteMetadata = [ConnectionSessionCloudMetadata(session: remote, manifestDigest: "digest-legacy")]

        let useCase = makeUseCase(local: localFake, transfer: transferFake)
        try await useCase.execute(accountIdentifier: Self.account)

        XCTAssertEqual(transferFake.publishedMetadata.count, 1)
        XCTAssertEqual(transferFake.publishedMetadata.first?.session.stopReviewDecision, .userInitiated)
        XCTAssertTrue(localFake.clearPendingCalls.isEmpty)

        // 2 回目は remote.stopReviewDecision == .userInitiated のため再公開しない
        try await useCase.execute(accountIdentifier: Self.account)
        XCTAssertEqual(transferFake.publishedMetadata.count, 1)
    }

    /// `publishSessionMetadataIfNeeded`・`uploadPendingSessions`・手動 `upload` の全経路でリモートの新しい車両を劣化上書きしません。
    ///
    /// 責務: 古い車両＋停止確認済みのローカルが公開してもリモート新車両が維持され、同一同期サイクルでローカル DB も更新されることを確認します。
    func testAllPublishAndUploadPathsPreserveNewerRemoteVehicleAndPreventRegression() async throws {
        let older = Date(timeIntervalSince1970: 1_000)
        let newer = Date(timeIntervalSince1970: 5_000)

        // 1. publishSessionMetadataIfNeeded 経路
        var s1Local = makeEndedSession(
            endReason: .vehicleNoResponse,
            stopReviewDecision: .userInitiated,
            vehicle: Self.vehicleOld,
            vehicleUpdatedAt: older,
            cloudState: .uploaded,
            manifestDigest: "d-1"
        )
        s1Local.rawLogSummary.localState = .removed
        var s1Remote = s1Local
        s1Remote.stopReviewDecision = nil
        s1Remote.vehicle = Self.vehicleNew
        s1Remote.vehicleUpdatedAt = newer

        let local1 = StopReviewSyncLocalFake(sessions: [s1Local], pendingPublishIDs: [s1Local.id])
        let transfer1 = StopReviewSyncTransferFake()
        transfer1.manifestDigests[s1Local.id] = "d-1"
        transfer1.remoteMetadata = [ConnectionSessionCloudMetadata(session: s1Remote, manifestDigest: "d-1")]
        try await makeUseCase(local: local1, transfer: transfer1).execute(accountIdentifier: Self.account)

        XCTAssertEqual(transfer1.publishedMetadata.first?.session.vehicle, Self.vehicleNew)
        XCTAssertEqual(transfer1.publishedMetadata.first?.session.stopReviewDecision, .userInitiated)

        // 2. uploadPendingSessions 経路（同一サイクルでローカル DB 反映含む）
        let s2Local = makeEndedSession(
            endReason: .connectionLost,
            stopReviewDecision: .userInitiated,
            vehicle: Self.vehicleOld,
            vehicleUpdatedAt: older,
            cloudState: .notUploaded,
            manifestDigest: nil
        )
        var s2Remote = s2Local
        s2Remote.stopReviewDecision = nil
        s2Remote.vehicle = Self.vehicleNew
        s2Remote.vehicleUpdatedAt = newer
        let local2 = StopReviewSyncLocalFake(sessions: [s2Local], pendingPublishIDs: [s2Local.id])
        let transfer2 = StopReviewSyncTransferFake()
        transfer2.remoteMetadata = [ConnectionSessionCloudMetadata(session: s2Remote, manifestDigest: "old-d-2")]
        try await makeUseCase(local: local2, transfer: transfer2)
            .execute(accountIdentifier: Self.account, uploadsPendingSessions: true)

        XCTAssertEqual(transfer2.publishedMetadata.first?.session.vehicle, Self.vehicleNew)
        XCTAssertEqual(transfer2.publishedMetadata.first?.session.stopReviewDecision, .userInitiated)
        XCTAssertEqual(local2.importedMetadata.last?.session.vehicle, Self.vehicleNew)
        XCTAssertEqual(local2.storedSessions.first?.vehicle, Self.vehicleNew)

        // 3. 手動 upload(sessionID:) 経路
        let s3Local = makeEndedSession(
            endReason: .vehicleNoResponse,
            stopReviewDecision: .userInitiated,
            vehicle: Self.vehicleOld,
            vehicleUpdatedAt: older,
            cloudState: .failed,
            manifestDigest: nil
        )
        var s3Remote = s3Local
        s3Remote.stopReviewDecision = nil
        s3Remote.vehicle = Self.vehicleNew
        s3Remote.vehicleUpdatedAt = newer
        let local3 = StopReviewSyncLocalFake(sessions: [s3Local], pendingPublishIDs: [s3Local.id])
        let transfer3 = StopReviewSyncTransferFake()
        transfer3.remoteMetadata = [ConnectionSessionCloudMetadata(session: s3Remote, manifestDigest: "old-d-3")]
        try await makeUseCase(local: local3, transfer: transfer3)
            .upload(sessionID: s3Local.id, accountIdentifier: Self.account)

        XCTAssertEqual(transfer3.publishedMetadata.first?.session.vehicle, Self.vehicleNew)
        XCTAssertEqual(transfer3.publishedMetadata.first?.session.stopReviewDecision, .userInitiated)
        XCTAssertEqual(local3.clearPendingCalls.first?.expectedStopReviewDecision, .userInitiated)
    }

    /// アップロード中に停止確認が割り込んだ場合、3 引数 CAS は再公開待ちフラグを誤解除しません。
    ///
    /// 責務: `uploadSession` 開始時 `stopReviewDecision == nil` で完了時に DB 側が `.userInitiated` の場合にフラグが維持されることを確認します。
    func testUploadSessionThreeArgCASPreservesFlagWhenStopReviewOccursInFlight() async throws {
        let local = makeEndedSession(
            endReason: .connectionLost,
            stopReviewDecision: nil,
            cloudState: .notUploaded,
            manifestDigest: nil
        )
        let localFake = StopReviewSyncLocalFake(sessions: [local], pendingPublishIDs: [])
        let transferFake = StopReviewSyncTransferFake()
        transferFake.onPublishMetadata = { _ in
            if let index = localFake.storedSessions.firstIndex(where: { $0.id == local.id }) {
                localFake.storedSessions[index].stopReviewDecision = .userInitiated
                localFake.pendingPublishIDs.insert(local.id)
            }
        }

        let useCase = makeUseCase(local: localFake, transfer: transferFake)
        try await useCase.upload(sessionID: local.id, accountIdentifier: Self.account)

        XCTAssertEqual(localFake.clearPendingCalls.count, 1)
        XCTAssertEqual(localFake.clearPendingCalls.first?.expectedStopReviewDecision, nil)
        XCTAssertTrue(localFake.pendingPublishIDs.contains(local.id))
    }

    /// `uploadPendingSessions` は 1 件失敗しても残りの送信・メタデータ同期・Mac 受領証まで完走し、最後に初回エラーを返します。
    ///
    /// 責務: `markCloudUploadFailed` 記録、後続セッションアップロード、他セッションメタデータ取込、および `execute` でのエラー再送出を確認します。
    func testUploadPendingSessionsContinuesOnSingleFailureAndRethrowsFirstErrorAtEnd() async throws {
        let failing = makeEndedSession(
            startedAt: Date(timeIntervalSince1970: 2_000),
            endReason: .userDisconnected,
            cloudState: .notUploaded,
            manifestDigest: nil
        )
        let succeeding = makeEndedSession(
            startedAt: Date(timeIntervalSince1970: 1_000),
            endReason: .userDisconnected,
            cloudState: .notUploaded,
            manifestDigest: nil
        )
        let remoteOnly = makeEndedSession(
            startedAt: Date(timeIntervalSince1970: 3_000),
            endReason: .userDisconnected,
            cloudState: .uploaded,
            manifestDigest: "remote-digest"
        )

        let localFake = StopReviewSyncLocalFake(sessions: [failing, succeeding], pendingPublishIDs: [])
        let transferFake = StopReviewSyncTransferFake()
        transferFake.uploadErrorsBySessionID[failing.id] = TestError.uploadFailed
        transferFake.remoteMetadata = [
            ConnectionSessionCloudMetadata(session: remoteOnly, manifestDigest: "remote-digest")
        ]
        let receipt = ConnectionSessionMacImportReceipt(
            deviceID: "mac-1",
            deviceName: "Mac",
            importedAt: Date(timeIntervalSince1970: 4_000),
            manifestDigest: "remote-digest"
        )
        transferFake.receipts = [(remoteOnly.id, receipt)]

        let useCase = makeUseCase(local: localFake, transfer: transferFake)
        let partialError = try await useCase.executeReturningPartialUploadError(
            accountIdentifier: Self.account,
            uploadsPendingSessions: true
        )

        XCTAssertEqual(partialError as? TestError, .uploadFailed)
        XCTAssertEqual(
            localFake.storedSessions.first(where: { $0.id == failing.id })?.rawLogSummary.cloudState,
            .failed
        )
        XCTAssertEqual(transferFake.uploadedSessionIDs, [succeeding.id])
        XCTAssertTrue(localFake.importedMetadata.contains { $0.session.id == remoteOnly.id })
        XCTAssertEqual(localFake.markedReceipts.map(\.0), [remoteOnly.id])

        // execute() ラッパーは末尾で同じエラーを再送出する
        do {
            try await useCase.execute(accountIdentifier: Self.account, uploadsPendingSessions: true)
            XCTFail("部分アップロードエラーが再送出されるべきです")
        } catch let error as TestError {
            XCTAssertEqual(error, .uploadFailed)
        }
    }

    private func makeUseCase(
        local: StopReviewSyncLocalFake,
        transfer: StopReviewSyncTransferFake
    ) -> SynchronizeConnectionSessionsUseCase {
        SynchronizeConnectionSessionsUseCase(
            sessionRepository: local,
            rawLogRepository: local,
            sessionErasureRepository: local,
            transferRepository: transfer,
            role: .iPhone
        )
    }

    private func makeEndedSession(
        id: ConnectionSessionID = ConnectionSessionID(),
        startedAt: Date = Date(timeIntervalSince1970: 100),
        endReason: ConnectionSessionEndReason,
        stopReviewDecision: ConnectionSessionStopReviewDecision? = nil,
        vehicle: ConnectionSessionVehicle? = nil,
        vehicleUpdatedAt: Date? = nil,
        cloudState: ConnectionSessionCloudSyncState,
        manifestDigest: String?
    ) -> ConnectionSession {
        var session = ConnectionSession(
            id: id,
            accountIdentifier: Self.account,
            startedAt: startedAt,
            vehicle: vehicle,
            vehicleUpdatedAt: vehicleUpdatedAt
        )
        session.endedAt = startedAt.addingTimeInterval(30)
        session.endReason = endReason
        session.stopReviewDecision = stopReviewDecision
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
}
