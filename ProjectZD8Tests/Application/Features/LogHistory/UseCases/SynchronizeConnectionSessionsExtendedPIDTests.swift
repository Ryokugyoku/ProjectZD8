import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SynchronizeConnectionSessionsUseCase` における既存 `pending` 補正・`v2→v3` 修復再公開・不要再公開防止を検証します。
@MainActor
final class SynchronizeConnectionSessionsExtendedPIDTests: XCTestCase {
    /// DB 上 `requiresExtendedPIDFormat = 0` の `pending` セッションに `0x22` Raw がある場合、`v3` で送信しローカルを `true` 確定します。
    ///
    /// 責務: `execute(..., uploadsPendingSessions: true)` によるアップロードと `removeLocalEntries` 後も `true` が維持されることを確認します。
    func testPendingSessionWithDatabaseFalseAndExtendedRawUploadsAsV3AndPersistsTrue() async throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let transfer = ExtendedSyncTransferSpy()
        let useCase = SynchronizeConnectionSessionsUseCase(
            sessionRepository: repository,
            rawLogRepository: repository,
            sessionErasureRepository: repository,
            transferRepository: transfer,
            role: .iPhone
        )

        var session = ConnectionSession(accountIdentifier: "acc", startedAt: Date(timeIntervalSince1970: 100))
        session.endedAt = Date(timeIntervalSince1970: 130)
        session.endReason = .vehicleNoResponse
        try repository.save(session)
        try Self.insertExtendedRawAndClearFlag(sessionID: session.id, in: queue)

        try await useCase.execute(accountIdentifier: "acc", uploadsPendingSessions: true)

        XCTAssertEqual(transfer.uploadedPackages.count, 1)
        let package = try XCTUnwrap(transfer.uploadedPackages.first)
        XCTAssertEqual(package.sessionID, session.id)
        XCTAssertTrue(package.entries.requiresExtendedPIDFormat)
        XCTAssertEqual(ConnectionSessionTransferFormatPolicy.payloadFormatVersion(for: package), 3)
        XCTAssertEqual(transfer.publishedMetadata.last?.session.requiresExtendedPIDFormat, true)
        XCTAssertTrue(try Self.storedExtendedFlag(for: session.id, in: queue))

        try repository.removeLocalEntries(for: session.id)
        XCTAssertTrue(try Self.storedExtendedFlag(for: session.id, in: queue))
    }

    /// 単一セッションの明示アップロードでも DB `0` の `0x22` セッションを `v3` で送信しローカルを `true` 確定します。
    ///
    /// 責務: `upload(sessionID:accountIdentifier:)` 経路でも `v3` 送信と `markCloudUploaded` での `true` 修復が行われることを確認します。
    func testExplicitUploadWithDatabaseFalseAndExtendedRawUploadsAsV3AndPersistsTrue() async throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let transfer = ExtendedSyncTransferSpy()
        let useCase = SynchronizeConnectionSessionsUseCase(
            sessionRepository: repository,
            rawLogRepository: repository,
            sessionErasureRepository: repository,
            transferRepository: transfer,
            role: .iPhone
        )

        var session = ConnectionSession(accountIdentifier: "acc", startedAt: Date(timeIntervalSince1970: 200))
        session.endedAt = Date(timeIntervalSince1970: 230)
        session.endReason = .connectionLost
        try repository.save(session)
        try Self.insertExtendedRawAndClearFlag(sessionID: session.id, in: queue)

        try await useCase.upload(sessionID: session.id, accountIdentifier: "acc")

        let package = try XCTUnwrap(transfer.uploadedPackages.first)
        XCTAssertEqual(ConnectionSessionTransferFormatPolicy.payloadFormatVersion(for: package), 3)
        XCTAssertEqual(transfer.publishedMetadata.last?.session.requiresExtendedPIDFormat, true)
        XCTAssertTrue(try Self.storedExtendedFlag(for: session.id, in: queue))
    }

    /// 車両・KPI・停止確認すべて未変更かつ `metadataPendingPublish == false` の既送信 `v2` セッションを `v3` へ修復再公開します。
    ///
    /// 責務: 1 段目 `guard` と 2 段目早期リターンの双方を通過して `requiresExtendedPIDFormat == true` が公開されることを確認します。
    func testAlreadyUploadedV2MetadataSessionRepublishesAsV3WithNoOtherChanges() async throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let transfer = ExtendedSyncTransferSpy()
        let useCase = SynchronizeConnectionSessionsUseCase(
            sessionRepository: repository,
            rawLogRepository: repository,
            sessionErasureRepository: repository,
            transferRepository: transfer,
            role: .iPhone
        )

        var local = ConnectionSession(
            accountIdentifier: "acc",
            startedAt: Date(timeIntervalSince1970: 100),
            requiresExtendedPIDFormat: true
        )
        local.endedAt = Date(timeIntervalSince1970: 140)
        local.endReason = .userDisconnected
        local.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 1, byteCount: 2, localState: .removed, cloudState: .uploaded,
            manifestDigest: "digest-1", macImportReceipt: nil
        )
        try repository.save(local)

        var staleRemote = local
        staleRemote.requiresExtendedPIDFormat = false
        transfer.manifestDigests = [local.id: "digest-1"]
        transfer.remoteMetadata = [ConnectionSessionCloudMetadata(session: staleRemote, manifestDigest: "digest-1")]

        try await useCase.execute(accountIdentifier: "acc", uploadsPendingSessions: false)

        XCTAssertEqual(transfer.publishedMetadata.count, 1)
        XCTAssertEqual(transfer.publishedMetadata.first?.session.requiresExtendedPIDFormat, true)
        XCTAssertTrue(try repository.pendingMetadataPublishSessionIDs(for: "acc").isEmpty)
    }

    /// 既に `v3`（`requiresExtendedPIDFormat == true`）で公開済みかつ他に差分がないセッションは不要な再公開を行いません。
    ///
    /// 責務: 修復再公開が一度収束した後に毎回の再公開ループが起きないことを確認します。
    func testAlreadyUploadedV3MetadataSessionDoesNotRepublishRedundantly() async throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let transfer = ExtendedSyncTransferSpy()
        let useCase = SynchronizeConnectionSessionsUseCase(
            sessionRepository: repository,
            rawLogRepository: repository,
            sessionErasureRepository: repository,
            transferRepository: transfer,
            role: .iPhone
        )

        var local = ConnectionSession(
            accountIdentifier: "acc",
            startedAt: Date(timeIntervalSince1970: 100),
            requiresExtendedPIDFormat: true
        )
        local.endedAt = Date(timeIntervalSince1970: 140)
        local.endReason = .userDisconnected
        local.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 1, byteCount: 2, localState: .removed, cloudState: .uploaded,
            manifestDigest: "digest-1", macImportReceipt: nil
        )
        try repository.save(local)

        transfer.manifestDigests = [local.id: "digest-1"]
        transfer.remoteMetadata = [ConnectionSessionCloudMetadata(session: local, manifestDigest: "digest-1")]

        try await useCase.execute(accountIdentifier: "acc", uploadsPendingSessions: false)

        XCTAssertTrue(transfer.publishedMetadata.isEmpty)
    }

    /// ローカル `false`・リモート `v3`（`true`）かつ他に差分がない場合、誤って `v2` へダウングレード再公開しません。
    ///
    /// 責務: `hasMetadataPublishDifference` が単方向（`local && !remote`）であり、`importCloudMetadata` 後にローカル側が `true` へ統合されることを確認します。
    func testLocalFalseWithRemoteV3DoesNotDowngradeMetadata() async throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let transfer = ExtendedSyncTransferSpy()
        let useCase = SynchronizeConnectionSessionsUseCase(
            sessionRepository: repository,
            rawLogRepository: repository,
            sessionErasureRepository: repository,
            transferRepository: transfer,
            role: .iPhone
        )

        var local = ConnectionSession(
            accountIdentifier: "acc",
            startedAt: Date(timeIntervalSince1970: 100),
            requiresExtendedPIDFormat: false
        )
        local.endedAt = Date(timeIntervalSince1970: 140)
        local.endReason = .userDisconnected
        local.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 1, byteCount: 2, localState: .removed, cloudState: .uploaded,
            manifestDigest: "digest-1", macImportReceipt: nil
        )
        try repository.save(local)

        var remote = local
        remote.requiresExtendedPIDFormat = true
        transfer.manifestDigests = [local.id: "digest-1"]
        transfer.remoteMetadata = [ConnectionSessionCloudMetadata(session: remote, manifestDigest: "digest-1")]

        try await useCase.execute(accountIdentifier: "acc", uploadsPendingSessions: false)

        XCTAssertTrue(transfer.publishedMetadata.isEmpty)
        XCTAssertEqual(try repository.sessions(for: "acc").first?.requiresExtendedPIDFormat, true)
    }

    /// `metadataPendingPublish == true` かつ `v2` リモートのセッションを `v3` 再公開し、CAS で再公開待ちフラグを解除します。
    ///
    /// 責務: 車両更新等の再公開待ちと `v2→v3` 修復再公開が併用され、公開後に `metadataPendingPublish` が解除されることを確認します。
    func testPendingPublishWithV2RemotePublishesV3AndClearsFlag() async throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let transfer = ExtendedSyncTransferSpy()
        let useCase = SynchronizeConnectionSessionsUseCase(
            sessionRepository: repository,
            rawLogRepository: repository,
            sessionErasureRepository: repository,
            transferRepository: transfer,
            role: .iPhone
        )

        var local = ConnectionSession(
            accountIdentifier: "acc",
            startedAt: Date(timeIntervalSince1970: 100),
            vehicle: ConnectionSessionVehicle(id: VehicleID(), name: "BRZ", displayIdentifier: "ZD8"),
            vehicleUpdatedAt: Date(timeIntervalSince1970: 200),
            requiresExtendedPIDFormat: true
        )
        local.endedAt = Date(timeIntervalSince1970: 140)
        local.endReason = .userDisconnected
        local.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 1, byteCount: 2, localState: .removed, cloudState: .uploaded,
            manifestDigest: "digest-local", macImportReceipt: nil
        )
        try repository.save(local)
        let localKey = local.id.rawValue.uuidString.lowercased()
        try await queue.write { db in
            _ = try ConnectionSessionRecord
                .filter(key: localKey)
                .updateAll(db, [Column("metadataPendingPublish").set(to: true)])
        }

        var remoteSession = local
        remoteSession.requiresExtendedPIDFormat = false
        remoteSession.vehicle = nil
        remoteSession.vehicleUpdatedAt = nil
        transfer.manifestDigests = [local.id: "digest-local"]
        transfer.remoteMetadata = [ConnectionSessionCloudMetadata(session: remoteSession, manifestDigest: "digest-local")]

        try await useCase.execute(accountIdentifier: "acc", uploadsPendingSessions: false)

        XCTAssertEqual(transfer.publishedMetadata.count, 1)
        XCTAssertEqual(transfer.publishedMetadata.first?.session.requiresExtendedPIDFormat, true)
        XCTAssertTrue(try repository.pendingMetadataPublishSessionIDs(for: "acc").isEmpty)
    }

    /// `v3` 修復再公開対象セッションでローカルとリモートの Manifest Digest が一致しない場合は `.integrityConflict` を送出します。
    ///
    /// 責務: 不整合な Manifest を検知した際に概要を誤上書きせず即座に競合エラーを送出することを確認します。
    func testDigestMismatchDuringV3RepairPublishThrowsIntegrityConflict() async throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let transfer = ExtendedSyncTransferSpy()
        let useCase = SynchronizeConnectionSessionsUseCase(
            sessionRepository: repository,
            rawLogRepository: repository,
            sessionErasureRepository: repository,
            transferRepository: transfer,
            role: .iPhone
        )

        var local = ConnectionSession(
            accountIdentifier: "acc",
            startedAt: Date(timeIntervalSince1970: 100),
            requiresExtendedPIDFormat: true
        )
        local.endedAt = Date(timeIntervalSince1970: 140)
        local.endReason = .userDisconnected
        local.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 1, byteCount: 2, localState: .removed, cloudState: .uploaded,
            manifestDigest: "digest-local", macImportReceipt: nil
        )
        try repository.save(local)

        var remoteSession = local
        remoteSession.requiresExtendedPIDFormat = false
        transfer.manifestDigests = [local.id: "digest-other"]
        transfer.remoteMetadata = [ConnectionSessionCloudMetadata(session: remoteSession, manifestDigest: "digest-other")]

        do {
            try await useCase.execute(accountIdentifier: "acc", uploadsPendingSessions: false)
            XCTFail("Digest 不一致で integrityConflict が送出されませんでした")
        } catch let error as ConnectionSessionRepositoryError {
            XCTAssertEqual(error, .integrityConflict)
        }
        XCTAssertTrue(transfer.publishedMetadata.isEmpty)
    }

    /// 拡張 PID Raw 行を挿入し、親セッションの `requiresExtendedPIDFormat` を意図的に `0` へ設定します。
    ///
    /// 責務: 過去バグで `false` 保存された `pending` セッションの再現データを作成します。
    private static func insertExtendedRawAndClearFlag(sessionID: ConnectionSessionID, in queue: DatabaseQueue) throws {
        let key = sessionID.rawValue.uuidString.lowercased()
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO connection_session_raw_logs
                    (sessionID, sequence, observedAt, batchElapsedNanoseconds, service, pid, header, payload)
                    VALUES (?, 0, '2026-01-01 00:00:00.000', 100, 34, 4137, 1968, x'0102')
                    """,
                arguments: [key]
            )
            _ = try ConnectionSessionRecord
                .filter(key: key)
                .updateAll(db, [
                    Column("rawRecordCount").set(to: 1),
                    Column("rawByteCount").set(to: 2),
                    Column("localRawState").set(to: "available"),
                    Column("cloudSyncState").set(to: "pending"),
                    Column("requiresExtendedPIDFormat").set(to: false),
                ])
        }
    }

    /// DB 上の `requiresExtendedPIDFormat` 生値を取得します。
    ///
    /// 責務: 読込補正を経由せず SQLite テーブルの実保存フラグを確認します。
    private static func storedExtendedFlag(for sessionID: ConnectionSessionID, in queue: DatabaseQueue) throws -> Bool {
        let key = sessionID.rawValue.uuidString.lowercased()
        let record = try XCTUnwrap(try queue.read { try ConnectionSessionRecord.fetchOne($0, key: key) })
        return record.requiresExtendedPIDFormat
    }
}

/// 拡張 PID 同期テスト向けの CloudKit 転送境界スパイです。
@MainActor
private final class ExtendedSyncTransferSpy: ConnectionSessionTransferRepository {
    /// リモート上に存在する Manifest 辞書です。
    var manifestDigests: [ConnectionSessionID: String] = [:]
    /// リモート上に存在するセッション概要配列です。
    var remoteMetadata: [ConnectionSessionCloudMetadata] = []
    /// アップロードされた転送パッケージ一覧です。
    private(set) var uploadedPackages: [ConnectionSessionTransferPackage] = []
    /// 公開されたセッション概要一覧です。
    private(set) var publishedMetadata: [ConnectionSessionCloudMetadata] = []

    /// 転送パッケージを記録し固定 Digest を返します。
    ///
    /// 責務: アップロード内容（形式・フラグ・エントリ）を検証可能にします。
    func upload(_ package: ConnectionSessionTransferPackage, for accountIdentifier: String) async throws -> String {
        uploadedPackages.append(package)
        let digest = "uploaded-\(package.sessionID.rawValue.uuidString)"
        manifestDigests[package.sessionID] = digest
        return digest
    }

    /// テスト対象外の全件ダウンロード要求に空配列を返します。
    ///
    /// 責務: プロトコル要件を満たします。
    func downloadTransfers(for accountIdentifier: String) async throws -> [VerifiedConnectionSessionTransfer] { [] }

    /// 公開されたセッション概要を記録しリモート状態へ反映します。
    ///
    /// 責務: `publishMetadata` の呼び出し回数と内容を検証可能にします。
    func publishMetadata(_ metadata: ConnectionSessionCloudMetadata, for accountIdentifier: String) async throws {
        publishedMetadata.append(metadata)
        remoteMetadata.removeAll { $0.session.id == metadata.session.id }
        remoteMetadata.append(metadata)
    }

    /// リモートのセッション概要を返します。
    ///
    /// 責務: 既公開メタデータとの比較用データを供給します。
    func downloadMetadata(for accountIdentifier: String) async throws -> [ConnectionSessionCloudMetadata] { remoteMetadata }

    /// リモートの Manifest 辞書を返します。
    ///
    /// 責務: 実在 Manifest との整合検証用データを供給します。
    func downloadTransferManifests(for accountIdentifier: String) async throws -> [ConnectionSessionID: String] { manifestDigests }

    /// テスト対象外の Mac 受領証公開を受理します。
    ///
    /// 責務: プロトコル要件を満たします。
    func publishMacReceipt(_ receipt: ConnectionSessionMacImportReceipt, sessionID: ConnectionSessionID, for accountIdentifier: String) async throws {}

    /// テスト対象外の Mac 受領証一覧に空配列を返します。
    ///
    /// 責務: プロトコル要件を満たします。
    func downloadMacReceipts(for accountIdentifier: String) async throws -> [(ConnectionSessionID, ConnectionSessionMacImportReceipt)] { [] }

    /// 削除済みセッション集合として空集合を返します。
    ///
    /// 責務: プロトコル要件を満たします。
    func deletedSessionIDs(for accountIdentifier: String) async throws -> Set<ConnectionSessionID> { [] }

    /// テスト対象外の単一削除を受理します。
    ///
    /// 責務: プロトコル要件を満たします。
    func deleteSession(_ sessionID: ConnectionSessionID, for accountIdentifier: String) async throws {}

    /// テスト対象外の全削除を受理します。
    ///
    /// 責務: プロトコル要件を満たします。
    func deleteAll(for accountIdentifier: String) async throws {}
}
