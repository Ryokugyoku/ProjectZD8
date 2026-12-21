import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceDraftValidator` の入力チェックを検証します。
final class MaintenanceDraftValidatorTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures

    private func makeDraft(items: [MaintenanceWorkItem]) -> MaintenanceEditorDraft {
        var draft = MaintenanceEditorDraft(vehicleID: F.vehicleA, now: Date(timeIntervalSince1970: 0))
        draft.workItems = items
        return draft
    }

    /// 部品つきの明細が1件あれば問題はありません。
    ///
    /// 責務: 正常系で空配列を返すことを確認します。
    func testValidDraftHasNoIssues() {
        XCTAssertEqual(MaintenanceDraftValidator.issues(for: makeDraft(items: [F.item(F.oil)])), [])
    }

    /// 明細がなければ `noWorkItems` です。表題は必須にしません。
    ///
    /// 責務: 明細なしの問題と、表題が空でも問題にならないことを確認します。
    func testNoWorkItemsIsReported() {
        let draft = makeDraft(items: [])

        XCTAssertEqual(draft.title, "")
        XCTAssertEqual(MaintenanceDraftValidator.issues(for: draft), [.noWorkItems])
    }

    /// 部品なしで `customPartName` が空なら `missingPart` です。
    ///
    /// 責務: 空文字と空白だけの名前が問題になり、実名があれば問題にならないことを確認します。
    func testMissingPartDependsOnCustomPartName() {
        let empty = F.item(nil, .partReplacement, customPartName: "")
        let blank = F.item(nil, .partReplacement, customPartName: " \u{3000}\n")
        let named = F.item(nil, .partReplacement, customPartName: " 自作ステー ")

        XCTAssertEqual(MaintenanceDraftValidator.issues(for: makeDraft(items: [empty])), [.missingPart(empty.id)])
        XCTAssertEqual(MaintenanceDraftValidator.issues(for: makeDraft(items: [blank])), [.missingPart(blank.id)])
        XCTAssertEqual(MaintenanceDraftValidator.issues(for: makeDraft(items: [named])), [])
    }

    /// 部品があれば `customPartName` が空でも問題ありません。
    ///
    /// 責務: 部品ありの明細が対象外であることを確認します。
    func testPartPresentIgnoresCustomPartName() {
        XCTAssertEqual(MaintenanceDraftValidator.issues(for: makeDraft(items: [F.item(F.oil, customPartName: "")])), [])
    }

    /// `missingPart` は明細の順に並びます。
    ///
    /// 責務: 複数の問題の順序を確認します。
    func testMissingPartsFollowItemOrder() {
        let first = F.item(nil, .partReplacement)
        let second = F.item(F.oil)
        let third = F.item(nil, .installation)

        let issues = MaintenanceDraftValidator.issues(for: makeDraft(items: [first, second, third]))

        XCTAssertEqual(issues, [.missingPart(first.id), .missingPart(third.id)])
    }

    /// 走行距離は負だけが問題で、0 は問題ではありません。
    ///
    /// 責務: 走行距離の境界(負・0・nil)を確認します。
    func testNegativeOdometerBoundary() {
        var draft = makeDraft(items: [F.item(F.oil)])

        draft.odometerKilometers = -1
        XCTAssertEqual(MaintenanceDraftValidator.issues(for: draft), [.negativeOdometer])
        draft.odometerKilometers = 0
        XCTAssertEqual(MaintenanceDraftValidator.issues(for: draft), [])
        draft.odometerKilometers = nil
        XCTAssertEqual(MaintenanceDraftValidator.issues(for: draft), [])
    }

    /// 記録の費用合計が負なら `negativeCost` で、0 は問題ではありません。
    ///
    /// 責務: 記録の費用の境界を確認します。
    func testNegativeTotalCostBoundary() {
        var draft = makeDraft(items: [F.item(F.oil)])

        draft.totalCost = Decimal(-1)
        XCTAssertEqual(MaintenanceDraftValidator.issues(for: draft), [.negativeCost])
        draft.totalCost = 0
        XCTAssertEqual(MaintenanceDraftValidator.issues(for: draft), [])
    }

    /// 明細の費用が負でも `negativeCost` で、0 は問題ではありません。
    ///
    /// 責務: 明細の費用の境界を確認します。
    func testNegativeItemCostBoundary() {
        XCTAssertEqual(MaintenanceDraftValidator.issues(for: makeDraft(items: [F.item(F.oil, cost: Decimal(-1))])), [.negativeCost])
        XCTAssertEqual(MaintenanceDraftValidator.issues(for: makeDraft(items: [F.item(F.oil, cost: 0)])), [])
    }

    /// 複数の問題は noWorkItems・missingPart・negativeOdometer・negativeCost の順に並びます。
    ///
    /// 責務: 仕様の順序を確認します。
    func testIssueOrderFollowsSpecification() {
        let missing = F.item(nil, .partReplacement)
        var draft = makeDraft(items: [missing])
        draft.odometerKilometers = -5
        draft.totalCost = Decimal(-5)

        XCTAssertEqual(
            MaintenanceDraftValidator.issues(for: draft),
            [.missingPart(missing.id), .negativeOdometer, .negativeCost]
        )

        draft.workItems = []
        XCTAssertEqual(
            MaintenanceDraftValidator.issues(for: draft),
            [.noWorkItems, .negativeOdometer, .negativeCost]
        )
    }

    /// 問題の `id` は種類ごとに決まった文字列で、部品なしの明細は UUID を含みます。
    ///
    /// 責務: 4種の識別子を確認します。
    func testIssueIdentifiers() {
        let itemID = UUID()

        XCTAssertEqual(MaintenanceDraftIssue.noWorkItems.id, "no_work_items")
        XCTAssertEqual(MaintenanceDraftIssue.missingPart(itemID).id, "missing_part.\(itemID.uuidString)")
        XCTAssertEqual(MaintenanceDraftIssue.negativeOdometer.id, "negative_odometer")
        XCTAssertEqual(MaintenanceDraftIssue.negativeCost.id, "negative_cost")
    }

    /// 部品なしの明細が複数あっても、問題の `id` は重なりません。
    ///
    /// 責務: `ForEach` の識別に使えることを確認します。
    func testMissingPartIdentifiersAreUniquePerItem() {
        let first = F.item(nil, .partReplacement)
        let second = F.item(nil, .partReplacement)

        let ids = MaintenanceDraftValidator.issues(for: makeDraft(items: [first, second])).map(\.id)

        XCTAssertEqual(ids.count, 2)
        XCTAssertEqual(Set(ids).count, 2)
    }
}
