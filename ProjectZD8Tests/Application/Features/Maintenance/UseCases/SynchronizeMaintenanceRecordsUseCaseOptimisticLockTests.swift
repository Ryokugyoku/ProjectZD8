import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SynchronizeMaintenanceRecordsUseCase` の楽観ロック競合リトライ・カタログ確定後物理削除・未変更スキップを検証します。
@MainActor
final class SynchronizeMaintenanceRecordsUseCaseOptimisticLockTests: XCTestCase {
    private typealias Fixture = MaintenancePhotoSyncFixture

    private enum StubError: Error, Equatable {
        case remoteSaveFailed
    }

    /// 記録と写真に変化がある同期では `saveCatalog → deletePhotos → replaceAll` の順序で実行されることを検証します。
    ///
    /// 責務: カタログ確定前の物理削除による不整合（Issue #44 ④）が解消されていることを確認します。
    func testSynchronizeDeletesObsoletePhotosOnlyAfterCatalogSaveAndBeforeLocalReplace() async throws {
        let removedPhotoID = UUID()
        let recordID = MaintenanceRecordID()
        let localRecord = Fixture.record(id: recordID, photos: [], updatedAt: 200)
        let remoteRecord = Fixture.record(id: recordID, photos: [Fixture.emptyPhoto(removedPhotoID)], updatedAt: 100)

        let events = EventTracker()
        let local = OrderTrackingRepositoryFake(records: [localRecord], tracker: events)
        let remote = OrderTrackingRemoteStoreFake(records: [remoteRecord], changeTag: "tag-1", tracker: events)
        let photoStore = OrderTrackingPhotoStoreFake(
            remotePhotos: [removedPhotoID: Data("old".utf8)],
            tracker: events
        )
        let useCase = SynchronizeMaintenanceRecordsUseCase(
            localRepository: local,
            remoteStore: remote,
            photoStore: photoStore
        )

        _ = try await useCase.execute(accountIdentifier: "acc")

        XCTAssertEqual(
            events.events,
            ["remote.fetch", "local.records", "remote.saveCatalog", "photo.deletePhotos", "local.replaceAll"]
        )
        XCTAssertEqual(remote.savedExpectedTags, ["tag-1"])
        XCTAssertEqual(photoStore.deletedIDs, [[removedPhotoID]])
    }

    /// `saveCatalog` が失敗した時は `deletePhotos` も `local.replaceAll` も呼ばれないことを検証します。
    ///
    /// 責務: カタログ確定前に写真が物理削除されない安全性を確認します。
    func testSaveCatalogFailureAbortsBeforePhotoDeletionAndLocalReplace() async {
        let removedPhotoID = UUID()
        let recordID = MaintenanceRecordID()
        let localRecord = Fixture.record(id: recordID, photos: [], updatedAt: 200)
        let remoteRecord = Fixture.record(id: recordID, photos: [Fixture.emptyPhoto(removedPhotoID)], updatedAt: 100)

        let events = EventTracker()
        let local = OrderTrackingRepositoryFake(records: [localRecord], tracker: events)
        let remote = OrderTrackingRemoteStoreFake(records: [remoteRecord], changeTag: "tag-1", tracker: events)
        remote.saveError = StubError.remoteSaveFailed
        let photoStore = OrderTrackingPhotoStoreFake(
            remotePhotos: [removedPhotoID: Data("old".utf8)],
            tracker: events
        )
        let useCase = SynchronizeMaintenanceRecordsUseCase(
            localRepository: local,
            remoteStore: remote,
            photoStore: photoStore
        )

        do {
            _ = try await useCase.execute(accountIdentifier: "acc")
            XCTFail("saveCatalog 失敗が伝播する必要があります")
        } catch {
            XCTAssertEqual(error as? StubError, .remoteSaveFailed)
        }

        XCTAssertTrue(photoStore.deletedIDs.isEmpty)
        XCTAssertEqual(local.replaceAllCount, 0)
        XCTAssertEqual(local.storedRecords, [localRecord])
    }

    /// `shouldSaveRemote == false` でも `deleteObsoletePhotos` と `localRepository.replaceAll` が実行されることを検証します。
    ///
    /// 責務: 遠隔側の削除墓石がローカルの写真付き記録に勝った経路と、画像バイト差異のみの経路の双方を確認します。
    func testSkipsSaveCatalogWhenUnchangedButStillDeletesObsoletePhotosAndReplacesLocal() async throws {
        // 1. 遠隔削除墓石がローカル古い写真付き記録に勝つ場合: catalogRecords == remote.records なので saveCatalog は不要
        let stalePhotoID = UUID()
        let id = MaintenanceRecordID()
        let localStale = Fixture.record(id: id, photos: [Fixture.photo(stalePhotoID, bytes: "stale")], updatedAt: 100)
        let remoteTombstone = Fixture.record(id: id, photos: [], updatedAt: 200, deletedAt: 200)

        let events1 = EventTracker()
        let local1 = OrderTrackingRepositoryFake(records: [localStale], tracker: events1)
        let remote1 = OrderTrackingRemoteStoreFake(records: [remoteTombstone], changeTag: "tag-tomb", tracker: events1)
        let photoStore1 = OrderTrackingPhotoStoreFake(
            remotePhotos: [stalePhotoID: Data("stale".utf8)],
            tracker: events1
        )
        let useCase1 = SynchronizeMaintenanceRecordsUseCase(
            localRepository: local1,
            remoteStore: remote1,
            photoStore: photoStore1
        )

        let visible1 = try await useCase1.execute(accountIdentifier: "acc")
        XCTAssertTrue(visible1.isEmpty)
        XCTAssertEqual(remote1.saveCallCount, 0)
        XCTAssertEqual(photoStore1.deletedIDs, [[stalePhotoID]])
        XCTAssertEqual(local1.replaceAllCount, 1)
        XCTAssertEqual(local1.storedRecords.first?.photos, [])
        XCTAssertNotNil(local1.storedRecords.first?.deletedAt)

        // 2. ローカルに画像バイトがあり遠隔カタログが空画像を持つ同一記録: strippingImages 比較で saveCatalog を抑止しつつ欠損写真は復旧する
        let missingPhotoID = UUID()
        let capturedAt = Date(timeIntervalSince1970: 5)
        let localPhoto = MaintenancePhoto(id: missingPhotoID, data: Data("img".utf8), caption: "same", capturedAt: capturedAt)
        let remotePhoto = MaintenancePhoto(id: missingPhotoID, data: Data(), caption: "same", capturedAt: capturedAt)
        let localWithBytes = Fixture.record(id: id, photos: [localPhoto], updatedAt: 100)
        var remoteEmptyPhoto = localWithBytes
        remoteEmptyPhoto.photos = [remotePhoto]

        let events2 = EventTracker()
        let local2 = OrderTrackingRepositoryFake(records: [localWithBytes], tracker: events2)
        let remote2 = OrderTrackingRemoteStoreFake(records: [remoteEmptyPhoto], changeTag: "tag-same", tracker: events2)
        let photoStore2 = OrderTrackingPhotoStoreFake(remotePhotos: [:], tracker: events2)
        let useCase2 = SynchronizeMaintenanceRecordsUseCase(
            localRepository: local2,
            remoteStore: remote2,
            photoStore: photoStore2
        )

        _ = try await useCase2.execute(accountIdentifier: "acc")
        XCTAssertEqual(remote2.saveCallCount, 0)
        XCTAssertEqual(photoStore2.uploadedIDs, [missingPhotoID])
        XCTAssertEqual(local2.replaceAllCount, 1)
    }

    /// 楽観ロック競合時に最新を再取得して最大 3 回リトライし、3 回超過時は `.conflict` を送出することを検証します。
    ///
    /// 責務: 競合リトライ中の物理削除抑止・最新カタログ統合・リトライ上限超過エラーを確認します。
    func testRetriesUpToThreeTimesOnConflictAndThrowsAfterLimit() async throws {
        let localRecord = Fixture.record(photos: [], updatedAt: 150)
        let concurrentRemote = Fixture.record(photos: [], updatedAt: 300)

        // 2 回競合 → 3 回目で成功
        let events1 = EventTracker()
        let local1 = OrderTrackingRepositoryFake(records: [localRecord], tracker: events1)
        let remote1 = OrderTrackingRemoteStoreFake(records: [], changeTag: nil, tracker: events1)
        remote1.remainingConflicts = 2
        remote1.onConflict = {
            remote1.storedRecords = [concurrentRemote]
            remote1.changeTag = "tag-concurrent-\(remote1.saveCallCount)"
        }
        let photoStore1 = OrderTrackingPhotoStoreFake(remotePhotos: [:], tracker: events1)
        let useCase1 = SynchronizeMaintenanceRecordsUseCase(
            localRepository: local1,
            remoteStore: remote1,
            photoStore: photoStore1
        )

        let visible = try await useCase1.execute(accountIdentifier: "acc")
        XCTAssertEqual(remote1.fetchCallCount, 3)
        XCTAssertEqual(remote1.saveCallCount, 3)
        XCTAssertEqual(remote1.savedExpectedTags, [nil, "tag-concurrent-1", "tag-concurrent-2"])
        XCTAssertEqual(Set(visible.map(\.id)), [localRecord.id, concurrentRemote.id])
        XCTAssertEqual(local1.replaceAllCount, 1)

        // 3 回すべて競合 → .conflict 送出、deletePhotos / replaceAll は未実行
        let removedID = UUID()
        let localWithRemoved = Fixture.record(id: MaintenanceRecordID(), photos: [], updatedAt: 200)
        let remoteWithOldPhoto = Fixture.record(id: localWithRemoved.id, photos: [Fixture.emptyPhoto(removedID)], updatedAt: 100)
        let events2 = EventTracker()
        let local2 = OrderTrackingRepositoryFake(records: [localWithRemoved], tracker: events2)
        let remote2 = OrderTrackingRemoteStoreFake(records: [remoteWithOldPhoto], changeTag: "tag-0", tracker: events2)
        remote2.remainingConflicts = 3
        let photoStore2 = OrderTrackingPhotoStoreFake(
            remotePhotos: [removedID: Data("old".utf8)],
            tracker: events2
        )
        let useCase2 = SynchronizeMaintenanceRecordsUseCase(
            localRepository: local2,
            remoteStore: remote2,
            photoStore: photoStore2
        )

        do {
            _ = try await useCase2.execute(accountIdentifier: "acc")
            XCTFail("3 回競合超過は MaintenanceRemoteStoreError.conflict を送出する必要があります")
        } catch {
            XCTAssertEqual(error as? MaintenanceRemoteStoreError, .conflict)
        }
        XCTAssertEqual(remote2.fetchCallCount, 3)
        XCTAssertEqual(remote2.saveCallCount, 3)
        XCTAssertTrue(photoStore2.deletedIDs.isEmpty)
        XCTAssertEqual(local2.replaceAllCount, 0)
    }
}

private final class EventTracker: @unchecked Sendable {
    var events: [String] = []
    func append(_ event: String) { events.append(event) }
}

private nonisolated final class OrderTrackingRepositoryFake: MaintenanceRecordRepository, @unchecked Sendable {
    nonisolated(unsafe) var storedRecords: [MaintenanceRecord]
    nonisolated(unsafe) private(set) var replaceAllCount = 0
    private let tracker: EventTracker

    init(records: [MaintenanceRecord], tracker: EventTracker) {
        self.storedRecords = records
        self.tracker = tracker
    }

    func records(for _: String) async throws -> [MaintenanceRecord] {
        tracker.append("local.records")
        return storedRecords
    }

    func save(_ record: MaintenanceRecord, for _: String) async throws {
        storedRecords.removeAll { $0.id == record.id }
        storedRecords.append(record)
    }

    func replaceAll(_ records: [MaintenanceRecord], for _: String) async throws {
        tracker.append("local.replaceAll")
        replaceAllCount += 1
        storedRecords = records
    }
}

@MainActor
private final class OrderTrackingRemoteStoreFake: MaintenanceRemoteStore {
    var storedRecords: [MaintenanceRecord]
    var changeTag: String?
    var remainingConflicts = 0
    var onConflict: (@MainActor () -> Void)?
    var saveError: Error?
    private let tracker: EventTracker
    private(set) var fetchCallCount = 0
    private(set) var saveCallCount = 0
    private(set) var savedExpectedTags: [String?] = []

    init(records: [MaintenanceRecord], changeTag: String?, tracker: EventTracker) {
        self.storedRecords = records
        self.changeTag = changeTag
        self.tracker = tracker
    }

    func fetchCatalog(for _: String) async throws -> MaintenanceRemoteCatalogSnapshot {
        tracker.append("remote.fetch")
        fetchCallCount += 1
        return MaintenanceRemoteCatalogSnapshot(records: storedRecords, changeTag: changeTag)
    }

    func saveCatalog(_ records: [MaintenanceRecord], expectedChangeTag: String?, for _: String) async throws {
        tracker.append("remote.saveCatalog")
        saveCallCount += 1
        savedExpectedTags.append(expectedChangeTag)
        if remainingConflicts > 0 {
            remainingConflicts -= 1
            onConflict?()
            throw MaintenanceRemoteStoreError.conflict
        }
        if let saveError { throw saveError }
        storedRecords = records
        changeTag = "saved-\(saveCallCount)"
    }
}

@MainActor
private final class OrderTrackingPhotoStoreFake: MaintenancePhotoRemoteStore {
    var remotePhotos: [UUID: Data]
    private let tracker: EventTracker
    private(set) var uploadedIDs: [UUID] = []
    private(set) var deletedIDs: [Set<UUID>] = []

    init(remotePhotos: [UUID: Data], tracker: EventTracker) {
        self.remotePhotos = remotePhotos
        self.tracker = tracker
    }

    func existingPhotoIDs(among ids: Set<UUID>, for _: String) async throws -> Set<UUID> {
        ids.intersection(remotePhotos.keys)
    }

    func uploadPhoto(_ photo: MaintenancePhoto, for _: String) async throws {
        uploadedIDs.append(photo.id)
        remotePhotos[photo.id] = photo.data
    }

    func photoData(for ids: Set<UUID>, accountIdentifier _: String) async throws -> [UUID: Data] {
        remotePhotos.filter { ids.contains($0.key) }
    }

    func deletePhotos(_ ids: Set<UUID>, for _: String) async throws {
        tracker.append("photo.deletePhotos")
        deletedIDs.append(ids)
        for id in ids { remotePhotos.removeValue(forKey: id) }
    }
}
