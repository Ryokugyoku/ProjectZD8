import Foundation

/// 進む向きの推定の状態です。
nonisolated public struct RoadRegulationHeadingState: Equatable, Sendable {
    /// まだ向きも基準点も無い状態です。
    public static let initial = RoadRegulationHeadingState(headingDegrees: nil, anchor: nil)

    /// 推定した向き(度、北0・時計回り)。分からなければ `nil`。
    public let headingDegrees: Double?
    /// 移動から向きを求める時の基準点。
    public let anchor: GeoCoordinate?

    /// 各項目を指定して `RoadRegulationHeadingState` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        headingDegrees: Double?,
        anchor: GeoCoordinate?
    ) {
        self.headingDegrees = headingDegrees
        self.anchor = anchor
    }
}
