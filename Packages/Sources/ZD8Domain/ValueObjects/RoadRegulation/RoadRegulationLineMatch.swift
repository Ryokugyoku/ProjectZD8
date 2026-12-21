import Foundation

/// 軌跡の1点に対する線の規制の当てはまり具合です。
nonisolated public struct RoadRegulationLineMatch: Equatable, Sendable {
    /// 候補の規制。
    public let regulation: RoadRegulation
    /// 線までの距離(m)。
    public let distanceMeters: Double
    /// 進む向きと線の向きの角度差(度)。向きが分からなければ `nil`。
    public let headingDifference: Double?
    /// 一方通行の時の進む向き。向きを区別しない時と分からない時は `nil`。
    public let travelDirection: OneWayTravelDirection?
    /// 点数(小さいほど良い)。
    public let score: Double
    /// 最寄りの線分が粗いか。
    public let isCoarse: Bool
    /// 除外の形状が許容内にあるか。
    public let isNearExclusion: Bool

    /// 各項目を指定して `RoadRegulationLineMatch` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        regulation: RoadRegulation,
        distanceMeters: Double,
        headingDifference: Double?,
        travelDirection: OneWayTravelDirection?,
        score: Double,
        isCoarse: Bool,
        isNearExclusion: Bool
    ) {
        self.regulation = regulation
        self.distanceMeters = distanceMeters
        self.headingDifference = headingDifference
        self.travelDirection = travelDirection
        self.score = score
        self.isCoarse = isCoarse
        self.isNearExclusion = isNearExclusion
    }
}
