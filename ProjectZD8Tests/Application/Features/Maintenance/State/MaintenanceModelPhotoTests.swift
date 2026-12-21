import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceModel` の `photoDataAdded` を検証します。
@MainActor
final class MaintenanceModelPhotoTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures
    private typealias H = MaintenanceModelHarness

    private enum StubPhotoError: Error {
        case unreadable
    }

    private struct FailingPhotoImporterFake: MaintenancePhotoImportPort {
        func importPhoto(at _: URL) async throws -> Data {
            throw StubPhotoError.unreadable
        }
    }

    /// 編集中に足すと写真が増え、`capturedAt` は注入した時刻になり、`photoRevision` が更新されます。
    func testPhotoDataAddedAppendsPhoto() async throws {
        let harness = try await H.makeLoaded()
        harness.model.send(.createRequested(.freeform))
        let initialRevision = harness.model.state.photoRevision
        let data = Data([9, 8, 7])

        harness.model.send(.photoDataAdded(data))

        try await waitUntil("写真の追加") { harness.model.state.draft?.photos.count == 1 }
        let photo = try XCTUnwrap(harness.model.state.draft?.photos.first)
        XCTAssertEqual(photo.data, data)
        XCTAssertEqual(photo.capturedAt, H.now)
        XCTAssertEqual(harness.model.state.photoRevision, initialRevision &+ 1)
        XCTAssertNil(harness.model.state.failureKey)
    }

    /// 続けて足すと順に増えます。
    func testPhotoDataAddedTwiceKeepsBoth() async throws {
        let harness = try await H.makeLoaded()
        harness.model.send(.createRequested(.freeform))

        harness.model.send(.photoDataAdded(Data([1])))
        harness.model.send(.photoDataAdded(Data([2])))

        try await waitUntil("写真2枚") { harness.model.state.draft?.photos.count == 2 }
        XCTAssertEqual(harness.model.state.draft?.photos.map(\.data), [Data([1]), Data([2])])
    }

    /// 空のデータは足さず、エディタ内失敗キーを立て、`photoRevision` を進めないことを検証します。
    func testEmptyDataFailsWithoutAdding() async throws {
        let harness = try await H.makeLoaded()
        harness.model.send(.createRequested(.freeform))
        let initialRevision = harness.model.state.photoRevision

        harness.model.send(.photoDataAdded(Data()))

        try await waitUntil("失敗キー") { harness.model.state.editorFailureKey == "maintenance.error.photo" }
        XCTAssertNil(harness.model.state.failureKey)
        XCTAssertEqual(harness.model.state.draft?.photos.count, 0)
        XCTAssertEqual(harness.model.state.photoRevision, initialRevision)
    }

    /// `.photoRemoved` で指定写真が削除され、`photoRevision` がインクリメントされることを検証します。
    func testPhotoRemovedDeletesPhotoAndIncrementsPhotoRevision() async throws {
        let harness = try await H.makeLoaded()
        harness.model.send(.createRequested(.freeform))
        let initialRevision = harness.model.state.photoRevision

        harness.model.send(.photoDataAdded(Data([1])))
        harness.model.send(.photoDataAdded(Data([2])))
        try await waitUntil("写真2枚") { harness.model.state.draft?.photos.count == 2 }
        let firstPhoto = try XCTUnwrap(harness.model.state.draft?.photos.first)
        let secondPhoto = try XCTUnwrap(harness.model.state.draft?.photos.last)
        XCTAssertEqual(harness.model.state.photoRevision, initialRevision &+ 2)

        harness.model.send(.photoRemoved(firstPhoto.id))

        XCTAssertEqual(harness.model.state.draft?.photos.map(\.id), [secondPhoto.id])
        XCTAssertEqual(harness.model.state.photoRevision, initialRevision &+ 3)
    }

    /// `photoSelected` の読込失敗時に `editorFailureKey` のみが設定され、`failureKey` や写真一覧・`photoRevision` を汚さないことを検証します。
    func testPhotoSelectedFailureSetsEditorFailureKey() async throws {
        let repository = MaintenanceModelRepositoryFake()
        let remote = MaintenanceModelRemoteFake()
        let model = MaintenanceModel(
            state: MaintenanceState(),
            repository: repository,
            synchronize: SynchronizeMaintenanceRecordsUseCase(
                localRepository: repository,
                remoteStore: remote,
                photoStore: MaintenancePhotoRemoteStoreFake()
            ),
            photoImporter: FailingPhotoImporterFake(),
            catalog: F.catalog(),
            now: { H.now },
            calendar: F.calendar
        )
        model.send(.accountIdentifierChanged(H.account))
        try await waitUntil("初回の同期") { model.state.lastSynchronizedAt != nil && model.state.phase == .idle }
        model.send(.vehiclesChanged([VehicleProfile(id: F.vehicleA, vin: "VIN-A", name: "A")]))
        model.send(.createRequested(.freeform))
        let initialRevision = model.state.photoRevision

        model.send(.photoSelected(URL(fileURLWithPath: "/tmp/unreadable.jpg")))

        try await waitUntil("写真読込失敗キー") { model.state.editorFailureKey == "maintenance.error.photo" }
        XCTAssertNil(model.state.failureKey)
        XCTAssertEqual(model.state.draft?.photos.count, 0)
        XCTAssertEqual(model.state.photoRevision, initialRevision)
    }

    /// 編集中でなければ何もしません。
    func testPhotoDataAddedWithoutDraftDoesNothing() async throws {
        let harness = try await H.makeLoaded()

        harness.model.send(.photoDataAdded(Data([1])))
        harness.model.send(.photoDataAdded(Data()))
        await Task.yield()

        XCTAssertNil(harness.model.state.draft)
        XCTAssertNil(harness.model.state.failureKey)
        XCTAssertNil(harness.model.state.editorFailureKey)
    }
}
