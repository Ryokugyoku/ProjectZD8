import Foundation

/// 車両諸元抽出処理へ渡す非 PII テキストの由来種別です。
nonisolated enum VehicleSpecificationTextSourceKind: String, Equatable, Sendable {
    /// 書類 OCR（PII 除去済み）から得られたテキストです。
    case documentOCR
    /// 検証済み Web ページから取得されたテキストです。
    case webText
}

/// 非 PII テキストから車両諸元候補を構造化抽出するポートです。
nonisolated protocol VehicleSpecificationExtractionPort: Sendable {
    /// 非 PII テキストから車両諸元候補を抽出します。
    ///
    /// 責務: オンデバイス LLM または決定論的ルールを用いて、ユーザー確認前提の諸元候補を返します。
    /// - Parameters:
    ///   - nonPIIText: 個人識別情報を除去済みの入力テキスト。
    ///   - sourceKind: テキストの取得種別（書類 OCR または Web テキスト）。
    ///   - sourceURL: 取得元の検証済み URL（書類 OCR 等の場合は `nil`）。
    ///   - locale: 抽出・言語判定の基準ロケール。
    /// - Returns: 抽出された車両諸元候補。有効な項目が 1 件も得られない場合は `nil`。
    /// - Throws: キャンセル時の `CancellationError` 等。
    func extractSpecification(
        from nonPIIText: String,
        sourceKind: VehicleSpecificationTextSourceKind,
        sourceURL: URL?,
        locale: Locale
    ) async throws -> VehicleSpecificationSuggestion?
}
