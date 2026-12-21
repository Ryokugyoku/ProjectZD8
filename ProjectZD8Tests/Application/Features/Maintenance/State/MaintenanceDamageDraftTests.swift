import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 損傷の記録の入力の初期値と入力チェックを検証します。
final class MaintenanceDamageDraftTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeDraft(records: [MaintenanceRecord] = [], odometerReading: Double? = nil) -> MaintenanceEditorDraft {
        MaintenanceDraftFactory.makeDraft(
            request: .damage, vehicleID: F.vehicleA, records: records,
            catalog: F.catalog(), odometerReading: odometerReading, now: now
        )
    }

    private func makeDamageDraft(
        locations: [MaintenanceDamageLocation] = [.hood],
        kind: MaintenanceDamageKind? = .scratch
    ) -> MaintenanceEditorDraft {
        var draft = makeDraft()
        var report = MaintenanceDamageReport()
        report.locations = locations
        report.kind = kind
        draft.damage = report
        return draft
    }

    /// `.damage` で作ると、明細なし・既定の損傷の入力になります。
    ///
    /// 責務: 明細が空で `damage` が既定値であること、車両・日時・新規であることを確認します。
    func testDamageRequestCreatesDamageDraftWithoutItems() {
        let draft = makeDraft()

        XCTAssertTrue(draft.workItems.isEmpty)
        XCTAssertEqual(draft.damage, MaintenanceDamageReport())
        XCTAssertTrue(draft.isDamageReport)
        XCTAssertEqual(draft.vehicleID, F.vehicleA)
        XCTAssertEqual(draft.performedAt, now)
        XCTAssertNil(draft.recordID)
    }

    /// 通常の依頼で作った入力は損傷の入力になりません。
    ///
    /// 責務: `isDamageReport` が false になることを確認します。
    func testNonDamageRequestIsNotDamageDraft() {
        let draft = MaintenanceDraftFactory.makeDraft(
            request: .freeform, vehicleID: F.vehicleA, records: [],
            catalog: F.catalog(), odometerReading: nil, now: now
        )

        XCTAssertFalse(draft.isDamageReport)
        XCTAssertNil(draft.damage)
    }

    /// 走行距離の初期値は通常どおり、読み取り値を優先し、なければ同じ車両の最大値です。
    ///
    /// 責務: 損傷の入力でも走行距離の初期値の規則が同じことを確認します。
    func testOdometerInitialValueFollowsNormalRules() {
        let records = [
            F.record(at: F.date(2025, 1, 1), odometer: 30_000, items: [F.item(F.oil)]),
            F.record(vehicle: F.vehicleB, at: F.date(2025, 2, 1), odometer: 90_000, items: [F.item(F.oil)])
        ]

        XCTAssertEqual(makeDraft(records: records, odometerReading: 12_345).odometerKilometers, 12_345)
        XCTAssertEqual(makeDraft(records: records).odometerKilometers, 30_000)
        XCTAssertNil(makeDraft().odometerKilometers)
    }

    /// `makeRecord` は損傷を記録へ写し、`kind` は `light` です。
    ///
    /// 責務: 入力から作った記録が損傷の記録になることを確認します。
    func testMakeRecordCopiesDamage() {
        let draft = makeDamageDraft(locations: [.roof, .trunk], kind: .dent)

        let record = draft.makeRecord(updatedAt: now)

        XCTAssertTrue(record.isDamageReport)
        XCTAssertEqual(record.damage?.locations, [.roof, .trunk])
        XCTAssertEqual(record.damage?.kind, .dent)
        XCTAssertTrue(record.workItems.isEmpty)
        XCTAssertEqual(record.kind, .light)
    }

    /// 場所も種類もない損傷は、2つの問題を場所・種類の順に返します。
    ///
    /// 責務: 既定の損傷の入力が `missingDamageLocation`・`missingDamageKind` になることを確認します。
    func testEmptyDamageReportsLocationAndKind() {
        let draft = makeDamageDraft(locations: [], kind: nil)

        XCTAssertEqual(MaintenanceDraftValidator.issues(for: draft), [.missingDamageLocation, .missingDamageKind])
    }

    /// 場所だけ、種類だけの欠けは1つの問題だけを返します。
    ///
    /// 責務: 片方ずつの欠けを確認します。
    func testSingleMissingDamageField() {
        XCTAssertEqual(MaintenanceDraftValidator.issues(for: makeDamageDraft(locations: [], kind: .dent)), [.missingDamageLocation])
        XCTAssertEqual(MaintenanceDraftValidator.issues(for: makeDamageDraft(locations: [.hood], kind: nil)), [.missingDamageKind])
    }

    /// 場所と種類があれば問題はありません。明細がなくても `noWorkItems` は出ません。
    ///
    /// 責務: 正常系と、損傷の記録で `noWorkItems` を出さないことを確認します。
    func testValidDamageDraftHasNoIssues() {
        let draft = makeDamageDraft()

        XCTAssertTrue(draft.workItems.isEmpty)
        XCTAssertEqual(MaintenanceDraftValidator.issues(for: draft), [])
    }

    /// 損傷の入力では、部品なしの明細があっても `missingPart` を出しません。
    ///
    /// 責務: 損傷の記録で明細の検査をしないことを確認します。
    func testDamageDraftIgnoresMissingPart() {
        var draft = makeDamageDraft()
        draft.workItems = [F.item(nil, .partReplacement)]

        XCTAssertEqual(MaintenanceDraftValidator.issues(for: draft), [])
    }

    /// 損傷の記録の問題は、場所・種類・走行距離・費用の順に並びます。
    ///
    /// 責務: 仕様の順序と、負の値が共通の問題として出ることを確認します。
    func testIssueOrderForDamageDraft() {
        var draft = makeDamageDraft(locations: [], kind: nil)
        draft.odometerKilometers = -1
        draft.totalCost = Decimal(-1)

        XCTAssertEqual(
            MaintenanceDraftValidator.issues(for: draft),
            [.missingDamageLocation, .missingDamageKind, .negativeOdometer, .negativeCost]
        )
    }

    /// 損傷の問題の `id` は決まった文字列です。
    ///
    /// 責務: 2種の識別子を確認します。
    func testDamageIssueIdentifiers() {
        XCTAssertEqual(MaintenanceDraftIssue.missingDamageLocation.id, "missing_damage_location")
        XCTAssertEqual(MaintenanceDraftIssue.missingDamageKind.id, "missing_damage_kind")
    }
}
