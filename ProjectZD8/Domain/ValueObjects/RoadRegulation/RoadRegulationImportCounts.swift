import Foundation

/// 1回の取り込みで数えた行の件数です。
nonisolated public struct RoadRegulationImportCounts: Equatable, Sendable {
    /// CSV のデータ行の総数。
    public let totalRows: Int
    /// 保存した規制の件数。
    public let importedRegulations: Int
    /// 対象外の種別として飛ばした件数。
    public let skippedOutOfScope: Int
    /// 廃止済みとして飛ばした件数。
    public let skippedAbolished: Int
    /// 捨てた理由ごとの件数。
    public let rejectedByReason: [RoadRegulationRowRejection: Int]

    /// 各項目を指定して `RoadRegulationImportCounts` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        totalRows: Int,
        importedRegulations: Int,
        skippedOutOfScope: Int,
        skippedAbolished: Int,
        rejectedByReason: [RoadRegulationRowRejection: Int]
    ) {
        self.totalRows = totalRows
        self.importedRegulations = importedRegulations
        self.skippedOutOfScope = skippedOutOfScope
        self.skippedAbolished = skippedAbolished
        self.rejectedByReason = rejectedByReason
    }

    /// 捨てた行の合計です。
    public var rejectedRows: Int {
        rejectedByReason.values.reduce(0, +)
    }
}
