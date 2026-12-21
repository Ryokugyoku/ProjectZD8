import Foundation

/// 一時停止の規制と、その進入方向の1つを識別します。
nonisolated public struct StopApproachKey: Hashable, Sendable {
    /// 一時停止の規制。
    public let regulationID: RoadRegulationID
    /// 進入方向の点の位置(`RoadRegulationGeometry.approachPoints` の添字)。
    public let approachIndex: Int

    /// 各項目を指定して `StopApproachKey` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        regulationID: RoadRegulationID,
        approachIndex: Int
    ) {
        self.regulationID = regulationID
        self.approachIndex = approachIndex
    }
}
