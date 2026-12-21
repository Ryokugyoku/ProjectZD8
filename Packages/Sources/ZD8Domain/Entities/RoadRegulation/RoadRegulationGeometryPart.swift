import Foundation

/// 規制の形状を構成する1区間(役割と点の列)です。
nonisolated public struct RoadRegulationGeometryPart: Equatable, Sendable {
    /// 区間の役割。
    public let role: RoadRegulationGeometryRole
    /// 区間の点の列(線は順序どおり、面は閉じた輪)。
    public let coordinates: [GeoCoordinate]

    /// 各項目を指定して `RoadRegulationGeometryPart` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        role: RoadRegulationGeometryRole,
        coordinates: [GeoCoordinate]
    ) {
        self.role = role
        self.coordinates = coordinates
    }
}
