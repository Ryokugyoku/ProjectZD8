import Foundation

/// 局所的な平面へ投影した点です。東が +x、北が +y で、単位はメートルです。
nonisolated public struct GeoPlanarPoint: Equatable, Sendable {
    /// 原点から東向きの距離(m)。
    public let x: Double
    /// 原点から北向きの距離(m)。
    public let y: Double

    /// 各項目を指定して `GeoPlanarPoint` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        x: Double,
        y: Double
    ) {
        self.x = x
        self.y = y
    }
}
