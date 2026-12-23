import CoreGraphics
import Foundation
import ImageIO
import Vision

/// `Vision`（`VNRecognizeTextRequest`）で書類を OCR し、直後に PII フィルタを適用するアダプターです。
nonisolated struct VisionVehicleDocumentOCRAdapter: VehicleDocumentOCRPort {
    /// `CGImage` と EXIF 回転向きから認識文字列行を抽出するクロージャ型です。
    typealias ImageTextRecognizer = @Sendable (CGImage, CGImagePropertyOrientation) throws -> [String]

    /// PDF ページ描画時の長辺ピクセル上限（巨大ページによる OOM 防止）です。
    static let maximumPDFRenderPixelLength: CGFloat = 4_096
    /// ラスター画像デコード時の長辺ピクセル上限（デコード爆弾による OOM 防止）です。
    static let maximumImagePixelLength: Int = 4_096

    /// 読み取りを許容する最大データ容量（バイト）です。
    private let maximumByteCount: Int
    /// PDF 入力時に処理する最大ページ数です。
    private let maximumPDFPages: Int
    /// 生テキストへ即座に適用する PII フィルタです。
    private let piiFilter: VehicleDocumentPIIFilter
    /// 単一画像をテキスト行配列へ変換する認識処理です。
    private let imageRecognizer: ImageTextRecognizer

    /// 書類 OCR アダプターを生成します。
    ///
    /// 責務: 容量・ページ数上限、PII フィルタ、差し替え可能な画像テキスト認識処理を固定します。
    /// - Parameters:
    ///   - maximumByteCount: 許容する最大入力サイズ（既定 20MB）。
    ///   - maximumPDFPages: 読み取る PDF の最大ページ数（既定 10 ページ）。
    ///   - piiFilter: 認識結果へ適用する PII フィルタ。
    ///   - imageRecognizer: テスト時に差し替え可能な画像テキスト認識クロージャ。
    init(
        maximumByteCount: Int = 20 * 1_024 * 1_024,
        maximumPDFPages: Int = 10,
        piiFilter: VehicleDocumentPIIFilter = .init(),
        imageRecognizer: @escaping ImageTextRecognizer = VisionVehicleDocumentOCRAdapter.recognizeTextWithVision
    ) {
        self.maximumByteCount = max(1, maximumByteCount)
        self.maximumPDFPages = max(1, maximumPDFPages)
        self.piiFilter = piiFilter
        self.imageRecognizer = imageRecognizer
    }

    /// 画像または PDF から PII を除去した認識テキストを返します。
    ///
    /// 責務: 原本バイナリを一時スコープでのみ扱い、OCR 結果へ即座に PII フィルタを適用して生テキストや原本を保持しません。
    /// - Parameter source: 読み取り対象の画像または PDF 入力元。
    /// - Returns: PII を除去・マスクしたテキスト。
    /// - Throws: 生テキストを含まない `VehicleDocumentOCRError` または `CancellationError`。
    func extractNonPIIText(from source: VehicleDocumentSource) async throws -> String {
        try Task.checkCancellation()
        let lines = try recognizeLines(from: source)
        try Task.checkCancellation()
        let sanitized = piiFilter
            .sanitize(lines.joined(separator: "\n"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sanitized.isEmpty else {
            throw VehicleDocumentOCRError.emptyRecognizedText
        }
        return sanitized
    }

    /// 入力ソースから原本データを一時読込し、種別ごとに文字行を認識します。
    ///
    /// 責務: 入力データの容量検証と種別別デコードを実行し、関数終了時に原本データを破棄します。
    private func recognizeLines(from source: VehicleDocumentSource) throws -> [String] {
        let loaded = try loadValidatedData(from: source)
        switch loaded.kind {
        case .image:
            return try recognizeImageLines(from: loaded.data)
        case .pdf:
            return try recognizePDFLines(from: loaded.data)
        }
    }

    /// 入力元から容量上限内のデータと種別を取得します。
    ///
    /// 責務: セキュリティスコープ付き URL への一時アクセスを含め、空データ・容量超過を事前に拒否します。
    private func loadValidatedData(
        from source: VehicleDocumentSource
    ) throws -> (data: Data, kind: VehicleDocumentKind) {
        let rawData: Data
        let kind: VehicleDocumentKind
        switch source {
        case let .data(data, documentKind):
            rawData = data
            kind = documentKind
        case let .fileURL(url, documentKind):
            rawData = try readData(at: url)
            kind = documentKind
        }
        guard !rawData.isEmpty else {
            throw VehicleDocumentOCRError.emptyInput
        }
        guard rawData.count <= maximumByteCount else {
            throw VehicleDocumentOCRError.fileTooLarge
        }
        return (rawData, kind)
    }

    /// ファイル URL からセキュリティスコープ付きでバイナリを読み込みます。
    ///
    /// 責務: ファイル容量を確認しつつ一時読込を行い、アクセス権を確実に解放します。
    private func readData(at url: URL) throws -> Data {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let values = try url.resourceValues(forKeys: [.fileSizeKey])
            if let fileSize = values.fileSize, fileSize > maximumByteCount {
                throw VehicleDocumentOCRError.fileTooLarge
            }
            return try Data(contentsOf: url)
        } catch let error as VehicleDocumentOCRError {
            throw error
        } catch {
            throw VehicleDocumentOCRError.unreadableDocument
        }
    }

    /// 画像データから長辺上限内で `CGImage` と EXIF 向きを抽出し、テキスト認識を実行します。
    ///
    /// 責務: `ImageIO` のサムネイル生成で最大ピクセル数を制限しつつ、元の回転属性を保って認識させます。
    private func recognizeImageLines(from data: Data) throws -> [String] {
        guard let imageSource = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = decodeBoundedCGImage(from: imageSource)
        else {
            throw VehicleDocumentOCRError.unreadableDocument
        }
        let orientation = extractOrientation(from: imageSource)
        return try performRecognition(on: cgImage, orientation: orientation)
    }

    /// `CGImageSource` から長辺 `maximumImagePixelLength` 以内の `CGImage` を安全に生成します。
    ///
    /// 責務: 高解像度画像の直接デコードによる OOM を防ぐため、サムネイル縮小またはピクセル寸法確認後のデコードのみ許可します。
    private func decodeBoundedCGImage(from imageSource: CGImageSource) -> CGImage? {
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: Self.maximumImagePixelLength,
            kCGImageSourceCreateThumbnailWithTransform: false,
            kCGImageSourceShouldCacheImmediately: false,
        ]
        if let thumbnail = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, thumbnailOptions as CFDictionary) {
            return thumbnail
        }
        guard let properties = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0,
              max(width, height) <= Self.maximumImagePixelLength
        else {
            return nil
        }
        return CGImageSourceCreateImageAtIndex(imageSource, 0, nil)
    }

    /// `CGImageSource` のメタデータから EXIF 回転向きを取り出します。
    ///
    /// 責務: `kCGImagePropertyOrientation` が存在しない場合でも安全に `.up` へフォールバックします。
    private func extractOrientation(from imageSource: CGImageSource) -> CGImagePropertyOrientation {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any],
              let rawValue = properties[kCGImagePropertyOrientation] as? UInt32,
              let orientation = CGImagePropertyOrientation(rawValue: rawValue)
        else {
            return .up
        }
        return orientation
    }

    /// PDF データの先頭ページ群を画像化してテキスト認識を実行します。
    ///
    /// 責務: ページ数上限内で `CGPDFDocument` の各ページを描画し、認識行を収集します。
    private func recognizePDFLines(from data: Data) throws -> [String] {
        guard let provider = CGDataProvider(data: data as CFData),
              let pdfDocument = CGPDFDocument(provider),
              pdfDocument.numberOfPages > 0
        else {
            throw VehicleDocumentOCRError.unreadableDocument
        }
        let pageLimit = min(pdfDocument.numberOfPages, maximumPDFPages)
        var collectedLines: [String] = []
        for pageIndex in 1...pageLimit {
            try Task.checkCancellation()
            guard let page = pdfDocument.page(at: pageIndex),
                  let renderedImage = renderPDFPage(page)
            else {
                continue
            }
            let pageLines = try performRecognition(on: renderedImage, orientation: .up)
            collectedLines.append(contentsOf: pageLines)
        }
        return collectedLines
    }

    /// 1 ページ分の PDF ページを `/Rotate` 属性およびピクセル上限を考慮してラスター画像へ描画します。
    ///
    /// 責務: 回転角度を反映した上で長辺 `maximumPDFRenderPixelLength` 以内に縮小描画し、巨大ページによる OOM を防ぎます。
    private func renderPDFPage(_ page: CGPDFPage) -> CGImage? {
        let mediaBox = page.getBoxRect(.mediaBox)
        guard mediaBox.width > 0, mediaBox.height > 0 else {
            return nil
        }
        let isQuarterRotated = (page.rotationAngle % 180) != 0
        let targetWidth = isQuarterRotated ? mediaBox.height : mediaBox.width
        let targetHeight = isQuarterRotated ? mediaBox.width : mediaBox.height
        let maxDimension = max(targetWidth, targetHeight)
        guard maxDimension > 0 else {
            return nil
        }
        let scale = min(2.0, Self.maximumPDFRenderPixelLength / maxDimension)
        let width = max(1, Int(ceil(targetWidth * scale)))
        let height = max(1, Int(ceil(targetHeight * scale)))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        let targetRect = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(targetRect)
        let transform = page.getDrawingTransform(.mediaBox, rect: targetRect, rotate: 0, preserveAspectRatio: true)
        context.concatenate(transform)
        context.drawPDFPage(page)
        return context.makeImage()
    }

    /// `imageRecognizer` を呼び出し、失敗時は生テキストを含まないエラーへ変換します。
    ///
    /// 責務: 認識失敗やキャンセルを安全に写像して上位へ伝播します。
    private func performRecognition(
        on cgImage: CGImage,
        orientation: CGImagePropertyOrientation
    ) throws -> [String] {
        do {
            return try imageRecognizer(cgImage, orientation)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as VehicleDocumentOCRError {
            throw error
        } catch {
            throw VehicleDocumentOCRError.recognitionFailed
        }
    }

    /// `VNRecognizeTextRequest` を用いて `CGImage` からテキスト行を抽出します。
    ///
    /// 責務: 画像の EXIF 向きを反映して日本語・英語を高精度モードで OCR 認識し、認識文字列行を返します。
    static func recognizeTextWithVision(
        from cgImage: CGImage,
        orientation: CGImagePropertyOrientation = .up
    ) throws -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["ja-JP", "en-US"]
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
        try handler.perform([request])
        guard let observations = request.results else {
            return []
        }
        return observations.compactMap { $0.topCandidates(1).first?.string }
    }
}
