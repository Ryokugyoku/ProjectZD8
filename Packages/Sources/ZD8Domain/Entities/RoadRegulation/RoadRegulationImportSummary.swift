import Foundation

/// 取り込みを終えた版を有効にする時に記録する結果です。
nonisolated public struct RoadRegulationImportSummary: Equatable, Sendable {
    /// データの基準月。
    public let dataMonth: RoadRegulationDataMonth
    /// CSV の版(例 "k_2.1")。
    public let formatVersion: String
    /// 行の件数。
    public let counts: RoadRegulationImportCounts
    /// 取り込んだ規制の形状をすべて含む範囲。
    public let coverage: GeoBoundingBox

    /// 各項目を指定して `RoadRegulationImportSummary` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        dataMonth: RoadRegulationDataMonth,
        formatVersion: String,
        counts: RoadRegulationImportCounts,
        coverage: GeoBoundingBox
    ) {
        self.dataMonth = dataMonth
        self.formatVersion = formatVersion
        self.counts = counts
        self.coverage = coverage
    }
}
