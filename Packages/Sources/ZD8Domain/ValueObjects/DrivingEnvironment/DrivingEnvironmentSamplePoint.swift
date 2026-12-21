import Foundation

/// 気象取得のために走行軌跡から抽出された 1 地点の入力サンプル点です。
nonisolated public struct DrivingEnvironmentSamplePoint: Equatable, Sendable, Codable {
    /// 0 始まりのサンプリング連番。
    public let sequence: Int
    /// サンプリング地点の地理座標。
    public let coordinate: GeoCoordinate
    /// サンプリング地点に対応する推定観測時刻。
    public let observedAt: Date
    /// 走行開始地点からの累積移動距離（m）。
    public let distanceFromStartMeters: Double
    /// 進行方位（度、0..<360）。静止時や 1 点のみ等で算出不可の場合は `nil`。
    public let headingDegrees: Double?

    /// 符号化・復号に使う最上位キーです。
    private enum CodingKeys: String, CodingKey {
        case sequence
        case coordinate
        case observedAt
        case distanceFromStartMeters
        case headingDegrees
    }

    /// 座標の符号化・復号に使うキーです。
    private enum CoordinateCodingKeys: String, CodingKey {
        case latitude
        case longitude
    }

    /// サンプリング地点を生成します。
    ///
    /// 責務: 気象取得クエリに必要な位置・時刻・累積距離・進行方位の 1 地点情報を保持します。
    /// - Parameters:
    ///   - sequence: 0 始まりの連番。
    ///   - coordinate: 地理座標。
    ///   - observedAt: 観測時刻。
    ///   - distanceFromStartMeters: 開始地点からの累積距離（m）。
    ///   - headingDegrees: 進行方位（度、0..<360）。算出不可なら `nil`。
    public init(
        sequence: Int,
        coordinate: GeoCoordinate,
        observedAt: Date,
        distanceFromStartMeters: Double,
        headingDegrees: Double?
    ) {
        self.sequence = sequence
        self.coordinate = coordinate
        self.observedAt = observedAt
        self.distanceFromStartMeters = distanceFromStartMeters
        self.headingDegrees = headingDegrees
    }

    /// デコーダからサンプリング地点を復元します。
    ///
    /// 責務: 座標範囲を検証しながら保存済みデータから 1 地点を復元します。
    /// - Parameter decoder: デコーダ。
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sequence = try container.decode(Int.self, forKey: .sequence)
        let coordContainer = try container.nestedContainer(keyedBy: CoordinateCodingKeys.self, forKey: .coordinate)
        let latitude = try coordContainer.decode(Double.self, forKey: .latitude)
        let longitude = try coordContainer.decode(Double.self, forKey: .longitude)
        guard let decodedCoordinate = GeoCoordinate(latitude: latitude, longitude: longitude) else {
            throw DecodingError.dataCorruptedError(
                forKey: .coordinate,
                in: container,
                debugDescription: "緯度または経度が有効範囲外です。"
            )
        }
        coordinate = decodedCoordinate
        observedAt = try container.decode(Date.self, forKey: .observedAt)
        distanceFromStartMeters = try container.decode(Double.self, forKey: .distanceFromStartMeters)
        headingDegrees = try container.decodeIfPresent(Double.self, forKey: .headingDegrees)
    }

    /// エンコーダへサンプリング地点を書き出します。
    ///
    /// 責務: 座標を含むサンプリング地点の全項目を符号化します。
    /// - Parameter encoder: エンコーダ。
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(sequence, forKey: .sequence)
        var coordContainer = container.nestedContainer(keyedBy: CoordinateCodingKeys.self, forKey: .coordinate)
        try coordContainer.encode(coordinate.latitude, forKey: .latitude)
        try coordContainer.encode(coordinate.longitude, forKey: .longitude)
        try container.encode(observedAt, forKey: .observedAt)
        try container.encode(distanceFromStartMeters, forKey: .distanceFromStartMeters)
        try container.encodeIfPresent(headingDegrees, forKey: .headingDegrees)
    }
}
