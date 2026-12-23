import Foundation
import XCTest
@testable import ProjectZD8

/// `VehicleSpecificationQuery` の既定値（特に `allowVINTransmission == false`）と `Equatable` を検証します。
final class VehicleSpecificationLookupPortTests: XCTestCase {
    /// 既定初期化時に `allowVINTransmission` が必ず `false` かつ他任意項目が `nil` であることを検証します。
    ///
    /// 責務: VIN 外部送信が既定で禁止されている不変条件を保証します。
    func testDefaultQueryDisablesVINTransmission() {
        let query = VehicleSpecificationQuery()

        XCTAssertNil(query.vin)
        XCTAssertNil(query.modelCode)
        XCTAssertNil(query.manufacturer)
        XCTAssertNil(query.name)
        XCTAssertNil(query.modelYear)
        XCTAssertEqual(query.locale, .autoupdatingCurrent)
        XCTAssertFalse(query.allowVINTransmission)
    }

    /// 引数指定時の保持値と `Equatable` の比較挙動を検証します。
    ///
    /// 責務: クエリ全フィールドおよび `allowVINTransmission` フラグの差分検出を確認します。
    func testExplicitInitializationAndEquatable() {
        let jaLocale = Locale(identifier: "ja_JP")
        let base = VehicleSpecificationQuery(
            vin: "JF1ZD8A10N9001234",
            modelCode: "3BA-ZD8",
            manufacturer: "Subaru",
            name: "BRZ",
            modelYear: 2023,
            locale: jaLocale,
            allowVINTransmission: false
        )
        let identical = VehicleSpecificationQuery(
            vin: "JF1ZD8A10N9001234",
            modelCode: "3BA-ZD8",
            manufacturer: "Subaru",
            name: "BRZ",
            modelYear: 2023,
            locale: jaLocale,
            allowVINTransmission: false
        )
        let vinAllowed = VehicleSpecificationQuery(
            vin: "JF1ZD8A10N9001234",
            modelCode: "3BA-ZD8",
            manufacturer: "Subaru",
            name: "BRZ",
            modelYear: 2023,
            locale: jaLocale,
            allowVINTransmission: true
        )

        XCTAssertEqual(base, identical)
        XCTAssertNotEqual(base, vinAllowed)
        XCTAssertTrue(vinAllowed.allowVINTransmission)
        XCTAssertEqual(base.modelYear, 2023)
    }
}
