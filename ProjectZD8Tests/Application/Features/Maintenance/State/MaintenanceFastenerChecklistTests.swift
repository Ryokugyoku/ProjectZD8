import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceFastenerChecklist` の本数の増減・チェックの入切・写真の紐づけを検証します。
final class MaintenanceFastenerChecklistTests: XCTestCase {
    private let time = Date(timeIntervalSinceReferenceDate: 1_000)

    /// 内容を埋めた1本を作ります。
    private func filled(_ position: String) -> FastenerInstallationEvidence {
        FastenerInstallationEvidence(
            position: position,
            torqueNewtonMeters: 25,
            tool: "Wrench",
            tightenedBy: "Me",
            tightenedAt: Date(timeIntervalSinceReferenceDate: 7),
            photoIDs: [UUID()],
            notes: "memo \(position)"
        )
    }

    /// 内容を埋めた3本を持つ締結グループを作ります。
    private func makeGroup() -> MaintenanceFastenerGroup {
        MaintenanceFastenerGroup(
            name: "Head",
            location: "Bank A",
            expectedCount: 3,
            removedCount: 3,
            removalNotes: "n",
            installations: [filled("#1"), filled("#2"), filled("#3")]
        )
    }

    /// 0本のグループを3本にすると、`#1` から `#3` の空の証跡が並びます。
    ///
    /// 責務: 新しい証跡の位置が1始まりの番号で、ほかの項目は既定値で、IDが互いに異なることを確認します。
    func testResizeFromEmptyAddsNumberedEvidence() {
        let group = MaintenanceFastenerGroup(name: "Head")

        let resized = MaintenanceFastenerChecklist.resized(group, boltCount: 3)

        XCTAssertEqual(resized.installations.map(\.position), ["#1", "#2", "#3"])
        XCTAssertEqual(Set(resized.installations.map(\.id)).count, 3)
        XCTAssertTrue(resized.installations.allSatisfy { $0.tightenedAt == nil && $0.photoIDs.isEmpty && $0.tool.isEmpty })
        XCTAssertEqual(resized.expectedCount, 3)
        XCTAssertEqual(resized.name, "Head")
    }

    /// 3本を5本にすると、既存3件は内容ごと残り `#4`・`#5` が足されます。
    ///
    /// 責務: 既存の証跡が変わらず、末尾へ追加されることを確認します。
    func testResizeUpKeepsExistingAndAppends() {
        let group = makeGroup()

        let resized = MaintenanceFastenerChecklist.resized(group, boltCount: 5)

        XCTAssertEqual(Array(resized.installations.prefix(3)), group.installations)
        XCTAssertEqual(resized.installations.map(\.position), ["#1", "#2", "#3", "#4", "#5"])
        XCTAssertNil(resized.installations[3].tightenedAt)
        XCTAssertEqual(resized.expectedCount, 5)
    }

    /// 既存の位置が `#` 形式でなくても、足す分は全体の通し番号(1始まり)になります。
    ///
    /// 責務: 既存の位置名を書き換えず、新しい位置の番号が `installations` の並びから決まることを確認します。
    func testResizeUpNumbersNewEvidenceByIndex() {
        var group = MaintenanceFastenerGroup(name: "Cover")
        group.installations = [FastenerInstallationEvidence(position: "A1"), FastenerInstallationEvidence(position: "A2")]

        let resized = MaintenanceFastenerChecklist.resized(group, boltCount: 4)

        XCTAssertEqual(resized.installations.map(\.position), ["A1", "A2", "#3", "#4"])
    }

    /// 5本を2本にすると、末尾を捨てて先頭2件の内容が残ります。
    ///
    /// 責務: 減らす時に先頭から残すことを確認します。
    func testResizeDownDropsTail() {
        var group = makeGroup()
        group = MaintenanceFastenerChecklist.resized(group, boltCount: 5)

        let resized = MaintenanceFastenerChecklist.resized(group, boltCount: 2)

        XCTAssertEqual(resized.installations, Array(group.installations.prefix(2)))
        XCTAssertEqual(resized.installations.map(\.position), ["#1", "#2"])
        XCTAssertEqual(resized.expectedCount, 2)
    }

    /// 0本にすると、証跡がなくなり `expectedCount` は 0 になります。
    ///
    /// 責務: 0 が nil にならず 0 として保たれることを確認します。
    func testResizeToZeroClearsEvidence() {
        let resized = MaintenanceFastenerChecklist.resized(makeGroup(), boltCount: 0)

        XCTAssertTrue(resized.installations.isEmpty)
        XCTAssertEqual(resized.expectedCount, 0)
    }

    /// 負の本数は 0 として扱います。
    ///
    /// 責務: 負の値で証跡が消え、`expectedCount` が 0 になることを確認します。
    func testResizeNegativeIsTreatedAsZero() {
        let resized = MaintenanceFastenerChecklist.resized(makeGroup(), boltCount: -4)

        XCTAssertTrue(resized.installations.isEmpty)
        XCTAssertEqual(resized.expectedCount, 0)
    }

    /// 本数を変えても、回収本数・名前など証跡以外の項目は変わりません。
    ///
    /// 責務: `resized` が `installations` と `expectedCount` 以外に触れないことを確認します。
    func testResizeKeepsOtherFields() {
        let group = makeGroup()

        let resized = MaintenanceFastenerChecklist.resized(group, boltCount: 1)

        XCTAssertEqual(resized.id, group.id)
        XCTAssertEqual(resized.location, "Bank A")
        XCTAssertEqual(resized.removedCount, 3)
        XCTAssertEqual(resized.removalNotes, "n")
    }

    /// 未チェックの1本を押すと時刻が入り、ほかの1本は変わりません。
    ///
    /// 責務: nil から渡した時刻への切り替えと、他の本への不干渉を確認します。
    func testToggleSetsTimeOnlyOnTarget() {
        let group = MaintenanceFastenerChecklist.resized(MaintenanceFastenerGroup(name: "H"), boltCount: 3)
        let target = group.installations[1].id

        let toggled = MaintenanceFastenerChecklist.toggled(group, evidenceID: target, at: time)

        XCTAssertEqual(toggled.installations[1].tightenedAt, time)
        XCTAssertNil(toggled.installations[0].tightenedAt)
        XCTAssertNil(toggled.installations[2].tightenedAt)
        XCTAssertEqual(toggled.installations[0], group.installations[0])
    }

    /// チェック済みの1本を押すと、時刻が nil に戻ります。
    ///
    /// 責務: 時刻あり→nil の切り替えと、ほかの内容(位置・トルク)が残ることを確認します。
    func testToggleClearsExistingTime() {
        var group = makeGroup()
        group.installations[0].tightenedAt = time
        let target = group.installations[0].id

        let toggled = MaintenanceFastenerChecklist.toggled(group, evidenceID: target, at: Date(timeIntervalSinceReferenceDate: 9))

        XCTAssertNil(toggled.installations[0].tightenedAt)
        XCTAssertEqual(toggled.installations[0].torqueNewtonMeters, 25)
        XCTAssertEqual(toggled.installations[1], group.installations[1])
    }

    /// 存在しない ID を押しても、何も変わりません。
    ///
    /// 責務: 未知の証跡 ID で グループが変化しないことを確認します。
    func testToggleUnknownIDChangesNothing() {
        let group = makeGroup()

        XCTAssertEqual(MaintenanceFastenerChecklist.toggled(group, evidenceID: UUID(), at: time), group)
    }

    /// 写真は、無ければ末尾へ足し、あれば外します。
    ///
    /// 責務: 足す・外すの入切と、順序が保たれることを確認します。
    func testPhotoToggleAddsAndRemovesInOrder() {
        var group = MaintenanceFastenerChecklist.resized(MaintenanceFastenerGroup(name: "H"), boltCount: 2)
        let target = group.installations[0].id
        let first = UUID()
        let second = UUID()

        group = MaintenanceFastenerChecklist.photoToggled(group, evidenceID: target, photoID: first)
        group = MaintenanceFastenerChecklist.photoToggled(group, evidenceID: target, photoID: second)
        XCTAssertEqual(group.installations[0].photoIDs, [first, second])
        XCTAssertTrue(group.installations[1].photoIDs.isEmpty)

        group = MaintenanceFastenerChecklist.photoToggled(group, evidenceID: target, photoID: first)
        XCTAssertEqual(group.installations[0].photoIDs, [second])

        group = MaintenanceFastenerChecklist.photoToggled(group, evidenceID: target, photoID: first)
        XCTAssertEqual(group.installations[0].photoIDs, [second, first])
    }

    /// 存在しない証跡 ID への写真の切り替えは、何も変えません。
    ///
    /// 責務: 未知の証跡 ID で グループが変化しないことを確認します。
    func testPhotoToggleUnknownEvidenceChangesNothing() {
        let group = makeGroup()

        XCTAssertEqual(MaintenanceFastenerChecklist.photoToggled(group, evidenceID: UUID(), photoID: UUID()), group)
    }
}
