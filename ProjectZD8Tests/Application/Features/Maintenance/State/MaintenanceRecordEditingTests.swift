import XCTest
import ZD8Domain
@testable import ProjectZD8

/// `MaintenanceRecordEditing` が状態と実施者を入力欄の値へ相互変換する規則を検証します。
final class MaintenanceRecordEditingTests: XCTestCase {
    /// 作業中の状態だけが `isInProgress` です。
    ///
    /// 責務: 状態から真偽への変換を確認します。
    func testIsInProgress() {
        XCTAssertTrue(MaintenanceRecordEditing.isInProgress(.inProgress))
        XCTAssertFalse(MaintenanceRecordEditing.isInProgress(.completed))
    }

    /// 真偽から状態へ戻せます。
    ///
    /// 責務: 真偽から状態への変換を確認します。
    func testStatusFromFlag() {
        XCTAssertEqual(MaintenanceRecordEditing.status(isInProgress: true), .inProgress)
        XCTAssertEqual(MaintenanceRecordEditing.status(isInProgress: false), .completed)
    }

    /// 店の実施者だけが `isShop` です。名前が空でも店です。
    ///
    /// 責務: 実施者から店かどうかへの変換を確認します。
    func testIsShop() {
        XCTAssertFalse(MaintenanceRecordEditing.isShop(.selfService))
        XCTAssertTrue(MaintenanceRecordEditing.isShop(.shop(name: "整備工場")))
        XCTAssertTrue(MaintenanceRecordEditing.isShop(.shop(name: "")))
    }

    /// 店名は店の名前を返し、自分なら空文字です。
    ///
    /// 責務: 実施者から店名への変換を確認します。
    func testShopName() {
        XCTAssertEqual(MaintenanceRecordEditing.shopName(.selfService), "")
        XCTAssertEqual(MaintenanceRecordEditing.shopName(.shop(name: "整備工場")), "整備工場")
        XCTAssertEqual(MaintenanceRecordEditing.shopName(.shop(name: "")), "")
    }

    /// 自分なら店名の入力は無視されます。
    ///
    /// 責務: `isShop` が false の時の実施者を確認します。
    func testPerformerSelfIgnoresShopName() {
        XCTAssertEqual(MaintenanceRecordEditing.performer(isShop: false, shopName: ""), .selfService)
        XCTAssertEqual(MaintenanceRecordEditing.performer(isShop: false, shopName: "残った店名"), .selfService)
    }

    /// 店なら名前を入力のまま持ちます。空でも `.shop(name: "")` で、空白も整えません。
    ///
    /// 責務: `isShop` が true の時の実施者を確認します。
    func testPerformerShopKeepsNameAsTyped() {
        XCTAssertEqual(MaintenanceRecordEditing.performer(isShop: true, shopName: "整備工場"), .shop(name: "整備工場"))
        XCTAssertEqual(MaintenanceRecordEditing.performer(isShop: true, shopName: ""), .shop(name: ""))
        XCTAssertEqual(MaintenanceRecordEditing.performer(isShop: true, shopName: "  店 "), .shop(name: "  店 "))
    }
}
