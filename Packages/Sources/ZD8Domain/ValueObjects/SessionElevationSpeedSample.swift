import Foundation

/// 勾配・累積距離・速度解析向けに軽量投影された接続セッション位置サンプルです。
nonisolated public struct SessionElevationSpeedSample: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case sequence
        case observedAt
        case latitude
        case longitude
        case altitudeMeters
        case verticalAccuracyMeters
        case speedMetersPerSecond
    }
    /// セッション内の位置連番（昇順）です。
    public let sequence: Int64
    /// 位置が観測された実時間です。
    public let observedAt: Date
    /// 緯度（度、-90...90）です。
    public let latitude: Double
    /// 経度（度、-180...180）です。
    public let longitude: Double
    /// 標高（m）です。取得不可時は `nil`。垂直精度と対で値を持ちます。
    public let altitudeMeters: Double?
    /// 垂直精度（m）です。標高と対で値を持ち、0 以上の有限値です。
    public let verticalAccuracyMeters: Double?
    /// 対地速度（m/s）です。0 以上の有限値、取得不可時は `nil`。
    public let speedMetersPerSecond: Double?

    /// 不変条件を検証して軽量位置サンプルを生成します。
    ///
    /// 責務: 連番・座標・標高と垂直精度の組・対地速度の妥当性を検証し、不正値は `nil` として拒否します。
    /// - Parameters:
    ///   - sequence: 0 以上の連番。
    ///   - observedAt: 観測実時間。
    ///   - latitude: 緯度（度）。
    ///   - longitude: 経度（度）。
    ///   - altitudeMeters: 標高（m）。
    ///   - verticalAccuracyMeters: 垂直精度（m）。
    ///   - speedMetersPerSecond: 対地速度（m/s）。
    public init?(
        sequence: Int64,
        observedAt: Date,
        latitude: Double,
        longitude: Double,
        altitudeMeters: Double?,
        verticalAccuracyMeters: Double?,
        speedMetersPerSecond: Double?
    ) {
        guard sequence >= 0,
              (-90.0...90.0).contains(latitude),
              (-180.0...180.0).contains(longitude),
              Self.isValidVerticalPair(altitude: altitudeMeters, accuracy: verticalAccuracyMeters),
              Self.isValidSpeed(speedMetersPerSecond)
        else { return nil }
        self.sequence = sequence
        self.observedAt = observedAt
        self.latitude = latitude
        self.longitude = longitude
        self.altitudeMeters = altitudeMeters
        self.verticalAccuracyMeters = verticalAccuracyMeters
        self.speedMetersPerSecond = speedMetersPerSecond
    }

    /// 標高と垂直精度の組が妥当かを判定します。
    ///
    /// 責務: 両方 `nil` または両方有効な有限値（垂直精度は 0 以上）の場合のみ許可します。
    private static func isValidVerticalPair(altitude: Double?, accuracy: Double?) -> Bool {
        switch (altitude, accuracy) {
        case (nil, nil):
            return true
        case let (altitude?, accuracy?):
            return altitude.isFinite && accuracy.isFinite && accuracy >= 0
        default:
            return false
        }
    }

    /// 対地速度が `nil` または 0 以上の有限値かを判定します。
    ///
    /// 責務: 負値・NaN・無限大の速度値を拒否します。
    private static func isValidSpeed(_ value: Double?) -> Bool {
        guard let value else { return true }
        return value.isFinite && value >= 0
    }

    /// 永続キャッシュなどの外部データから不変条件を検証しながら復号します。
    ///
    /// 責務: 連番・座標・標高と垂直精度の組・対地速度の制約を満たさない不正な永続化データをデコードエラーとして拒否します。
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let sequence = try container.decode(Int64.self, forKey: .sequence)
        let observedAt = try container.decode(Date.self, forKey: .observedAt)
        let latitude = try container.decode(Double.self, forKey: .latitude)
        let longitude = try container.decode(Double.self, forKey: .longitude)
        let altitudeMeters = try container.decodeIfPresent(Double.self, forKey: .altitudeMeters)
        let verticalAccuracyMeters = try container.decodeIfPresent(Double.self, forKey: .verticalAccuracyMeters)
        let speedMetersPerSecond = try container.decodeIfPresent(Double.self, forKey: .speedMetersPerSecond)
        guard let sample = Self(
            sequence: sequence,
            observedAt: observedAt,
            latitude: latitude,
            longitude: longitude,
            altitudeMeters: altitudeMeters,
            verticalAccuracyMeters: verticalAccuracyMeters,
            speedMetersPerSecond: speedMetersPerSecond
        ) else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "Invalid SessionElevationSpeedSample invariants"
                )
            )
        }
        self = sample
    }
}
