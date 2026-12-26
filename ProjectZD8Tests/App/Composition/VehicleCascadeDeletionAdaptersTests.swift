import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleCascadeDeletionAdapters` の整備削除順序、PID 設定削除、3 者アカウント消去を検証します。
@MainActor
final class VehicleCascadeDeletionAdaptersTests: XCTestCase {
    private enum StubError: Error, Equatable {
        case remoteSaveFailed
        case photoDeleteFailed
        case deletionBlocked
        case pidDeleteFailed
    }

    /// 整備カスケード削除が「remote/local 統合 → カタログ確定保存 → 写真削除 → ローカル反映」の順序を厳守し、
    /// ローカル 0 件・リモート有効記録ありでも見逃さず削除し、他車両の写真を保持することを検証します。
    ///
    /// 責務: 実行順序、画像剥離、共有写真の保護、他車両写真バイナリ復元を確認します。
    func testMaintenanceDeletionExecutesSafeOrderAndPreservesOtherVehiclesPhotos() async throws {
        let targetVehicle = VehicleID()
        let otherVehicle = VehicleID()
        let targetPhoto = MaintenancePhoto(id: UUID(), data: Data([0xAA]), caption: "target")
        let sharedPhotoID = UUID()
        let sharedPhotoRemote = MaintenancePhoto(id: sharedPhotoID, data: Data(), caption: "shared")
        let sharedPhotoLocal = MaintenancePhoto(id: sharedPhotoID, data: Data([0xBB]), caption: "shared")
        let otherPhoto = MaintenancePhoto(id: UUID(), data: Data([0xCC]), caption: "other")

        let targetRemoteOnly = MaintenanceRecord(
            vehicleID: targetVehicle,
            title: "Remote Target",
            photos: [targetPhoto, sharedPhotoRemote],
            updatedAt: Date(timeIntervalSince1970: 100)
        )
        let otherRecordLocal = MaintenanceRecord(
            vehicleID: otherVehicle,
            title: "Other Local",
            photos: [sharedPhotoLocal, otherPhoto],
            updatedAt: Date(timeIntervalSince1970: 120)
        )
        let otherRecordRemote = MaintenanceRecord(
            vehicleID: otherVehicle,
            title: "Other Local",
            photos: [sharedPhotoRemote, MaintenancePhoto(id: otherPhoto.id, data: Data(), caption: "other")],
            updatedAt: Date(timeIntervalSince1970: 120)
        )
        let staleDeletedOther = MaintenanceRecord(
            vehicleID: otherVehicle,
            title: "Already Deleted Other",
            photos: [MaintenancePhoto(id: targetPhoto.id, data: Data([0xDD]), caption: "stale")],
            updatedAt: Date(timeIntervalSince1970: 130),
            deletedAt: Date(timeIntervalSince1970: 130)
        )

        let log = CascadeEventLog()
        let localRepo = CascadeMaintenanceRecordRepoSpy(stored: [otherRecordLocal, staleDeletedOther], log: log)
        let remoteStore = CascadeMaintenanceRemoteSpy(remote: [targetRemoteOnly, otherRecordRemote], log: log)
        let photoStore = CascadeMaintenancePhotoSpy(log: log)

        let adapter = VehicleCascadeDeletionAdapters.makeMaintenanceDeletion(
            localRepository: localRepo,
            remoteStore: remoteStore,
            photoStore: photoStore
        )
        let deletedAt = Date(timeIntervalSince1970: 500)
        try await adapter.deleteMaintenanceRecords(forVehicleID: targetVehicle, accountIdentifier: "acc", deletedAt: deletedAt)

        XCTAssertEqual(log.events.suffix(3), ["remote.saveCatalog", "photo.deletePhotos", "local.replaceAll"])
        XCTAssertTrue(log.events.prefix(2).contains("remote.fetch"))
        XCTAssertTrue(log.events.prefix(2).contains("local.records"))
        XCTAssertEqual(photoStore.deletedPhotoIDs, [[targetPhoto.id]])

        let savedTarget = try XCTUnwrap(remoteStore.savedRecords.first(where: { $0.id == targetRemoteOnly.id }))
        XCTAssertEqual(savedTarget.deletedAt, deletedAt)
        XCTAssertTrue(savedTarget.photos.isEmpty)
        let savedOther = try XCTUnwrap(remoteStore.savedRecords.first(where: { $0.id == otherRecordLocal.id }))
        XCTAssertTrue(savedOther.photos.allSatisfy { !$0.hasImageData })

        let localOther = try XCTUnwrap(localRepo.replacedRecords.first(where: { $0.id == otherRecordLocal.id }))
        XCTAssertEqual(localOther.photos.map(\.data), [Data([0xBB]), Data([0xCC])])
    }

    /// `saveRecords` または `deletePhotos` が失敗したとき、後続の写真削除やローカル `replaceAll` を一切実行しないことを検証します。
    ///
    /// 責務: ネットワーク障害時にローカル記録や写真バイナリが先行破壊されない安全性を確認します。
    func testMaintenanceDeletionAbortsBeforePhotoOrLocalMutationOnFailure() async {
        let targetVehicle = VehicleID()
        let photo = MaintenancePhoto(id: UUID(), data: Data([0x01]))
        let record = MaintenanceRecord(vehicleID: targetVehicle, title: "Oil", photos: [photo])

        // 1. saveRecords 失敗
        let local1 = CascadeMaintenanceRecordRepoSpy(stored: [record])
        let remote1 = CascadeMaintenanceRemoteSpy(remote: [])
        remote1.saveError = StubError.remoteSaveFailed
        let photo1 = CascadeMaintenancePhotoSpy()
        let adapter1 = VehicleCascadeDeletionAdapters.makeMaintenanceDeletion(
            localRepository: local1,
            remoteStore: remote1,
            photoStore: photo1
        )
        do {
            try await adapter1.deleteMaintenanceRecords(forVehicleID: targetVehicle, accountIdentifier: "acc", deletedAt: Date())
            XCTFail("saveRecords 失敗が伝播する必要があります")
        } catch {
            XCTAssertEqual(error as? StubError, .remoteSaveFailed)
        }
        XCTAssertTrue(photo1.deletedPhotoIDs.isEmpty)
        XCTAssertTrue(local1.replacedRecords.isEmpty)

        // 2. deletePhotos 失敗
        let local2 = CascadeMaintenanceRecordRepoSpy(stored: [record])
        let remote2 = CascadeMaintenanceRemoteSpy(remote: [])
        let photo2 = CascadeMaintenancePhotoSpy()
        photo2.deleteError = StubError.photoDeleteFailed
        let adapter2 = VehicleCascadeDeletionAdapters.makeMaintenanceDeletion(
            localRepository: local2,
            remoteStore: remote2,
            photoStore: photo2
        )
        do {
            try await adapter2.deleteMaintenanceRecords(forVehicleID: targetVehicle, accountIdentifier: "acc", deletedAt: Date())
            XCTFail("deletePhotos 失敗が伝播する必要があります")
        } catch {
            XCTAssertEqual(error as? StubError, .photoDeleteFailed)
        }
        XCTAssertTrue(local2.replacedRecords.isEmpty)
    }

    /// `saveCatalog` の楽観ロック競合時に再取得・再統合して最大 3 回までリトライし、超過時は `.conflict` を送出することを検証します。
    ///
    /// 責務: 競合解消時の最新カタログ引き継ぎとリトライ上限超過時のエラー伝播を確認します。
    func testMaintenanceDeletionRetriesOnOptimisticLockConflictUpToLimit() async throws {
        let targetVehicle = VehicleID()
        let otherVehicle = VehicleID()
        let targetRecord = MaintenanceRecord(vehicleID: targetVehicle, title: "Target", updatedAt: Date(timeIntervalSince1970: 100))
        let remoteOther = MaintenanceRecord(vehicleID: otherVehicle, title: "Concurrent Remote", updatedAt: Date(timeIntervalSince1970: 200))

        // 2 回競合 → 3 回目で成功（他端末が追加した別車両の記録を取りこぼさず保持）
        let local1 = CascadeMaintenanceRecordRepoSpy(stored: [targetRecord])
        let remote1 = CascadeMaintenanceRemoteSpy(remote: [], changeTag: "tag-0")
        remote1.remainingConflicts = 2
        remote1.onSaveConflict = {
            remote1.remote = [remoteOther]
            remote1.changeTag = "tag-concurrent"
        }
        let adapter1 = VehicleCascadeDeletionAdapters.makeMaintenanceDeletion(
            localRepository: local1,
            remoteStore: remote1,
            photoStore: CascadeMaintenancePhotoSpy()
        )
        try await adapter1.deleteMaintenanceRecords(
            forVehicleID: targetVehicle,
            accountIdentifier: "acc",
            deletedAt: Date(timeIntervalSince1970: 500)
        )
        XCTAssertEqual(remote1.saveCallCount, 3)
        XCTAssertTrue(remote1.savedRecords.contains(where: { $0.id == remoteOther.id && $0.deletedAt == nil }))
        XCTAssertTrue(local1.replacedRecords.contains(where: { $0.id == targetRecord.id && $0.deletedAt != nil }))

        // 3 回すべて競合した場合は .conflict を送出し、ローカルは更新しない
        let local2 = CascadeMaintenanceRecordRepoSpy(stored: [targetRecord])
        let remote2 = CascadeMaintenanceRemoteSpy(remote: [], changeTag: "tag-0")
        remote2.remainingConflicts = 3
        let photo2 = CascadeMaintenancePhotoSpy()
        let adapter2 = VehicleCascadeDeletionAdapters.makeMaintenanceDeletion(
            localRepository: local2,
            remoteStore: remote2,
            photoStore: photo2
        )
        do {
            try await adapter2.deleteMaintenanceRecords(forVehicleID: targetVehicle, accountIdentifier: "acc", deletedAt: Date())
            XCTFail("3 回競合超過は conflict を送出する必要があります")
        } catch {
            XCTAssertEqual(error as? MaintenanceRemoteStoreError, .conflict)
        }
        XCTAssertEqual(remote2.saveCallCount, 3)
        XCTAssertTrue(photo2.deletedPhotoIDs.isEmpty)
        XCTAssertTrue(local2.replacedRecords.isEmpty)
    }

    /// 対象車両に有効な整備記録がない場合やアカウント削除チェック失敗時は早期終了することを検証します。
    ///
    /// 責務: 既削除レコードのみ／他車両のみの場合の無操作および削除チェック失敗の伝播を確認します。
    func testMaintenanceDeletionNoOpsWhenNoActiveRecordsAndStopsOnAccountDeletionCheck() async throws {
        let targetVehicle = VehicleID()
        let alreadyDeleted = MaintenanceRecord(
            vehicleID: targetVehicle,
            title: "Deleted",
            deletedAt: Date(timeIntervalSince1970: 10)
        )
        let local = CascadeMaintenanceRecordRepoSpy(stored: [alreadyDeleted])
        let remote = CascadeMaintenanceRemoteSpy(remote: [])
        let photo = CascadeMaintenancePhotoSpy()
        let adapter = VehicleCascadeDeletionAdapters.makeMaintenanceDeletion(
            localRepository: local,
            remoteStore: remote,
            photoStore: photo
        )
        try await adapter.deleteMaintenanceRecords(forVehicleID: targetVehicle, accountIdentifier: "acc", deletedAt: Date())
        XCTAssertTrue(remote.savedRecords.isEmpty)
        XCTAssertTrue(photo.deletedPhotoIDs.isEmpty)
        XCTAssertTrue(local.replacedRecords.isEmpty)

        let blockedAdapter = VehicleCascadeDeletionAdapters.makeMaintenanceDeletion(
            localRepository: local,
            remoteStore: remote,
            photoStore: photo,
            accountDeletionCheck: { _ in throw StubError.deletionBlocked }
        )
        do {
            try await blockedAdapter.deleteMaintenanceRecords(forVehicleID: targetVehicle, accountIdentifier: "acc", deletedAt: Date())
            XCTFail("削除チェック失敗が伝播する必要があります")
        } catch {
            XCTAssertEqual(error as? StubError, .deletionBlocked)
        }
    }

    /// `VehiclePIDCapabilityCascadeDeletionAdapter` が対象車両 ID 配列で消去境界を呼び出し、エラーを伝播することを検証します。
    ///
    /// 責務: 車両別 PID 設定のカスケード削除アダプター契約を確認します。
    func testPIDCapabilityDeletionAdapterForwardsVehicleIDAndPropagatesError() throws {
        let spy = CascadePIDCapabilityErasureSpy()
        let adapter = VehicleCascadeDeletionAdapters.makePIDCapabilityDeletion(repository: spy)
        let id = VehicleID()

        try adapter.deleteCapabilities(for: id)
        XCTAssertEqual(spy.deletedVehicleIDs, [[id]])

        spy.deleteError = StubError.pidDeleteFailed
        XCTAssertThrowsError(try adapter.deleteCapabilities(for: id)) { error in
            XCTAssertEqual(error as? StubError, .pidDeleteFailed)
        }
    }

    /// `AccountVehicleDataEraserAdapter` が CloudKit・GRDB（墓石含む）・旧キャッシュの 3 者を統合収集・消去し、
    /// DB 利用不能時に `throw` することを検証します。
    ///
    /// 責務: 3 者消去の完全性と DB 利用不能時の明示的失敗送出を確認します。
    func testAccountVehicleDataEraserAdapterErasesAllThreeSourcesAndThrowsWhenDBUnavailable() async throws {
        let grdb = try GRDBVehicleRepository(databaseQueue: DatabaseQueue())
        let remote = CascadeVehicleRemoteSpy()
        let legacy = CascadeLegacyVehicleStoreSpy()

        let active = VehicleProfile(vin: "VIN-ACTIVE", name: "Active")
        let tombstone = VehicleProfile(vin: "VIN-TOMB", name: "Tomb", deletedAt: Date(timeIntervalSince1970: 100))
        let legacyOnly = VehicleProfile(vin: "VIN-LEG", name: "Legacy")
        try await grdb.saveVehicle(active, for: "acc")
        try await grdb.saveVehicle(tombstone, for: "acc")
        legacy.vehicles = [active, legacyOnly]

        let adapter = VehicleCascadeDeletionAdapters.makeAccountVehicleDataEraser(
            localRepository: grdb,
            remoteStore: remote,
            legacyStore: legacy
        )

        let ids = try await adapter.localVehicleIDs(for: "acc")
        XCTAssertEqual(Set(ids), [active.id, tombstone.id, legacyOnly.id])
        XCTAssertEqual(ids.count, 3)

        try await adapter.deleteAllVehicleData(for: "acc")
        XCTAssertEqual(remote.deletedAccounts, ["acc"])

        try await adapter.removeLocalVehicleCache(for: "acc")
        let remainingAfterRemove = try await grdb.allVehiclesIncludingDeleted(for: "acc")
        XCTAssertTrue(remainingAfterRemove.isEmpty)
        XCTAssertEqual(legacy.clearedAccounts, ["acc"])

        // DB 利用不能時は必ず throw し、旧キャッシュも誤って消さない
        let legacyUnavailable = CascadeLegacyVehicleStoreSpy()
        legacyUnavailable.vehicles = [legacyOnly]
        let unavailableAdapter = VehicleCascadeDeletionAdapters.makeAccountVehicleDataEraser(
            localRepository: UnavailableVehicleRepository(),
            remoteStore: remote,
            legacyStore: legacyUnavailable
        )
        do {
            _ = try await unavailableAdapter.localVehicleIDs(for: "acc")
            XCTFail("localVehicleIDs は unavailable を送出する必要があります")
        } catch {
            XCTAssertEqual(error as? VehicleRepositoryError, .unavailable)
        }
        do {
            try await unavailableAdapter.removeLocalVehicleCache(for: "acc")
            XCTFail("removeLocalVehicleCache は unavailable を送出する必要があります")
        } catch {
            XCTAssertEqual(error as? VehicleRepositoryError, .unavailable)
        }
        XCTAssertTrue(legacyUnavailable.clearedAccounts.isEmpty)
    }

    /// `makeCustomOBDPIDDeletion` が実 GRDB 上で対象車両の独自PIDと未送信アウトボックスのみを削除し、
    /// `vehicleID == nil` の共通定義・他車両・他アカウントを保持することと、DB 不在時は `Unavailable*` を返すことを検証します。
    ///
    /// 責務: 車両固有削除・共通定義保持・アカウント境界・DB障害フォールバックを確認します。
    func testCustomOBDPIDDeletionPreservesSharedAndOtherAccountsAndFallsBackWhenUnavailable() throws {
        let queue = try DatabaseQueue()
        let database = ApplicationDatabaseConnection(openDatabaseQueue: { queue })
        let customRepo = try GRDBCustomOBDPIDDefinitionRepository(databaseQueue: queue)
        let cacheRepo = try GRDBCommunityPIDCacheRepository(databaseQueue: queue)
        let vehicleA = VehicleID()
        let vehicleB = VehicleID()
        let now = Date(timeIntervalSince1970: 1_000)

        let defVehicleA = makeCustomPID(account: "acc-a", vehicleID: vehicleA, pid: 0x1029, name: "VehicleA", at: now)
        let defShared = makeCustomPID(account: "acc-a", vehicleID: nil, pid: 0x1030, name: "Shared", at: now)
        let defVehicleB = makeCustomPID(account: "acc-a", vehicleID: vehicleB, pid: 0x1031, name: "VehicleB", at: now)
        let defOtherAcc = makeCustomPID(account: "acc-b", vehicleID: vehicleA, pid: 0x1032, name: "OtherAcc", at: now)
        for def in [defVehicleA, defShared, defVehicleB, defOtherAcc] {
            try customRepo.upsert(def)
        }
        let outboxA = makeOutboxEntry(account: "acc-a", customPIDID: defVehicleA.id, at: now)
        let outboxShared = makeOutboxEntry(account: "acc-a", customPIDID: defShared.id, at: now)
        try cacheRepo.enqueueOutboxEntry(outboxA)
        try cacheRepo.enqueueOutboxEntry(outboxShared)

        let deletionPort = VehicleCascadeDeletionAdapters.makeCustomOBDPIDDeletion(database: database)
        XCTAssertTrue(deletionPort is GRDBCustomOBDPIDDefinitionRepository)
        try deletionPort.deleteAll(forVehicleID: vehicleA, accountIdentifier: "acc-a")

        XCTAssertNil(try customRepo.definition(id: defVehicleA.id, for: "acc-a"))
        XCTAssertEqual(try customRepo.activeDefinitions(for: "acc-a").map(\.id).sorted { $0.uuidString < $1.uuidString },
                       [defShared.id, defVehicleB.id].sorted { $0.uuidString < $1.uuidString })
        XCTAssertEqual(try customRepo.definition(id: defOtherAcc.id, for: "acc-b")?.id, defOtherAcc.id)
        XCTAssertEqual(try cacheRepo.pendingOutboxEntries(for: "acc-a").map(\.id), [outboxShared.id])

        let spy = ProductDatabasePreparationDiagnosticsSpy()
        let failingDB = ApplicationDatabaseConnection(openDatabaseQueue: { throw StubError.pidDeleteFailed })
        let unavailable = VehicleCascadeDeletionAdapters.makeCustomOBDPIDDeletion(
            database: failingDB,
            repositoryFactory: ProductDatabaseRepositoryFactory(diagnostics: spy)
        )
        XCTAssertTrue(unavailable is UnavailableCustomOBDPIDDefinitionRepository)
        XCTAssertEqual(spy.entries.map(\.storage), [.obdPIDDefinitions])
        XCTAssertThrowsError(try unavailable.deleteAll(forVehicleID: vehicleA, accountIdentifier: "acc-a"))
    }

    /// `makePIDDiscoverySnapshotDeletion` が実 GRDB 上で対象車両のスナップショットのみ削除し、
    /// 他車両・他アカウントを保持することと、DB 不在時は `Unavailable*` を返すことを検証します。
    ///
    /// 責務: 探索スナップショットのカスケード削除スコープ分離と障害フォールバックを確認します。
    func testPIDDiscoverySnapshotDeletionIsolatesScopeAndFallsBackWhenUnavailable() throws {
        let queue = try DatabaseQueue()
        let database = ApplicationDatabaseConnection(openDatabaseQueue: { queue })
        let snapshotRepo = try GRDBPIDDiscoverySnapshotRepository(databaseQueue: queue)
        let vehicleA = VehicleID()
        let vehicleB = VehicleID()
        let fixedNow = Date(timeIntervalSince1970: 1_700_000_000)
        let candidateA = PIDDiscoveryCandidate(
            service: 0x22, pid: 0x1029, header: 0x7B0, distinctValueCount: 2, changeCount: 3, sampleCount: 4, latestHexPayload: [0x10], lastObservedAt: fixedNow
        )
        let candidateB = PIDDiscoveryCandidate(
            service: 0x22, pid: 0x1030, header: 0x7B0, distinctValueCount: 1, changeCount: 0, sampleCount: 2, latestHexPayload: [0x20], lastObservedAt: fixedNow
        )
        try snapshotRepo.saveSnapshot([candidateA], for: "acc-a", vehicleID: vehicleA)
        try snapshotRepo.saveSnapshot([candidateB], for: "acc-a", vehicleID: vehicleB)
        try snapshotRepo.saveSnapshot([candidateA], for: "acc-b", vehicleID: vehicleA)

        let deletionPort = VehicleCascadeDeletionAdapters.makePIDDiscoverySnapshotDeletion(database: database)
        XCTAssertTrue(deletionPort is GRDBPIDDiscoverySnapshotRepository)
        try deletionPort.deleteAll(forVehicleID: vehicleA, accountIdentifier: "acc-a")

        XCTAssertTrue(try snapshotRepo.candidates(for: "acc-a", vehicleID: vehicleA).isEmpty)
        XCTAssertEqual(try snapshotRepo.candidates(for: "acc-a", vehicleID: vehicleB), [candidateB])
        XCTAssertEqual(try snapshotRepo.candidates(for: "acc-b", vehicleID: vehicleA), [candidateA])

        let spy = ProductDatabasePreparationDiagnosticsSpy()
        let failingDB = ApplicationDatabaseConnection(openDatabaseQueue: { throw StubError.pidDeleteFailed })
        let unavailable = VehicleCascadeDeletionAdapters.makePIDDiscoverySnapshotDeletion(
            database: failingDB,
            repositoryFactory: ProductDatabaseRepositoryFactory(diagnostics: spy)
        )
        XCTAssertTrue(unavailable is UnavailablePIDDiscoverySnapshotRepository)
        XCTAssertEqual(spy.entries.map(\.storage), [.obdPIDDefinitions])
        XCTAssertThrowsError(try unavailable.deleteAll(forVehicleID: vehicleA, accountIdentifier: "acc-a"))
    }

    /// `VehicleManagementModelComposition` が実カスケード境界を `DeleteVehicleWithSessionsUseCase` へ接続し、
    /// 進行中セッション拒否および終了済み車両の完全カスケード削除が動作することを検証します。
    ///
    /// 責務: `makeDeleteVehicleWithSessionsUseCase` 配線実在性、直列化実行、および実 GRDB 一括削除を確認します。
    func testVehicleManagementModelCompositionCascadeDeletionWiringAndExecution() async throws {
        let queue = try DatabaseQueue()
        let database = ApplicationDatabaseConnection(openDatabaseQueue: { queue })
        let vehicleRepo = try GRDBVehicleRepository(databaseQueue: queue)
        let sessionRepo = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let capRepo = try GRDBVehiclePIDCapabilityRepository(databaseQueue: queue)
        let defRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
        let customRepo = try GRDBCustomOBDPIDDefinitionRepository(databaseQueue: queue)
        let snapshotRepo = try GRDBPIDDiscoverySnapshotRepository(databaseQueue: queue)
        let maintenanceRepo = try GRDBMaintenanceRecordRepository(databaseQueue: queue)

        let vehicleA = VehicleProfile(vin: "JF1ZD8A11P9000001", name: "BRZ-A")
        let now = Date(timeIntervalSince1970: 1_000)
        try await vehicleRepo.saveVehicle(vehicleA, for: "acc-a")
        try customRepo.upsert(makeCustomPID(account: "acc-a", vehicleID: vehicleA.id, pid: 0x1029, name: "VA", at: now))
        try customRepo.upsert(makeCustomPID(account: "acc-a", vehicleID: nil, pid: 0x1030, name: "Shared", at: now))
        let cand = PIDDiscoveryCandidate(
            service: 0x22, pid: 0x1029, header: 0x7B0, distinctValueCount: 2, changeCount: 1, sampleCount: 2, latestHexPayload: [0x01]
        )
        try snapshotRepo.saveSnapshot([cand], for: "acc-a", vehicleID: vehicleA.id)

        var syncEntered = false
        let model = makeComposedVehicleModel(
            database: database, vehicleRepo: vehicleRepo, sessionRepo: sessionRepo,
            capRepo: capRepo, defRepo: defRepo, onSyncOp: { syncEntered = true }
        )
        let wiredUseCase = try XCTUnwrap(model.persistenceFlow.deleteVehicleWithSessions)
        let mirrorChildren = Dictionary(uniqueKeysWithValues: Mirror(reflecting: wiredUseCase).children.compactMap { c in
            c.label.map { ($0, c.value) }
        })
        XCTAssertTrue(mirrorChildren["customOBDPIDDefinitionRepository"] is GRDBCustomOBDPIDDefinitionRepository)
        XCTAssertTrue(mirrorChildren["pidDiscoverySnapshotRepository"] is GRDBPIDDiscoverySnapshotRepository)

        let sessionVehicle = ConnectionSessionVehicle(id: vehicleA.id, name: "BRZ-A", displayIdentifier: "vin")
        let activeSession = ConnectionSession(accountIdentifier: "acc-a", vehicle: sessionVehicle)
        try sessionRepo.save(activeSession)
        let activeOutcome = await model.persistenceFlow.executeDelete(vehicleA.id, accountIdentifier: "acc-a")
        if case .activeSession = activeOutcome { } else { XCTFail("Expected .activeSession, got \(activeOutcome)") }
        XCTAssertTrue(syncEntered)
        XCTAssertEqual(try customRepo.activeDefinitions(for: "acc-a", vehicleID: vehicleA.id, includeShared: false).count, 1)

        try sessionRepo.deleteSession(activeSession.id, for: "acc-a")
        var ended = ConnectionSession(accountIdentifier: "acc-a", vehicle: sessionVehicle)
        ended.endedAt = now
        ended.endReason = .userDisconnected
        try sessionRepo.save(ended)
        let initialCap = VehiclePIDCapability(
            vehicleID: vehicleA.id, request: OBDPIDRequest(service: 0x01, pid: 0x0C), isCollectionEnabled: true, discoveredAt: now
        )
        try capRepo.insertInitial([initialCap], for: vehicleA.id)
        try await maintenanceRepo.save(MaintenanceRecord(vehicleID: vehicleA.id, title: "Oil", updatedAt: now), for: "acc-a")

        let cascadeUseCase = DeleteVehicleWithSessionsUseCase(
            sessionRepository: sessionRepo, localSessionErasureRepository: sessionRepo,
            sessionTransferRepository: ConnectionSessionTransferRepositoryFake(), vehicleRepository: vehicleRepo,
            maintenanceCascadeDeletion: VehicleCascadeDeletionAdapters.makeMaintenanceDeletion(
                localRepository: maintenanceRepo, remoteStore: CascadeMaintenanceRemoteSpy(remote: []), photoStore: CascadeMaintenancePhotoSpy()
            ),
            pidCapabilityDeletion: VehicleCascadeDeletionAdapters.makePIDCapabilityDeletion(repository: capRepo),
            customOBDPIDDefinitionRepository: VehicleCascadeDeletionAdapters.makeCustomOBDPIDDeletion(database: database),
            pidDiscoverySnapshotRepository: VehicleCascadeDeletionAdapters.makePIDDiscoverySnapshotDeletion(database: database)
        )
        try await cascadeUseCase.execute(vehicleID: vehicleA.id, accountIdentifier: "acc-a")

        XCTAssertTrue(try sessionRepo.sessions(for: "acc-a").isEmpty)
        XCTAssertTrue(try capRepo.capabilities(for: vehicleA.id).isEmpty)
        XCTAssertTrue(try customRepo.activeDefinitions(for: "acc-a", vehicleID: vehicleA.id, includeShared: false).isEmpty)
        XCTAssertEqual(try customRepo.activeDefinitions(for: "acc-a").count, 1)
        XCTAssertTrue(try snapshotRepo.candidates(for: "acc-a", vehicleID: vehicleA.id).isEmpty)
        let remainingVehicles = try await vehicleRepo.loadVehicles(for: "acc-a")
        XCTAssertTrue(remainingVehicles.isEmpty)
        let maintenanceRecords = try await maintenanceRepo.records(for: "acc-a")
        XCTAssertNotNil(maintenanceRecords.first?.deletedAt)
    }

    private func makeComposedVehicleModel(
        database: ApplicationDatabaseConnection, vehicleRepo: GRDBVehicleRepository,
        sessionRepo: GRDBConnectionSessionRepository, capRepo: GRDBVehiclePIDCapabilityRepository,
        defRepo: GRDBOBDPIDDefinitionRepository, onSyncOp: @escaping @MainActor () -> Void
    ) -> VehicleManagementModel {
        VehicleManagementModelComposition.makeModel(
            database: database, vehicleRepository: vehicleRepo, connectionSessionRepository: sessionRepo,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(
                identification: ScriptedVehicleIdentificationPort(result: .failure(VehicleIdentificationError.unavailable))
            ),
            pidCapabilityRepository: capRepo, pidDefinitionRepository: defRepo,
            localeProvider: { Locale(identifier: "ja_JP") },
            performSynchronizedHistoryOperation: { op in onSyncOp(); try await op() },
            vehicleSessionsDidDelete: {}, vehicleMaintenanceDidDelete: {},
            connectionVehicleDidResolve: { _, _, _ in }, unregisteredConnectionDidStart: { _, _ in },
            unregisteredConnectionVehicleDidRegister: { _ in }, registeredVehicleDidUpdate: { _ in },
            vehicleDidRegister: { _, _ in }, connectionIdentificationWillBegin: {}, connectionIdentificationDidEnd: {}
        )
    }

    private func makeCustomPID(account: String, vehicleID: VehicleID?, pid: UInt16, name: String, at date: Date) -> CustomOBDPIDDefinition {
        let def = CustomOBDPIDDefinition.makeLocalOBDPIDDefinition(
            service: 0x22, pid: pid, header: 0x7B0, responseHeader: 0x7B8, vehicleModelCode: "ZD8",
            requiredByteCount: 1, formula: "A", unit: "C", minimumValue: -40, maximumValue: 215, revision: 1
        )
        return CustomOBDPIDDefinition(accountIdentifier: account, vehicleID: vehicleID, definition: def, displayName: name, isDraft: false, updatedAt: date)
    }

    private func makeOutboxEntry(account: String, customPIDID: UUID, at date: Date) -> CommunityPIDOutboxEntry {
        CommunityPIDOutboxEntry(
            accountIdentifier: account, customPIDID: customPIDID, kind: .submission,
            submissionDigest: "d-\(customPIDID.uuidString)", recordName: "csub-\(customPIDID.uuidString.lowercased())",
            payloadData: Data([0x01]), status: .queued, createdAt: date, updatedAt: date
        )
    }
}
