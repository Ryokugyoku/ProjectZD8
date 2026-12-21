import Foundation

/// 保存前の交通規制1件です。行 ID と所属する版を持たないほかは `RoadRegulation` と同じ項目です。
nonisolated public struct RoadRegulationDraft: Equatable, Sendable {
    /// JARTIC のユニークキー。
    public let uniqueKey: String
    /// 規制の種別。
    public let kind: RoadRegulationKind
    /// 最高速度(km/h)。区間(112)と区域(114)だけが持ちます。
    public let speedLimitKph: Int?
    /// 片側・両側の別。不明なら `nil`。
    public let side: RoadRegulationSideCode?
    /// 一方通行の座標の並び方。一方通行だけが持ちます。
    public let oneWayOrder: RoadRegulationOneWayOrder?
    /// 外周道路を含むか。不明なら `nil`。
    public let perimeterRoadIncluded: Bool?
    /// 対象・除外の条件(生のコード)。
    public let conditions: RoadRegulationConditions
    /// 形状。
    public let geometry: RoadRegulationGeometry

    /// 各項目を指定して `RoadRegulationDraft` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        uniqueKey: String,
        kind: RoadRegulationKind,
        speedLimitKph: Int?,
        side: RoadRegulationSideCode?,
        oneWayOrder: RoadRegulationOneWayOrder?,
        perimeterRoadIncluded: Bool?,
        conditions: RoadRegulationConditions,
        geometry: RoadRegulationGeometry
    ) {
        self.uniqueKey = uniqueKey
        self.kind = kind
        self.speedLimitKph = speedLimitKph
        self.side = side
        self.oneWayOrder = oneWayOrder
        self.perimeterRoadIncluded = perimeterRoadIncluded
        self.conditions = conditions
        self.geometry = geometry
    }
}
