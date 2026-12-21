import Foundation

/// 保存前の交通規制と、その形状が覆う升目の組です。
nonisolated public struct RoadRegulationIndexedDraft: Equatable, Sendable {
    /// 保存する規制。
    public let draft: RoadRegulationDraft
    /// 形状が覆う升目(昇順・重複なし)。
    public let cells: [RoadRegulationCellKey]

    /// 各項目を指定して `RoadRegulationIndexedDraft` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        draft: RoadRegulationDraft,
        cells: [RoadRegulationCellKey]
    ) {
        self.draft = draft
        self.cells = cells
    }
}
