import Foundation

/// 有効にした交通規制データの版(1都道府県・1回の取り込み)です。
nonisolated public struct RoadRegulationDataset: Equatable, Sendable {
    /// 版の識別子。
    public let id: RoadRegulationDatasetID
    /// 都道府県。
    public let prefecture: JapanesePrefectureCode
    /// 版の状態。
    public let state: RoadRegulationDatasetState
    /// データの基準月。
    public let dataMonth: RoadRegulationDataMonth
    /// 配布の公開時刻の印(12桁)。
    public let publicationStamp: String
    /// ZIP の取得元 URL。
    public let sourceURL: URL
    /// ZIP を受け取った時刻。
    public let downloadedAt: Date
    /// 有効にした時刻。
    public let activatedAt: Date
    /// CSV の版。
    public let formatVersion: String
    /// 行の件数。
    public let counts: RoadRegulationImportCounts
    /// 取り込んだ規制の形状をすべて含む範囲。
    public let coverage: GeoBoundingBox

    /// 各項目を指定して `RoadRegulationDataset` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        id: RoadRegulationDatasetID,
        prefecture: JapanesePrefectureCode,
        state: RoadRegulationDatasetState,
        dataMonth: RoadRegulationDataMonth,
        publicationStamp: String,
        sourceURL: URL,
        downloadedAt: Date,
        activatedAt: Date,
        formatVersion: String,
        counts: RoadRegulationImportCounts,
        coverage: GeoBoundingBox
    ) {
        self.id = id
        self.prefecture = prefecture
        self.state = state
        self.dataMonth = dataMonth
        self.publicationStamp = publicationStamp
        self.sourceURL = sourceURL
        self.downloadedAt = downloadedAt
        self.activatedAt = activatedAt
        self.formatVersion = formatVersion
        self.counts = counts
        self.coverage = coverage
    }
}
