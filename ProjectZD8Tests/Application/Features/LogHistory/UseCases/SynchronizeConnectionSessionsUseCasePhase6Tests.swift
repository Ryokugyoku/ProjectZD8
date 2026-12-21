import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SynchronizeConnectionSessionsUseCase` の墓石除外・手動アップロード先行削除チェック・車両再公開 CAS を検証します。
@MainActor
final class SynchronizeConnectionSessionsUseCasePhase6Tests: XCTestCase {
    private let account = "account"

    /// `execute` の全段階（削除・送信・概要公開・概要取込・Mac受領証）で `deletedSessionIDs` が除外され復活しません。
    ///
    /// 責務: CloudKit 上にメタデータ・Manifest・受領証が残留していても削除済みセッションが再作成・復活しないことを確認します。
    func testExecuteExcludesDeletedSessionIDsAcrossAllStages() async throws {
        let deletedPending = makeClosedSession(cloudState: .pending, localState: .available)
        let deletedWithRemoteManifest = makeClosedSession(cloudState: .uploaded, localState: .available, manifestDigest: "m-del")
        let deletedRemoteOnly = makeClosedSession(cloudState: .uploaded, localState: .removed, manifestDigest: "m-rem")
        let activePending = makeClosedSession(cloudState: .pending, localState: .available)
        let activeForReceipt = makeClosedSession(cloudState: .uploaded, localState: .available, manifestDigest: "m-act")

        let local = SynchronizeConnectionSessionsPhase6LocalFake(
            sessions: [deletedPending, deletedWithRemoteManifest, activePending, activeForReceipt],
            pendingPublishIDs: [deletedWithRemoteManifest.id]
        )
        let cloud = SynchronizeConnectionSessionsPhase6TransferFake()
        cloud.deletedIDs = [deletedPending.id, deletedWithRemoteManifest.id, deletedRemoteOnly.id]
        cloud.manifestDigests = [
            deletedWithRemoteManifest.id: "m-del",
            activeForReceipt.id: "m-act",
        ]
        cloud.remoteMetadata = [
            ConnectionSessionCloudMetadata(session: deletedWithRemoteManifest, manifestDigest: "m-del"),
            ConnectionSessionCloudMetadata(session: deletedRemoteOnly, manifestDigest: "m-rem"),
            ConnectionSessionCloudMetadata(session: activeForReceipt, manifestDigest: "m-act"),
        ]
        let receiptForDeleted = makeReceipt(deviceID: "mac-1", digest: "m-del")
        let receiptForActive = makeReceipt(deviceID: "mac-2", digest: "m-act")
        cloud.receipts = [
            (deletedWithRemoteManifest.id, receiptForDeleted),
            (activeForReceipt.id, receiptForActive),
        ]

        try await makeUseCase(local: local, cloud: cloud).execute(
            accountIdentifier: account,
            uploadsPendingSessions: true
        )

        XCTAssertEqual(Set(local.deletedSessionIDs), [deletedPending.id, deletedWithRemoteManifest.id])
        XCTAssertEqual(cloud.uploadedSessionIDs, [activePending.id])
        XCTAssertTrue(cloud.publishedMetadata.allSatisfy { !cloud.deletedIDs.contains($0.session.id) })
        XCTAssertTrue(local.importedMetadata.allSatisfy { !cloud.deletedIDs.contains($0.session.id) })
        XCTAssertEqual(local.markedReceipts.map(\.0), [activeForReceipt.id])
        let remainingIDs = Set(try local.sessions(for: account).map(\.id))
        XCTAssertEqual(remainingIDs, [activePending.id, activeForReceipt.id])
    }

    /// 手動 `upload(sessionID:)` は `cloudState == .uploaded` / `localState == .removed` 判定より前に `deletedSessionIDs` を照会します。
    ///
    /// 責務: 送信済み・ローカル除去済みのセッションでも他端末削除済みならローカル物理削除＋`.remotelyDeleted` を返すことを確認します。
    func testManualUploadChecksDeletedSessionIDsBeforeUploadedOrRemovedGuards() async throws {
        let uploaded = makeClosedSession(cloudState: .uploaded, localState: .available, manifestDigest: "m-up")
        let removed = makeClosedSession(cloudState: .notUploaded, localState: .removed)
        let pending = makeClosedSession(cloudState: .pending, localState: .available)

        for target in [uploaded, removed, pending] {
            let local = SynchronizeConnectionSessionsPhase6LocalFake(sessions: [target])
            let cloud = SynchronizeConnectionSessionsPhase6TransferFake()
            cloud.deletedIDs = [target.id]

            do {
                try await makeUseCase(local: local, cloud: cloud).upload(sessionID: target.id, accountIdentifier: account)
                XCTFail("削除済みセッションのアップロードが成功しました: \(target.id)")
            } catch {
                XCTAssertEqual(error as? ConnectionSessionRepositoryError, .remotelyDeleted)
            }

            XCTAssertEqual(cloud.deletedSessionIDsCallCount, 1)
            XCTAssertEqual(local.deletedSessionIDs, [target.id])
            XCTAssertTrue(cloud.uploadedSessionIDs.isEmpty)
        }
    }

    /// 非削除時の手動 `upload(sessionID:)` では、`localState == .removed` は `.invalidState`、`.uploaded` は無操作で成功します。
    ///
    /// 責務: 先行削除チェック通過後の既存ガードが維持されていることを確認します。
    func testManualUploadPreservesNonDeletedGuards() async throws {
        let uploaded = makeClosedSession(cloudState: .uploaded, localState: .available, manifestDigest: "m-up")
        let removed = makeClosedSession(cloudState: .notUploaded, localState: .removed)

        let local = SynchronizeConnectionSessionsPhase6LocalFake(sessions: [uploaded, removed])
        let cloud = SynchronizeConnectionSessionsPhase6TransferFake()

        try await makeUseCase(local: local, cloud: cloud).upload(sessionID: uploaded.id, accountIdentifier: account)
        XCTAssertTrue(cloud.uploadedSessionIDs.isEmpty)

        do {
            try await makeUseCase(local: local, cloud: cloud).upload(sessionID: removed.id, accountIdentifier: account)
            XCTFail("removed でエラーになりませんでした")
        } catch {
            XCTAssertEqual(error as? ConnectionSessionRepositoryError, .invalidState)
        }
    }

    /// 後付け車両紐付け後に `pendingPublishSessionIDs` 対象を再公開し、成功後に CAS クリアします。
    ///
    /// 責務: ローカルが新しい車両を持つときは `publishMetadata` 後に `expectedVehicleUpdatedAt` 付きでフラグ解除されることを確認します。
    func testRepublishesUpdatedVehicleAndClearsPendingPublishWithCAS() async throws {
        let older = Date(timeIntervalSince1970: 1_000)
        let newer = Date(timeIntervalSince1970: 2_000)
        let vehicleA = ConnectionSessionVehicle(id: VehicleID(), name: "BRZ", displayIdentifier: "ZD8")
        let vehicleB = ConnectionSessionVehicle(id: VehicleID(), name: "GR86", displayIdentifier: "ZN8")

        var localSession = makeClosedSession(cloudState: .uploaded, localState: .available, manifestDigest: "m-1")
        localSession.vehicle = vehicleB
        localSession.vehicleUpdatedAt = newer

        var remoteSession = localSession
        remoteSession.vehicle = vehicleA
        remoteSession.vehicleUpdatedAt = older

        let local = SynchronizeConnectionSessionsPhase6LocalFake(
            sessions: [localSession],
            pendingPublishIDs: [localSession.id]
        )
        let cloud = SynchronizeConnectionSessionsPhase6TransferFake()
        cloud.manifestDigests = [localSession.id: "m-1"]
        cloud.remoteMetadata = [ConnectionSessionCloudMetadata(session: remoteSession, manifestDigest: "m-1")]

        try await makeUseCase(local: local, cloud: cloud).execute(accountIdentifier: account)

        XCTAssertEqual(cloud.publishedMetadata.map(\.session.vehicle), [vehicleB])
        XCTAssertEqual(local.clearPendingCalls.count, 1)
        XCTAssertEqual(local.clearPendingCalls.first?.sessionID, localSession.id)
        XCTAssertEqual(local.clearPendingCalls.first?.expectedVehicleUpdatedAt, newer)
        XCTAssertFalse(local.pendingPublishIDs.contains(localSession.id))
    }

    /// リモートに同等車両またはより新しい車両がある場合は不要再公開をスキップし CAS クリアのみ行います。
    ///
    /// 責務: 同一車両・リモート優位日時・同時刻タイブレーク劣位で `publishMetadata` を呼ばずフラグのみ解除することを確認します。
    func testSkipsRepublishAndClearsCASOnlyWhenRemoteHasEqualOrNewerVehicle() async throws {
        let t1 = Date(timeIntervalSince1970: 1_000)
        let t2 = Date(timeIntervalSince1970: 2_000)
        let lowID = VehicleID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!)
        let highID = VehicleID(rawValue: UUID(uuidString: "FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF")!)
        let lowVehicle = ConnectionSessionVehicle(id: lowID, name: "Low", displayIdentifier: "L")
        let highVehicle = ConnectionSessionVehicle(id: highID, name: "High", displayIdentifier: "H")

        let scenarios: [(ConnectionSessionVehicle?, Date?, ConnectionSessionVehicle?, Date?)] = [
            (lowVehicle, t2, lowVehicle, t1),
            (lowVehicle, t1, highVehicle, t2),
            (lowVehicle, nil, highVehicle, t1),
            (lowVehicle, t1, highVehicle, t1),
        ]

        for (localVehicle, localUpdatedAt, remoteVehicle, remoteUpdatedAt) in scenarios {
            var localSession = makeClosedSession(cloudState: .uploaded, localState: .available, manifestDigest: "m-eq")
            localSession.vehicle = localVehicle
            localSession.vehicleUpdatedAt = localUpdatedAt

            var remoteSession = localSession
            remoteSession.vehicle = remoteVehicle
            remoteSession.vehicleUpdatedAt = remoteUpdatedAt

            let local = SynchronizeConnectionSessionsPhase6LocalFake(
                sessions: [localSession],
                pendingPublishIDs: [localSession.id]
            )
            let cloud = SynchronizeConnectionSessionsPhase6TransferFake()
            cloud.manifestDigests = [localSession.id: "m-eq"]
            cloud.remoteMetadata = [ConnectionSessionCloudMetadata(session: remoteSession, manifestDigest: "m-eq")]

            try await makeUseCase(local: local, cloud: cloud).execute(accountIdentifier: account)

            XCTAssertTrue(cloud.publishedMetadata.isEmpty, "不要な再公開が発生しました")
            XCTAssertEqual(local.clearPendingCalls.count, 1)
            XCTAssertEqual(local.clearPendingCalls.first?.expectedVehicleUpdatedAt, localUpdatedAt)
            XCTAssertFalse(local.pendingPublishIDs.contains(localSession.id))
        }
    }

    /// `shouldPublishUpdatedVehicle` の全分岐境界値（nil 組み合わせ・1ms 精度・UUID タイブレーク）を検証します。
    ///
    /// 責務: 競合解決判定メソッドの境界条件を網羅的に確認します。
    func testShouldPublishUpdatedVehicleDecisionBoundaries() {
        let localFake = SynchronizeConnectionSessionsPhase6LocalFake(sessions: [])
        let cloudFake = SynchronizeConnectionSessionsPhase6TransferFake()
        let useCase = makeUseCase(local: localFake, cloud: cloudFake)
        let idA = VehicleID(rawValue: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!)
        let idB = VehicleID(rawValue: UUID(uuidString: "20000000-0000-0000-0000-000000000002")!)
        let vA = ConnectionSessionVehicle(id: idA, name: "A", displayIdentifier: "A")
        let vB = ConnectionSessionVehicle(id: idB, name: "B", displayIdentifier: "B")
        let t0 = Date(timeIntervalSince1970: 1_000)

        XCTAssertTrue(useCase.shouldPublishUpdatedVehicle(
            local: sessionWith(vehicle: vA, updatedAt: nil),
            remote: sessionWith(vehicle: nil, updatedAt: nil)
        ))
        XCTAssertFalse(useCase.shouldPublishUpdatedVehicle(
            local: sessionWith(vehicle: nil, updatedAt: t0),
            remote: sessionWith(vehicle: vA, updatedAt: nil)
        ))
        XCTAssertTrue(useCase.shouldPublishUpdatedVehicle(
            local: sessionWith(vehicle: vA, updatedAt: t0),
            remote: sessionWith(vehicle: vB, updatedAt: nil)
        ))
        XCTAssertTrue(useCase.shouldPublishUpdatedVehicle(
            local: sessionWith(vehicle: vB, updatedAt: t0),
            remote: sessionWith(vehicle: vA, updatedAt: t0.addingTimeInterval(0.000_5))
        ))
        XCTAssertTrue(useCase.shouldPublishUpdatedVehicle(
            local: sessionWith(vehicle: vA, updatedAt: t0.addingTimeInterval(0.002)),
            remote: sessionWith(vehicle: vB, updatedAt: t0)
        ))
    }

    /// 検証対象のユースケースを生成します。
    ///
    /// 責務: Local Fake と Transfer Fake を接続した同期ユースケースを返します。
    private func makeUseCase(
        local: SynchronizeConnectionSessionsPhase6LocalFake,
        cloud: SynchronizeConnectionSessionsPhase6TransferFake
    ) -> SynchronizeConnectionSessionsUseCase {
        SynchronizeConnectionSessionsUseCase(
            sessionRepository: local,
            rawLogRepository: local,
            sessionErasureRepository: local,
            transferRepository: cloud,
            role: .iPhone
        )
    }

    /// 終了済みテストセッションを生成します。
    ///
    /// 責務: Raw 保管状態と Manifest を指定した終了済みセッションを返します。
    private func makeClosedSession(
        cloudState: ConnectionSessionCloudSyncState,
        localState: ConnectionSessionLocalRawState,
        manifestDigest: String? = nil
    ) -> ConnectionSession {
        let start = Date(timeIntervalSince1970: 100)
        var session = ConnectionSession(accountIdentifier: account, startedAt: start)
        session.endedAt = start.addingTimeInterval(60)
        session.endReason = .userDisconnected
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 1,
            byteCount: 1,
            localState: localState,
            cloudState: cloudState,
            manifestDigest: manifestDigest,
            macImportReceipt: nil
        )
        return session
    }

    /// 車両と更新日時だけを指定した比較用セッションを生成します。
    ///
    /// 責務: `shouldPublishUpdatedVehicle` の単体検証向け入力を作ります。
    private func sessionWith(vehicle: ConnectionSessionVehicle?, updatedAt: Date?) -> ConnectionSession {
        ConnectionSession(
            accountIdentifier: account,
            startedAt: Date(timeIntervalSince1970: 100),
            vehicle: vehicle,
            vehicleUpdatedAt: updatedAt
        )
    }

    /// Mac 取込受領証を生成します。
    ///
    /// 責務: テスト用の受領証インスタンスを返します。
    private func makeReceipt(deviceID: String, digest: String) -> ConnectionSessionMacImportReceipt {
        ConnectionSessionMacImportReceipt(
            deviceID: deviceID,
            deviceName: deviceID,
            importedAt: Date(timeIntervalSince1970: 500),
            manifestDigest: digest
        )
    }
}
