import Foundation
import XCTest
@testable import ProjectZD8

/// `VehicleSpecificationVINValidation` の正規化・禁則文字検証・桁数検証・ガイドキーを検証します。
final class VehicleSpecificationVINValidationTests: XCTestCase {
    /// 空白除去・全角半角変換・大文字化の正規化仕様を検証します。
    ///
    /// 責務: 前後空白や全角英数字を含む入力が比較可能な半角大文字へ揃うことを確認します。
    func testNormalizeInputTrimsHalfwidthsAndUppercases() {
        XCTAssertEqual(
            VehicleSpecificationVINValidation.normalizeInput("  ｊｆ１ｚｄ８ａ１０ｎｇ０００００１ \n"),
            "JF1ZD8A10NG000001"
        )
        XCTAssertEqual(VehicleSpecificationVINValidation.normalizeInput("   \t  "), "")
    }

    /// 未入力・禁則文字（I/O/Q・記号）・桁数過不足・有効 17 桁 VIN の全分岐を検証します。
    ///
    /// 責務: 17 桁境界と禁則文字チェックが確実に動作することを確認します。
    func testValidateAllStatusesAndBoundaries() {
        XCTAssertEqual(VehicleSpecificationVINValidation.validate(""), .empty)
        XCTAssertEqual(VehicleSpecificationVINValidation.validate("   "), .empty)

        XCTAssertEqual(VehicleSpecificationVINValidation.validate("JF1ZD8A10NI000001"), .invalidCharacters)
        XCTAssertEqual(VehicleSpecificationVINValidation.validate("JF1ZD8A10NO000001"), .invalidCharacters)
        XCTAssertEqual(VehicleSpecificationVINValidation.validate("JF1ZD8A10NQ000001"), .invalidCharacters)
        XCTAssertEqual(VehicleSpecificationVINValidation.validate("JF1ZD8-10NG000001"), .invalidCharacters)

        XCTAssertEqual(VehicleSpecificationVINValidation.validate("JF1ZD8A10NG00001"), .invalidLength(16))
        XCTAssertEqual(VehicleSpecificationVINValidation.validate("JF1ZD8A10NG0000001"), .invalidLength(18))

        XCTAssertEqual(
            VehicleSpecificationVINValidation.validate(" jf1zd8a10ng000001 "),
            .valid("JF1ZD8A10NG000001")
        )
        XCTAssertEqual(
            VehicleSpecificationVINValidation.normalizedValidVIN("jf1zd8a10ng000001"),
            "JF1ZD8A10NG000001"
        )
        XCTAssertNil(VehicleSpecificationVINValidation.normalizedValidVIN("JF1ZD8A10NI000001"))
        XCTAssertNil(VehicleSpecificationVINValidation.normalizedValidVIN("JF1ZD8A10NG00001"))
        XCTAssertTrue(VehicleSpecificationVINValidation.isReadyForLookup("JF1ZD8A10NG000001"))
        XCTAssertFalse(VehicleSpecificationVINValidation.isReadyForLookup("JF1ZD8A10NI000001"))
    }

    /// 検証状態に対応するフィードバックローカライズキーの全分岐を検証します。
    ///
    /// 責務: `.empty` のみ `nil` で、その他は対応キーを返すことを確認します。
    func testFeedbackKeys() {
        XCTAssertNil(VehicleSpecificationVINValidation.feedbackKey(for: .empty))
        XCTAssertEqual(
            VehicleSpecificationVINValidation.feedbackKey(for: .invalidCharacters),
            "garage.spec_lookup.nhtsa.vin_invalid_characters"
        )
        XCTAssertEqual(
            VehicleSpecificationVINValidation.feedbackKey(for: .invalidLength(10)),
            "garage.spec_lookup.nhtsa.vin_invalid_length"
        )
        XCTAssertEqual(
            VehicleSpecificationVINValidation.feedbackKey(for: .valid("JF1ZD8A10NG000001")),
            "garage.spec_lookup.nhtsa.vin_valid"
        )
    }
}
