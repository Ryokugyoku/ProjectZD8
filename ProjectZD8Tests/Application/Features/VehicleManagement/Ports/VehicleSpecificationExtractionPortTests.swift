import XCTest
@testable import ProjectZD8

/// `VehicleSpecificationTextSourceKind` の定義と等価性を検証します。
final class VehicleSpecificationExtractionPortTests: XCTestCase {
    /// テキスト由来種別 enum の全ケースと rawValue を検証します。
    ///
    /// 責務: 書類 OCR と Web テキストの識別子が設計仕様どおりであることを確認します。
    func testTextSourceKindCases() {
        XCTAssertEqual(VehicleSpecificationTextSourceKind.documentOCR.rawValue, "documentOCR")
        XCTAssertEqual(VehicleSpecificationTextSourceKind.webText.rawValue, "webText")
        XCTAssertEqual(VehicleSpecificationTextSourceKind.documentOCR, .documentOCR)
        XCTAssertNotEqual(VehicleSpecificationTextSourceKind.documentOCR, .webText)
    }
}
