import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import XCTest
import os
@testable import ProjectZD8

/// `VisionVehicleDocumentOCRAdapter` の画像/PDF 抽出・PII 即除去・境界エラー・キャンセル伝播を検証します。
final class VisionVehicleDocumentOCRAdapterTests: XCTestCase {
    private struct StubRecognizerError: Error, LocalizedError {
        let errorDescription: String?
    }

    /// 画像データ入力で認識テキスト抽出直後に PII がマスクされることを検証します。
    ///
    /// 責務: 画像デコード・認識ハンドラ呼び出し・PII 即時マスクの正常経路を確認します。
    func testExtractNonPIITextFromImageDataAppliesPIIFilter() async throws {
        let pngData = try makePNGData(width: 4, height: 4)
        let capturedSizes = OSAllocatedUnfairLock(initialState: [CGSize]())
        let adapter = VisionVehicleDocumentOCRAdapter { image, orientation in
            XCTAssertEqual(orientation, .up)
            capturedSizes.withLock { $0.append(CGSize(width: image.width, height: image.height)) }
            return [
                "車名: スバル",
                "型式: 3BA-ZD8",
                "車台番号: ZD8-012345",
                "所有者の氏名: 山田太郎",
                "メール: owner@example.com",
            ]
        }

        let extracted = try await adapter.extractNonPIIText(from: .data(pngData, kind: .image))

        XCTAssertEqual(capturedSizes.withLock { $0 }, [CGSize(width: 4, height: 4)])
        XCTAssertTrue(extracted.contains("型式: 3BA-ZD8"))
        XCTAssertFalse(extracted.contains("012345"))
        XCTAssertFalse(extracted.contains("山田太郎"))
        XCTAssertFalse(extracted.contains("owner@example.com"))
    }

    /// ファイル URL 入力の正常読み込み・未存在エラー・サイズ上限超過エラーを検証します。
    ///
    /// 責務: `.fileURL` 経路のセキュリティスコープ解放・ファイル容量検証・エラー写像を確認します。
    func testExtractNonPIITextFromFileURLAndFileErrorBoundaries() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let imageURL = tempDir.appendingPathComponent("valid.png")
        let pngData = try makePNGData(width: 2, height: 2)
        try pngData.write(to: imageURL)

        let adapter = VisionVehicleDocumentOCRAdapter(maximumByteCount: max(pngData.count, 512)) { _, _ in
            ["Make: Subaru", "Model: BRZ"]
        }
        let text = try await adapter.extractNonPIIText(from: .fileURL(imageURL, kind: .image))
        XCTAssertEqual(text, "Make: Subaru\nModel: BRZ")

        let missingURL = tempDir.appendingPathComponent("missing.png")
        await assertThrowsOCRError(.unreadableDocument) {
            try await adapter.extractNonPIIText(from: .fileURL(missingURL, kind: .image))
        }

