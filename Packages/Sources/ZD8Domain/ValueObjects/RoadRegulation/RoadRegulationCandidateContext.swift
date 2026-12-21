import Foundation

/// 軌跡の1点の周りにある規制の候補と、その点が規制データの範囲内かどうかです。
nonisolated public struct RoadRegulationCandidateContext: Equatable, Sendable {
    /// 周辺の規制(行 ID の昇順・重複なし)。
    public let regulations: [RoadRegulation]
    /// 点が取得済みのどれかの版の範囲(外接矩形)に入っているか。
    public let isInsideDataCoverage: Bool

    /// 各項目を指定して `RoadRegulationCandidateContext` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        regulations: [RoadRegulation],
        isInsideDataCoverage: Bool
    ) {
        self.regulations = regulations
        self.isInsideDataCoverage = isInsideDataCoverage
    }
}
