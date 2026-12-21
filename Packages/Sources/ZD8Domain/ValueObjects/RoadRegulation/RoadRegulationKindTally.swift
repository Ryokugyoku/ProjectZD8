import Foundation

/// 規制の種類ごとの判定の集計です。
nonisolated public struct RoadRegulationKindTally: Equatable, Sendable {
    /// 判定の総数。
    public let total: Int
    /// 判定の case 名ごとの件数。
    public let verdictCounts: [String: Int]
    /// 判定できなかった件数。
    public let undetermined: Int
    /// 判定できなかった理由ごとの件数。
    public let undeterminedByReason: [RoadRegulationUndeterminedReason: Int]

    /// 各項目を指定して `RoadRegulationKindTally` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        total: Int,
        verdictCounts: [String: Int],
        undetermined: Int,
        undeterminedByReason: [RoadRegulationUndeterminedReason: Int]
    ) {
        self.total = total
        self.verdictCounts = verdictCounts
        self.undetermined = undetermined
        self.undeterminedByReason = undeterminedByReason
    }
}
