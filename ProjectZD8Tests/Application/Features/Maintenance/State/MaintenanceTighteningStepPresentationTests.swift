import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceTighteningStep` の入力行用の見出しキー・単位・数値・数値の文字列を検証します。
final class MaintenanceTighteningStepPresentationTests: XCTestCase {
    /// 見出しのキーは種類ごとに決まり、書式キーとは別です。
    ///
    /// 責務: トルクと角度で異なる `maintenance.fastener.step.` 配下のキーを返すことを確認します。
    func testLabelLocalizationKeys() {
        let torque = MaintenanceTighteningStep.torque(newtonMeters: 1)
        let angle = MaintenanceTighteningStep.angle(degrees: 1)

        XCTAssertEqual(torque.labelLocalizationKey, "maintenance.fastener.step.torque_label")
        XCTAssertEqual(angle.labelLocalizationKey, "maintenance.fastener.step.angle_label")
        XCTAssertNotEqual(torque.labelLocalizationKey, torque.formatLocalizationKey)
        XCTAssertNotEqual(angle.labelLocalizationKey, angle.formatLocalizationKey)
    }

    /// 単位の記号は、トルクが N·m、角度が ° です。
    ///
    /// 責務: 種類ごとの単位を確認します。
    func testUnitSymbols() {
        XCTAssertEqual(MaintenanceTighteningStep.torque(newtonMeters: 30).unitSymbol, "N·m")
        XCTAssertEqual(MaintenanceTighteningStep.angle(degrees: 90).unitSymbol, "°")
    }

    /// `value` は種類に関わらず中の数値です。
    ///
    /// 責務: 両方の種類で数値を返すことを確認します。
    func testValue() {
        XCTAssertEqual(MaintenanceTighteningStep.torque(newtonMeters: 42.5).value, 42.5)
        XCTAssertEqual(MaintenanceTighteningStep.angle(degrees: 180).value, 180)
    }

    /// 整数の数値は小数点なしで、桁区切りなしの文字列になります。
    ///
    /// 責務: 30・0・1000 の表記を確認します。
    func testValueTextForIntegers() {
        XCTAssertEqual(MaintenanceTighteningStep.torque(newtonMeters: 30).valueText, "30")
        XCTAssertEqual(MaintenanceTighteningStep.angle(degrees: 0).valueText, "0")
        XCTAssertEqual(MaintenanceTighteningStep.angle(degrees: 1000).valueText, "1000")
    }

    /// 小数の数値は、小数部の桁を保ちます。
    ///
    /// 責務: 区切り文字は地域設定で変わるため、桁と長さだけを確認します。
    func testValueTextKeepsFraction() {
        let text = MaintenanceTighteningStep.torque(newtonMeters: 22.5).valueText

        XCTAssertEqual(text.count, 4)
        XCTAssertTrue(text.hasPrefix("22"))
        XCTAssertTrue(text.hasSuffix("5"))
    }
}
