import XCTest
@testable import ProjectZD8

/// `MaintenanceModel` の `photoDataAdded` を検証します。
@MainActor
final class MaintenanceModelPhotoTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures
    private typealias H = MaintenanceModelHarness

    /// 編集中に足すと写真が増え、`capturedAt` は注入した時刻になります。
    func testPhotoDataAddedAppendsPhoto() async throws {
        let harness = try await H.makeLoaded()
        harness.model.send(.createRequested(.freeform))
        let data = Data([9, 8, 7])

        harness.model.send(.photoDataAdded(data))

        try await waitUntil("写真の追加") { harness.model.state.draft?.photos.count == 1 }
        let photo = try XCTUnwrap(harness.model.state.draft?.photos.first)
        XCTAssertEqual(photo.data, data)
        XCTAssertEqual(photo.capturedAt, H.now)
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

    /// 空のデータは足さず、失敗キーを立てます。
    func testEmptyDataFailsWithoutAdding() async throws {
        let harness = try await H.makeLoaded()
        harness.model.send(.createRequested(.freeform))

        harness.model.send(.photoDataAdded(Data()))

        try await waitUntil("失敗キー") { harness.model.state.failureKey == "maintenance.error.photo" }
        XCTAssertEqual(harness.model.state.draft?.photos.count, 0)
    }

    /// 編集中でなければ何もしません。
    func testPhotoDataAddedWithoutDraftDoesNothing() async throws {
        let harness = try await H.makeLoaded()

        harness.model.send(.photoDataAdded(Data([1])))
        harness.model.send(.photoDataAdded(Data()))
        await Task.yield()

        XCTAssertNil(harness.model.state.draft)
        XCTAssertNil(harness.model.state.failureKey)
    }
}
