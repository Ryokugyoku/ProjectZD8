import Foundation

/// matcher の1歩の結果です。
nonisolated public struct RoadRegulationMatchStep: Equatable, Sendable {
    /// 次の点へ持ち越す状態。
    public let state: RoadRegulationMatchState
    /// いま乗っている規制。
    public let position: RoadRegulationPosition
    /// この点で起きた変化(起きた順)。
    public let changes: [RoadRegulationChange]

    /// 各項目を指定して `RoadRegulationMatchStep` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        state: RoadRegulationMatchState,
        position: RoadRegulationPosition,
        changes: [RoadRegulationChange]
    ) {
        self.state = state
        self.position = position
        self.changes = changes
    }
}
