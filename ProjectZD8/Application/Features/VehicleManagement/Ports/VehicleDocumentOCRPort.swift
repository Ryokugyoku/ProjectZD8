import Foundation

/// OCR 対象書類のファイル種別です。
nonisolated enum VehicleDocumentKind: String, Equatable, Sendable {
    /// JPEG / PNG / HEIC 等のラスター画像です。
    case image
    /// PDF 書類です。
    case pdf
}

/// OCR 処理へ渡す車両書類の入力元です。
nonisolated enum VehicleDocumentSource: Sendable {
    /// メモリ上のバイナリデータと種別の組です。
    case data(Data, kind: VehicleDocumentKind)
    /// 選択されたローカルファイル URL と種別の組です。
    case fileURL(URL, kind: VehicleDocumentKind)
}

/// 書類 OCR 処理で発生しうる、生テキストを含まない失敗理由です。
nonisolated enum VehicleDocumentOCRError: Error, Equatable, Sendable {
    /// 入力データが空でした。
    case emptyInput
    /// 許容上限を超えるファイルサイズでした。
    case fileTooLarge
    /// 画像または PDF をデコードできませんでした。
    case unreadableDocument
    /// 認識可能な文字が 1 件も検出されませんでした。
    case emptyRecognizedText
    /// テキスト認識エンジンの実行に失敗しました。
    case recognitionFailed
}

/// 車両書類（画像または PDF）から個人情報除去済みの非 PII テキストを抽出するポートです。
nonisolated protocol VehicleDocumentOCRPort: Sendable {
    /// 書類から PII を除去した認識テキストを抽出します。
    ///
    /// 責務: 画像・PDF を端末内で OCR し、個人識別情報を除去したテキストだけを返します。
    /// - Parameter source: 読み取り対象の画像または PDF の入力元。
    /// - Returns: 個人識別情報除去・マスク済みのテキスト。
    /// - Throws: 生テキストを一切含まない `VehicleDocumentOCRError` または `CancellationError`。
    func extractNonPIIText(from source: VehicleDocumentSource) async throws -> String
}