        let tinyLimitAdapter = VisionVehicleDocumentOCRAdapter(maximumByteCount: 8) { _, _ in ["ignored"] }
        await assertThrowsOCRError(.fileTooLarge) {
            try await tinyLimitAdapter.extractNonPIIText(from: .fileURL(imageURL, kind: .image))
        }
    }

    /// PDF 入力で `maximumPDFPages` 上限までのページのみ認識されることを検証します。
    ///
    /// 責務: PDF レンダリングとページ数上限の境界制御を確認します。
    func testExtractNonPIITextFromPDFRespectsMaximumPages() async throws {
        let pdfData = try makePDFData(pageCount: 4)
        let callCount = OSAllocatedUnfairLock(initialState: 0)
        let adapter = VisionVehicleDocumentOCRAdapter(maximumPDFPages: 2) { _, _ in
            let pageNumber = callCount.withLock { count -> Int in
                count += 1
                return count
            }
            return ["Page \(pageNumber) 型式: 3BA-ZD8"]
        }

        let extracted = try await adapter.extractNonPIIText(from: .data(pdfData, kind: .pdf))

        XCTAssertEqual(callCount.withLock { $0 }, 2)
        XCTAssertTrue(extracted.contains("Page 1"))
        XCTAssertTrue(extracted.contains("Page 2"))
        XCTAssertFalse(extracted.contains("Page 3"))
    }

    /// 空入力・容量超過・不正バイト列・空認識結果の各異常系エラーを検証します。
    ///
    /// 責務: 不正入力時に生テキストを漏らさず規定の `VehicleDocumentOCRError` へ変換することを確認します。
    func testInvalidInputAndEmptyRecognitionErrors() async throws {
        let adapter = VisionVehicleDocumentOCRAdapter(maximumByteCount: 16) { _, _ in ["   \n  "] }

        await assertThrowsOCRError(.emptyInput) {
            try await adapter.extractNonPIIText(from: .data(Data(), kind: .image))
        }
        await assertThrowsOCRError(.fileTooLarge) {
            try await adapter.extractNonPIIText(from: .data(Data(repeating: 0xAA, count: 17), kind: .image))
        }
        await assertThrowsOCRError(.unreadableDocument) {
            try await adapter.extractNonPIIText(from: .data(Data("not-an-image".utf8), kind: .image))
        }
        await assertThrowsOCRError(.unreadableDocument) {
            try await adapter.extractNonPIIText(from: .data(Data("not-a-pdf".utf8), kind: .pdf))
        }

        let pngData = try makePNGData(width: 2, height: 2)
        let largeLimitAdapter = VisionVehicleDocumentOCRAdapter(maximumByteCount: 4_096) { _, _ in ["  \n\t "] }
        await assertThrowsOCRError(.emptyRecognizedText) {
            try await largeLimitAdapter.extractNonPIIText(from: .data(pngData, kind: .image))
        }
    }

    /// 認識エラー時にエラー文面へ生 OCR テキストが漏洩せず、専用エラーは透過することを検証します。
    ///
    /// 責務: 生テキスト非漏洩方針および `VehicleDocumentOCRError` の直接伝播を確認します。
    func testRecognitionErrorDoesNotLeakRawText() async throws {
        let pngData = try makePNGData(width: 2, height: 2)
        let secretRawText = "SECRET_RAW_OCR_NAME_YAMADA_TARO"
        let failingAdapter = VisionVehicleDocumentOCRAdapter { _, _ in
            throw StubRecognizerError(errorDescription: secretRawText)
        }

        do {
            _ = try await failingAdapter.extractNonPIIText(from: .data(pngData, kind: .image))
            XCTFail("Expected VehicleDocumentOCRError.recognitionFailed")
        } catch let error as VehicleDocumentOCRError {
            XCTAssertEqual(error, .recognitionFailed)
            XCTAssertFalse(String(describing: error).contains(secretRawText))
            XCTAssertFalse(error.localizedDescription.contains(secretRawText))
        }

        let directErrorAdapter = VisionVehicleDocumentOCRAdapter { _, _ in
            throw VehicleDocumentOCRError.emptyRecognizedText
        }
        await assertThrowsOCRError(.emptyRecognizedText) {
            try await directErrorAdapter.extractNonPIIText(from: .data(pngData, kind: .image))
        }
    }

    /// 実行前キャンセルおよび認識中の `CancellationError` がそのまま伝播することを検証します。
    ///
    /// 責務: タスクキャンセル時にエラーが潰されず `CancellationError` として上位へ戻ることを確認します。
    func testCancellationPropagation() async throws {
        let pngData = try makePNGData(width: 2, height: 2)
        let throwingCancelAdapter = VisionVehicleDocumentOCRAdapter { _, _ in
            throw CancellationError()
        }

        do {
            _ = try await throwingCancelAdapter.extractNonPIIText(from: .data(pngData, kind: .image))
            XCTFail("Expected CancellationError")
        } catch is CancellationError {
            // Expected
        }

        let preCancelledTask = Task {
            try await withTaskCancellationHandler {
                let adapter = VisionVehicleDocumentOCRAdapter { _, _ in ["should-not-run"] }
                return try await adapter.extractNonPIIText(from: .data(pngData, kind: .image))
            } onCancel: {}
        }
        preCancelledTask.cancel()
        do {
            _ = try await preCancelledTask.value
            XCTFail("Expected CancellationError for pre-cancelled task")
        } catch is CancellationError {
            // Expected
        }
    }

    /// 画像の EXIF 回転向きがハンドラへ引き渡され、巨大 PDF が長辺 4,096px 以下へクランプされることを検証します。
    ///
    /// 責務: `kCGImagePropertyOrientation` の透過引き渡しと `maximumPDFRenderPixelLength` 制限による OOM 防止を確認します。
    func testExtractNonPIITextPassesEXIFOrientationAndClampsOversizedPDF() async throws {
        let rotatedPNG = try makePNGData(width: 4, height: 4, orientation: .right)
        let capturedOrientations = OSAllocatedUnfairLock(initialState: [CGImagePropertyOrientation]())
        let capturedSizes = OSAllocatedUnfairLock(initialState: [CGSize]())
        let adapter = VisionVehicleDocumentOCRAdapter { image, orientation in
            capturedOrientations.withLock { $0.append(orientation) }
            capturedSizes.withLock { $0.append(CGSize(width: image.width, height: image.height)) }
            return ["型式: 3BA-ZD8"]
        }

        _ = try await adapter.extractNonPIIText(from: .data(rotatedPNG, kind: .image))
        let oversizedPDF = try makePDFData(
            pageCount: 1,
            mediaBox: CGRect(x: 0, y: 0, width: 3_000, height: 6_000)
        )
        _ = try await adapter.extractNonPIIText(from: .data(oversizedPDF, kind: .pdf))

        let orientations = capturedOrientations.withLock { $0 }
        let sizes = capturedSizes.withLock { $0 }
        XCTAssertEqual(orientations, [.right, .up])
        XCTAssertEqual(sizes.count, 2)
        let pdfSize = try XCTUnwrap(sizes.last)
        XCTAssertLessThanOrEqual(
            max(pdfSize.width, pdfSize.height),
            VisionVehicleDocumentOCRAdapter.maximumPDFRenderPixelLength
        )
        XCTAssertEqual(pdfSize.height, VisionVehicleDocumentOCRAdapter.maximumPDFRenderPixelLength, accuracy: 1.0)
        XCTAssertEqual(pdfSize.width, 2_048, accuracy: 1.0)
    }

    /// バイト上限ちょうど（`== maximumByteCount`）の許容境界と `0` 指定時の下限クランプを検証します。
    ///
    /// 責務: `.data` / `.fileURL` 双方で上限同値が成功し、`maximumByteCount: 0` / `maximumPDFPages: 0` が `1` に補正されることを確認します。
    func testExtractNonPIITextAcceptsExactByteLimitAndClampsMinimumOptions() async throws {
        let pngData = try makePNGData(width: 2, height: 2)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let fileURL = tempDir.appendingPathComponent("exact.png")
        try pngData.write(to: fileURL)

        let exactAdapter = VisionVehicleDocumentOCRAdapter(maximumByteCount: pngData.count) { _, _ in
            ["Make: Subaru"]
        }
        let fromData = try await exactAdapter.extractNonPIIText(from: .data(pngData, kind: .image))
        let fromFile = try await exactAdapter.extractNonPIIText(from: .fileURL(fileURL, kind: .image))
        XCTAssertEqual(fromData, "Make: Subaru")
        XCTAssertEqual(fromFile, "Make: Subaru")

        let clampedAdapter = VisionVehicleDocumentOCRAdapter(
            maximumByteCount: 0,
            maximumPDFPages: 0
        ) { _, _ in ["Page 1"] }
        await assertThrowsOCRError(.fileTooLarge) {
            try await clampedAdapter.extractNonPIIText(from: .data(Data([0x01, 0x02]), kind: .image))
        }
        let pdfData = try makePDFData(pageCount: 2)
        let pdfClampedAdapter = VisionVehicleDocumentOCRAdapter(maximumByteCount: pdfData.count, maximumPDFPages: 0) { _, _ in
            ["Page"]
        }
        let pdfText = try await pdfClampedAdapter.extractNonPIIText(from: .data(pdfData, kind: .pdf))
        XCTAssertEqual(pdfText, "Page")
    }

    /// 長辺 `4,096 px` 超ラスター画像のダウンスケール上限および PDF `/Rotate` 属性の反映を検証します。
    ///
    /// 責務: 巨大画像デコード時の OOM 防御上限と、90 度回転指定 PDF の縦横入替描画を確認します。
    func testOversizedImageDownscaleAndPDFRotation() async throws {
        let oversizedPNG = try makePNGData(width: 5_000, height: 1_000)
        let capturedSizes = OSAllocatedUnfairLock(initialState: [CGSize]())
        let adapter = VisionVehicleDocumentOCRAdapter { image, _ in
            capturedSizes.withLock { $0.append(CGSize(width: image.width, height: image.height)) }
            return ["Make: Subaru"]
        }

        _ = try await adapter.extractNonPIIText(from: .data(oversizedPNG, kind: .image))

        let basePDF = try makePDFData(pageCount: 1, mediaBox: CGRect(x: 0, y: 0, width: 200, height: 100))
        let pdfDoc = try XCTUnwrap(PDFDocument(data: basePDF))
        let page = try XCTUnwrap(pdfDoc.page(at: 0))
        page.rotation = 90
        let rotatedPDFData = try XCTUnwrap(pdfDoc.dataRepresentation())
        _ = try await adapter.extractNonPIIText(from: .data(rotatedPDFData, kind: .pdf))

        let sizes = capturedSizes.withLock { $0 }
        XCTAssertEqual(sizes.count, 2)
        let imageSize = try XCTUnwrap(sizes.first)
        XCTAssertLessThanOrEqual(
            Int(max(imageSize.width, imageSize.height)),
            VisionVehicleDocumentOCRAdapter.maximumImagePixelLength
        )
        XCTAssertEqual(imageSize.width, CGFloat(VisionVehicleDocumentOCRAdapter.maximumImagePixelLength), accuracy: 2.0)

        let rotatedPDFSize = try XCTUnwrap(sizes.last)
        XCTAssertEqual(rotatedPDFSize.width, 200, accuracy: 1.0)
        XCTAssertEqual(rotatedPDFSize.height, 400, accuracy: 1.0)
    }

    /// 指定エラー型と一致することを非同期クロージャから検証します。
    ///
    /// 責務: `VehicleDocumentOCRError` 検証の重複コードを削減します。
    private func assertThrowsOCRError(
        _ expected: VehicleDocumentOCRError,
        file: StaticString = #filePath,
        line: UInt = #line,
        operation: () async throws -> String
    ) async {
        do {
            _ = try await operation()
            XCTFail("Expected error \(expected)", file: file, line: line)
        } catch let actual as VehicleDocumentOCRError {
            XCTAssertEqual(actual, expected, file: file, line: line)
        } catch {
            XCTFail("Unexpected error \(error)", file: file, line: line)
        }
    }

    /// メモリ上に単色 PNG 画像バイナリ（任意で EXIF 向き属性付き）を生成します。
    ///
    /// 責務: 外部画像ファイルに依存しない決定論的テスト入力を提供します。
    private func makePNGData(
        width: Int,
        height: Int,
        orientation: CGImagePropertyOrientation? = nil
    ) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let image = context.makeImage() else {
            throw VehicleDocumentOCRError.unreadableDocument
        }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw VehicleDocumentOCRError.unreadableDocument
        }
        let properties: CFDictionary? = orientation.map {
            [kCGImagePropertyOrientation: $0.rawValue] as CFDictionary
        }
        CGImageDestinationAddImage(destination, image, properties)
        guard CGImageDestinationFinalize(destination) else {
            throw VehicleDocumentOCRError.unreadableDocument
        }
        return data as Data
    }

    /// メモリ上に指定ページ数・領域サイズの PDF バイナリを生成します。
    ///
    /// 責務: 複数ページ PDF とページ上限・描画サイズ上限処理を決定論的に検証するための入力を生成します。
    private func makePDFData(
        pageCount: Int,
        mediaBox initialMediaBox: CGRect = CGRect(x: 0, y: 0, width: 100, height: 100)
    ) throws -> Data {
        let data = NSMutableData()
        var mediaBox = initialMediaBox
        guard let consumer = CGDataConsumer(data: data),
              let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil)
        else {
            throw VehicleDocumentOCRError.unreadableDocument
        }
        for _ in 0..<pageCount {
            context.beginPDFPage(nil)
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            context.fill(mediaBox)
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }
}
