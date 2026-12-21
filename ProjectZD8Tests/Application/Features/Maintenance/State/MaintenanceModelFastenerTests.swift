import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceModel` のネジのチェックリストとオーバーホールの段階の Action を検証します。
@MainActor
final class MaintenanceModelFastenerTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures
    private typealias H = MaintenanceModelHarness

    /// 入力を開いたモデルを返します。
    private func makeEditing() async throws -> H {
        let harness = try await H.makeLoaded()
        harness.model.send(.createRequested(.freeform))
        return harness
    }

    /// 現在の入力の締結グループを返します。
    private func groups(_ harness: H) -> [MaintenanceFastenerGroup] {
        harness.model.state.draft?.fastenerGroups ?? []
    }

    /// 締結グループを1つ足し、そのIDを返します。
    private func addGroup(_ harness: H) throws -> UUID {
        harness.model.send(.fastenerGroupAdded)
        return try XCTUnwrap(groups(harness).last).id
    }

    /// 締結グループの追加で、空のグループが末尾に入ります。
    ///
    /// 責務: 追加ごとに別 ID のグループが増えることを確認します。
    func testFastenerGroupAddedAppendsGroups() async throws {
        let harness = try await makeEditing()

        let first = try addGroup(harness)
        let second = try addGroup(harness)

        XCTAssertNotEqual(first, second)
        XCTAssertEqual(groups(harness).count, 2)
        XCTAssertTrue(groups(harness).allSatisfy { $0.installations.isEmpty })
    }

    /// 本数の変更で、証跡が `#1` からの番号で並び、本数が更新されます。
    ///
    /// 責務: 増やす・減らすで `MaintenanceFastenerChecklist.resized` と同じ結果になり、他のグループは変わらないことを確認します。
    func testFastenerCountChangedResizesOnlyTargetGroup() async throws {
        let harness = try await makeEditing()
        let target = try addGroup(harness)
        let other = try addGroup(harness)

        harness.model.send(.fastenerCountChanged(target, 3))
        XCTAssertEqual(groups(harness)[0].installations.map(\.position), ["#1", "#2", "#3"])
        XCTAssertEqual(groups(harness)[0].expectedCount, 3)

        harness.model.send(.fastenerCountChanged(target, 1))
        XCTAssertEqual(groups(harness)[0].installations.map(\.position), ["#1"])
        XCTAssertEqual(groups(harness)[1].id, other)
        XCTAssertTrue(groups(harness)[1].installations.isEmpty)
    }

    /// ネジの1本を押すと、注入した `now` の時刻でチェックされ、もう一度押すと外れます。
    ///
    /// 責務: 時刻が端末の現在時刻ではなく注入値であることを確認します。
    func testFastenerToggledUsesInjectedNow() async throws {
        let harness = try await makeEditing()
        let groupID = try addGroup(harness)
        harness.model.send(.fastenerCountChanged(groupID, 2))
        let evidenceID = groups(harness)[0].installations[0].id

        harness.model.send(.fastenerToggled(groupID, evidenceID))
        XCTAssertEqual(groups(harness)[0].installations[0].tightenedAt, H.now)
        XCTAssertNil(groups(harness)[0].installations[1].tightenedAt)

        harness.model.send(.fastenerToggled(groupID, evidenceID))
        XCTAssertNil(groups(harness)[0].installations[0].tightenedAt)
    }

    /// 段階を押すと、注入した `now` で完了し、もう一度押すと外れます。
    ///
    /// 責務: 段階チェックの時刻が注入値で、結果が段階順であることを確認します。
    func testOverhaulStageToggledUsesInjectedNow() async throws {
        let harness = try await makeEditing()

        harness.model.send(.overhaulStageToggled(.assembly))
        harness.model.send(.overhaulStageToggled(.disassembly))
        let checks = try XCTUnwrap(harness.model.state.draft).overhaulStageChecks
        XCTAssertEqual(checks.map(\.stage), [.disassembly, .assembly])
        XCTAssertEqual(checks.map(\.completedAt), [H.now, H.now])

        harness.model.send(.overhaulStageToggled(.assembly))
        XCTAssertEqual(try XCTUnwrap(harness.model.state.draft).overhaulStageChecks.map(\.stage), [.disassembly])
    }

    /// グループの変更は、同じ ID のグループを丸ごと置き換えます。
    ///
    /// 責務: 名前・段階締め・締め付け順の置き換えと、ほかのグループの不変、未知 ID で変化しないことを確認します。
    func testFastenerGroupChangedReplacesByID() async throws {
        let harness = try await makeEditing()
        let target = try addGroup(harness)
        _ = try addGroup(harness)
        let untouched = groups(harness)[1]
        var edited = groups(harness)[0]
        edited.name = "Head"
        edited.specifiedSteps = [.torque(newtonMeters: 20), .angle(degrees: 90)]
        edited.tighteningOrder = "対角"

        harness.model.send(.fastenerGroupChanged(edited))

        XCTAssertEqual(groups(harness)[0], edited)
        XCTAssertEqual(groups(harness)[0].id, target)
        XCTAssertEqual(groups(harness)[1], untouched)

        harness.model.send(.fastenerGroupChanged(MaintenanceFastenerGroup(name: "Unknown")))
        XCTAssertEqual(groups(harness).map(\.name), ["Head", ""])
    }

    /// 写真の紐づけは、押すたびに足す・外すが切り替わります。
    ///
    /// 責務: 指定した1本の `photoIDs` だけが変わることを確認します。
    func testFastenerPhotoToggledAddsAndRemoves() async throws {
        let harness = try await makeEditing()
        let groupID = try addGroup(harness)
        harness.model.send(.fastenerCountChanged(groupID, 2))
        let evidenceID = groups(harness)[0].installations[1].id
        let photoID = UUID()

        harness.model.send(.fastenerPhotoToggled(groupID, evidenceID, photoID))
        XCTAssertEqual(groups(harness)[0].installations[1].photoIDs, [photoID])
        XCTAssertTrue(groups(harness)[0].installations[0].photoIDs.isEmpty)

        harness.model.send(.fastenerPhotoToggled(groupID, evidenceID, photoID))
        XCTAssertTrue(groups(harness)[0].installations[1].photoIDs.isEmpty)
    }

    /// グループの削除で、そのグループだけがなくなります。
    ///
    /// 責務: ID 指定の削除と、残るグループの不変を確認します。
    func testFastenerGroupRemovedRemovesOnlyTarget() async throws {
        let harness = try await makeEditing()
        let first = try addGroup(harness)
        let second = try addGroup(harness)

        harness.model.send(.fastenerGroupRemoved(first))

        XCTAssertEqual(groups(harness).map(\.id), [second])
    }

    /// 入力を開いていない時の Action は、入力を作らず何も起こしません。
    ///
    /// 責務: 入力なしで新しい Action を送っても `draft` が nil のままであることを確認します。
    func testActionsWithoutDraftDoNothing() async throws {
        let harness = try await H.makeLoaded()

        harness.model.send(.fastenerCountChanged(UUID(), 3))
        harness.model.send(.fastenerToggled(UUID(), UUID()))
        harness.model.send(.overhaulStageToggled(.measurement))

        XCTAssertNil(harness.model.state.draft)
    }
}
