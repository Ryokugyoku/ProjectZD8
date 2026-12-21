import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceEditorDraft` のオーバーホール関連(`hasOverhaulWork`・段階チェックの写し)を検証します。
final class MaintenanceEditorDraftOverhaulTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures
    private let now = F.date(2025, 6, 1)

    /// 明細に `overhaul` があれば、オーバーホールの作業ありです。
    ///
    /// 責務: overhaul を含む場合と含まない場合・明細なしの場合を確認します。
    func testHasOverhaulWork() {
        var draft = MaintenanceEditorDraft(vehicleID: F.vehicleA, now: now)
        XCTAssertFalse(draft.hasOverhaulWork)

        draft.workItems = [F.item(F.oil)]
        XCTAssertFalse(draft.hasOverhaulWork)

        draft.workItems = [F.item(F.oil), F.item(F.pads, .overhaul)]
        XCTAssertTrue(draft.hasOverhaulWork)
    }

    /// 入れ替え(`unitSwap`)は重い作業だが、オーバーホールではありません。
    ///
    /// 責務: `hasOverhaulWork` が `overhaul` だけを見ることを確認します。
    func testUnitSwapIsNotOverhaulWork() {
        var draft = MaintenanceEditorDraft(vehicleID: F.vehicleA, now: now)
        draft.workItems = [F.item(F.oil, .unitSwap)]

        XCTAssertTrue(draft.hasHeavyWork)
        XCTAssertFalse(draft.hasOverhaulWork)
    }

    /// 段階チェックは、記録へ変換してもそのまま残ります。
    ///
    /// 責務: `makeRecord` が `overhaulStageChecks` を写すことを確認します。
    func testMakeRecordCopiesOverhaulStageChecks() {
        let checks = [MaintenanceOverhaulStageCheck(stage: .assembly, completedAt: F.date(2025, 5, 30))]
        var draft = MaintenanceEditorDraft(vehicleID: F.vehicleA, now: now)
        draft.workItems = [F.item(F.pads, .overhaul)]
        draft.overhaulStageChecks = checks

        XCTAssertEqual(draft.makeRecord(updatedAt: now).overhaulStageChecks, checks)
    }

    /// 既存記録から作った入力は、記録の段階チェックを引き継ぎます。
    ///
    /// 責務: `init(record:)` で段階チェックが入力へ入ることを確認します。
    func testInitFromRecordCarriesOverhaulStageChecks() {
        let checks = [MaintenanceOverhaulStageCheck(stage: .disassembly, completedAt: F.date(2025, 5, 1))]
        var record = F.record(at: F.date(2025, 5, 1), items: [F.item(F.pads, .overhaul)])
        record.overhaulStageChecks = checks

        let draft = MaintenanceEditorDraft(record: record)

        XCTAssertEqual(draft.overhaulStageChecks, checks)
    }
}
