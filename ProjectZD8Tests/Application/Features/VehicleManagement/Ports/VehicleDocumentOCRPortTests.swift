import Foundation
import XCTest
@testable import ProjectZD8

/// `VehicleDocumentKind`・`VehicleDocumentSource`・`VehicleDocumentOCRError` の仕様を検証します。
final class VehicleDocumentOCRPortTests: XCTestCase {
    /// `VehicleDocumentKind` と `VehicleDocumentOCRError` の全ケースが区別されることを検証します。
    ///
    /// 責務: 書類種別 rawValue と、生テキストを含まない OCR エラー種別の等価性を確認します。
    func testKindAndOCRErrorEquatableCases() {
        XCTAssertEqual(VehicleDocumentKind.image.rawValue, "image")
        XCTAssertEqual(VehicleDocumentKind.pdf.rawValue, "pdf")
        XCTAssertNotEqual(VehicleDocumentKind.image, .pdf)

        let errors: [VehicleDocumentOCRError] = [
            .emptyInput,
            .fileTooLarge,
            .unreadableDocument,
            .emptyRecognizedText,
            .recognitionFailed,
        ]
        XCTAssertEqual(Set(errors.map { String(describing: $0) }).count, 5)
        XCTAssertEqual(VehicleDocumentOCRError.emptyInput, .emptyInput)
        XCTAssertNotEqual(VehicleDocumentOCRError.emptyInput, .recognitionFailed)
    }

    /// `VehicleDocumentSource` の `.data` および `.fileURL` ケース保持内容を検証します。
    ///
    /// 責務: バイナリ入力とファイル URL 入力の両ケースで種別が正しく保持されることを確認します。
    func testDocumentSourceCases() throws {
        let dataSource = VehicleDocumentSource.data(Data([0x01, 0x02]), kind: .image)
        if case let .data(data, kind) = dataSource {
            XCTAssertEqual(data, Data([0x01, 0x02]))
            XCTAssertEqual(kind, .image)
        } else {
            XCTFail("Expected .data case")
        }

        let url = try XCTUnwrap(URL(string: "file:///tmp/sample.pdf"))
        let fileSource = VehicleDocumentSource.fileURL(url, kind: .pdf)
        if case let .fileURL(resolvedURL, kind) = fileSource {
            XCTAssertEqual(resolvedURL, url)
            XCTAssertEqual(kind, .pdf)
        } else {
            XCTFail("Expected .fileURL case")
        }
    }
}
