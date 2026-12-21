import Foundation

/// 車両の進行方位に対して風向・風速を投影した結果です。
nonisolated public struct DrivingEnvironmentWindProjection: Equatable, Sendable, Codable {
    /// 向かい風成分（m/s）。正が向かい風、負が追い風を表します。
    public let headwindMetersPerSecond: Double
    /// 符号付き横風成分（m/s）。正が右からの横風、負が左からの横風を表します。
    public let crosswindMetersPerSecond: Double
    /// 進行方位と風向（風が吹いてくる方位）の絶対角度差（度、0...180）。
    ///
    /// `0°` が正面からの向かい風、`90°` が真横からの風、`180°` が真後ろからの追い風を表します。
    public let relativeAngleDegrees: Double

    /// 横風の大きさ（絶対値、m/s）を返します。
    ///
    /// 責務: 左右の符号を除いた横風の強さを取得します。
    public var crosswindMagnitudeMetersPerSecond: Double {
        abs(crosswindMetersPerSecond)
    }

    /// 追い風成分（m/s）を返します。正が追い風、負が向かい風を表します。
    ///
    /// 責務: 向かい風成分の符号を反転して追い風成分を算出します。
    public var tailwindMetersPerSecond: Double {
        -headwindMetersPerSecond
    }

    /// 風向投影結果を生成します。
    ///
    /// 責務: 算出した向かい風成分・符号付き横風成分・相対角度差を保持します。
    /// - Parameters:
    ///   - headwindMetersPerSecond: 向かい風成分（m/s、正=向かい風、負=追い風）。
    ///   - crosswindMetersPerSecond: 符号付き横風成分（m/s、正=右から、負=左から）。
    ///   - relativeAngleDegrees: 進行方位と風向の絶対角度差（度、0...180）。
    public init(
        headwindMetersPerSecond: Double,
        crosswindMetersPerSecond: Double,
        relativeAngleDegrees: Double
    ) {
        self.headwindMetersPerSecond = headwindMetersPerSecond
        self.crosswindMetersPerSecond = crosswindMetersPerSecond
        self.relativeAngleDegrees = relativeAngleDegrees
    }
}
