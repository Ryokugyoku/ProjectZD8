/// 走行ルートのうち、1本の線につながる区間です。点は1つ以上で、`observedAt` の昇順に並びます。
nonisolated public struct DrivingRouteSegment: Equatable, Sendable {
    /// 区間の点(1つ以上、`observedAt` 昇順)です。
    public let points: [DrivingRoutePoint]
    /// 区間全体の精度の段階です。
    public let precision: DrivingRoutePrecision

    /// 各項目を指定して `DrivingRouteSegment` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        points: [DrivingRoutePoint],
        precision: DrivingRoutePrecision
    ) {
        self.points = points
        self.precision = precision
    }
}
