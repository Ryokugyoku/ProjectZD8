import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceFieldValueEditing` の読み取り・書き込み・`updating` を検証します。
final class MaintenanceFieldValueEditingTests: XCTestCase {
    private typealias E = MaintenanceFieldValueEditing

    private let id = MaintenanceFieldID(rawValue: "f")
    private let other = MaintenanceFieldID(rawValue: "o")

    /// text の読み取りは text 以外と nil で空文字です。
    func testReadText() {
        XCTAssertEqual(E.text(.text("abc")), "abc")
        XCTAssertEqual(E.text(.number(1)), "")
        XCTAssertEqual(E.text(.flag(true)), "")
        XCTAssertEqual(E.text(nil), "")
    }

    /// number の読み取りは number 以外と nil で nil です。
    func testReadNumber() {
        XCTAssertEqual(E.number(.number(2.5)), 2.5)
        XCTAssertNil(E.number(.text("2")))
        XCTAssertNil(E.number(nil))
    }

    /// choice の読み取りは choice 以外と nil で nil です。
    func testReadChoice() {
        XCTAssertEqual(E.choice(.choice("a")), "a")
        XCTAssertNil(E.choice(.choices(["a"])))
        XCTAssertNil(E.choice(nil))
    }

    /// choices の読み取りは順を保ち、choices 以外と nil で空配列です。
    func testReadChoices() {
        XCTAssertEqual(E.choices(.choices(["b", "a"])), ["b", "a"])
        XCTAssertEqual(E.choices(.choice("a")), [])
        XCTAssertEqual(E.choices(nil), [])
    }

    /// flag の読み取りは flag 以外と nil で false です。
    func testReadFlag() {
        XCTAssertTrue(E.flag(.flag(true)))
        XCTAssertFalse(E.flag(.flag(false)))
        XCTAssertFalse(E.flag(.text("true")))
        XCTAssertFalse(E.flag(nil))
    }

    /// 空白だけの text は nil、それ以外は入力のままです。
    func testWriteText() {
        XCTAssertNil(E.textValue(""))
        XCTAssertNil(E.textValue("  \n\t "))
        XCTAssertEqual(E.textValue(" a b "), .text(" a b "))
    }

    /// number・choice の書き込みは nil をそのまま nil にします。
    func testWriteNumberAndChoice() {
        XCTAssertEqual(E.numberValue(0), .number(0))
        XCTAssertNil(E.numberValue(nil))
        XCTAssertEqual(E.choiceValue("a"), .choice("a"))
        XCTAssertNil(E.choiceValue(nil))
    }

    /// 空の choices は nil、それ以外は渡された順です。
    func testWriteChoices() {
        XCTAssertNil(E.choicesValue([]))
        XCTAssertEqual(E.choicesValue(["b", "a"]), .choices(["b", "a"]))
    }

    /// flag の false は nil、true は値です。
    func testWriteFlag() {
        XCTAssertNil(E.flagValue(false))
        XCTAssertEqual(E.flagValue(true), .flag(true))
    }

    /// 値を追加し、他の項目と他のプロパティには触れません。
    func testUpdatingAddsValue() {
        let item = MaintenanceWorkItem(workType: .inspection, fieldValues: [other: .text("keep")], notes: "n")

        let updated = E.updating(item, field: id, value: .number(3))

        XCTAssertEqual(updated.fieldValues, [id: .number(3), other: .text("keep")])
        XCTAssertEqual(updated.id, item.id)
        XCTAssertEqual(updated.notes, "n")
        XCTAssertEqual(updated.workType, .inspection)
    }

    /// 既存の値を置き換えます。
    func testUpdatingReplacesValue() {
        let item = MaintenanceWorkItem(workType: .inspection, fieldValues: [id: .text("old"), other: .flag(true)])

        let updated = E.updating(item, field: id, value: .text("new"))

        XCTAssertEqual(updated.fieldValues, [id: .text("new"), other: .flag(true)])
    }

    /// nil で項目を消し、他の項目は残ります。存在しない項目の削除は何も変えません。
    func testUpdatingNilRemovesField() {
        let item = MaintenanceWorkItem(workType: .inspection, fieldValues: [id: .text("old"), other: .flag(true)])

        let removed = E.updating(item, field: id, value: nil)
        let untouched = E.updating(removed, field: id, value: nil)

        XCTAssertEqual(removed.fieldValues, [other: .flag(true)])
        XCTAssertEqual(untouched, removed)
    }
}
