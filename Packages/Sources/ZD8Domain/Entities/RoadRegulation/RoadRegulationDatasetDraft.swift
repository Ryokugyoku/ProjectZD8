import Foundation

/// 取り込みを始める版の情報(取り込み前に分かっているもの)です。
nonisolated public struct RoadRegulationDatasetDraft: Equatable, Sendable {
    /// 都道府県。
    public let prefecture: JapanesePrefectureCode
    /// 配布の公開時刻の印(12桁。例 "202611010000")。
    public let publicationStamp: String
    /// ZIP の取得元 URL。
    public let sourceURL: URL
    /// ZIP を受け取った時刻。
    public let downloadedAt: Date

    /// 各項目を指定して `RoadRegulationDatasetDraft` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        prefecture: JapanesePrefectureCode,
        publicationStamp: String,
        sourceURL: URL,
        downloadedAt: Date
    ) {
        self.prefecture = prefecture
        self.publicationStamp = publicationStamp
        self.sourceURL = sourceURL
        self.downloadedAt = downloadedAt
    }
}
