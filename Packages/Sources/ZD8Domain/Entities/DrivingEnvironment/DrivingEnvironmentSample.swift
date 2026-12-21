import Foundation

/// 1 サンプリング地点における気象・走行環境観測エンティティです。
nonisolated public struct DrivingEnvironmentSample: Equatable, Sendable, Codable {
    /// 0 始まりのサンプリング連番。
    public let sequence: Int
    /// 観測地点の地理座標。
    public let coordinate: GeoCoordinate
    /// 対応する走行観測時刻。
    public let observedAt: Date
    /// 走行開始地点からの累積移動距離（m）。
    public let distanceFromStartMeters: Double
    /// 進行方位（度、0..<360）。算出不可の場合は `nil`。
    public let headingDegrees: Double?
    /// WeatherKit による外気温（°C）。未取得時は `nil`。
    public let temperatureCelsius: Double?
    /// 相対湿度（0...1）。未取得時は `nil`。
    public let humidityRatio: Double?
    /// 気圧（hPa）。未取得時は `nil`。
    public let pressureHectopascals: Double?
    /// 降水強度（mm/h）。未取得時は `nil`。
    public let precipitationIntensityMillimetersPerHour: Double?
    /// 風速（m/s）。未取得時は `nil`。
    public let windSpeedMetersPerSecond: Double?
    /// 風向（風が吹いてくる方位・度、0..<360）。未取得時は `nil`。
    public let windDirectionDegrees: Double?
    /// 天気状態識別子（`WeatherCondition.rawValue` 等）。未取得時は `nil`。
    public let conditionCode: String?
    /// SF Symbols 名。未取得時は `nil`。
    public let symbolName: String?
    /// 進行方位に対する風向投影結果。算出不可時は `nil`。
    public let windProjection: DrivingEnvironmentWindProjection?

    /// 符号化・復号に使う最上位キーです。
    private enum CodingKeys: String, CodingKey {
        case sequence
        case coordinate
        case observedAt
        case distanceFromStartMeters
        case headingDegrees
        case temperatureCelsius
        case humidityRatio
        case pressureHectopascals
        case precipitationIntensityMillimetersPerHour
        case windSpeedMetersPerSecond
        case windDirectionDegrees
        case conditionCode
        case symbolName
        case windProjection
    }

    /// 座標の符号化・復号に使うキーです。
    private enum CoordinateCodingKeys: String, CodingKey {
        case latitude
        case longitude
    }

    /// 観測サンプルを生成します。
    ///
    /// 責務: 1 地点分の走行位置情報と気象・風向投影データを保持します。
    /// - Parameters:
    ///   - sequence: 0 始まりの連番。
    ///   - coordinate: 地理座標。
    ///   - observedAt: 観測時刻。
    ///   - distanceFromStartMeters: 開始地点からの累積距離（m）。
    ///   - headingDegrees: 進行方位（度、0..<360）。
    ///   - temperatureCelsius: WeatherKit 外気温（°C）。
    ///   - humidityRatio: 相対湿度（0...1）。
    ///   - pressureHectopascals: 気圧（hPa）。
    ///   - precipitationIntensityMillimetersPerHour: 降水強度（mm/h）。
    ///   - windSpeedMetersPerSecond: 風速（m/s）。
    ///   - windDirectionDegrees: 風向（度、0..<360）。
    ///   - conditionCode: 天気状態コード。
    ///   - symbolName: SF Symbols 名。
    ///   - windProjection: 風向投影結果。
    public init(
        sequence: Int,
        coordinate: GeoCoordinate,
        observedAt: Date,
        distanceFromStartMeters: Double,
        headingDegrees: Double? = nil,
        temperatureCelsius: Double? = nil,
        humidityRatio: Double? = nil,
        pressureHectopascals: Double? = nil,
        precipitationIntensityMillimetersPerHour: Double? = nil,
        windSpeedMetersPerSecond: Double? = nil,
        windDirectionDegrees: Double? = nil,
        conditionCode: String? = nil,
        symbolName: String? = nil,
        windProjection: DrivingEnvironmentWindProjection? = nil
    ) {
        self.sequence = sequence
        self.coordinate = coordinate
        self.observedAt = observedAt
        self.distanceFromStartMeters = distanceFromStartMeters
        self.headingDegrees = headingDegrees
        self.temperatureCelsius = temperatureCelsius
        self.humidityRatio = humidityRatio
        self.pressureHectopascals = pressureHectopascals
        self.precipitationIntensityMillimetersPerHour = precipitationIntensityMillimetersPerHour
        self.windSpeedMetersPerSecond = windSpeedMetersPerSecond
        self.windDirectionDegrees = windDirectionDegrees
        self.conditionCode = conditionCode
        self.symbolName = symbolName
        self.windProjection = windProjection
    }

    /// デコーダから観測サンプルを復元します。
    ///
    /// 責務: 座標の有効性を検証しつつ保存済み気象サンプルを復元します。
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
        temperatureCelsius = try container.decodeIfPresent(Double.self, forKey: .temperatureCelsius)
        humidityRatio = try container.decodeIfPresent(Double.self, forKey: .humidityRatio)
        pressureHectopascals = try container.decodeIfPresent(Double.self, forKey: .pressureHectopascals)
        precipitationIntensityMillimetersPerHour = try container.decodeIfPresent(
            Double.self,
            forKey: .precipitationIntensityMillimetersPerHour
        )
        windSpeedMetersPerSecond = try container.decodeIfPresent(Double.self, forKey: .windSpeedMetersPerSecond)
        windDirectionDegrees = try container.decodeIfPresent(Double.self, forKey: .windDirectionDegrees)
        conditionCode = try container.decodeIfPresent(String.self, forKey: .conditionCode)
        symbolName = try container.decodeIfPresent(String.self, forKey: .symbolName)
        windProjection = try container.decodeIfPresent(DrivingEnvironmentWindProjection.self, forKey: .windProjection)
    }

    /// エンコーダへ観測サンプルを書き出します。
    ///
    /// 責務: 座標と気象・風向投影の各属性を符号化します。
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
        try container.encodeIfPresent(temperatureCelsius, forKey: .temperatureCelsius)
        try container.encodeIfPresent(humidityRatio, forKey: .humidityRatio)
        try container.encodeIfPresent(pressureHectopascals, forKey: .pressureHectopascals)
        try container.encodeIfPresent(
            precipitationIntensityMillimetersPerHour,
            forKey: .precipitationIntensityMillimetersPerHour
        )
        try container.encodeIfPresent(windSpeedMetersPerSecond, forKey: .windSpeedMetersPerSecond)
        try container.encodeIfPresent(windDirectionDegrees, forKey: .windDirectionDegrees)
        try container.encodeIfPresent(conditionCode, forKey: .conditionCode)
        try container.encodeIfPresent(symbolName, forKey: .symbolName)
        try container.encodeIfPresent(windProjection, forKey: .windProjection)
    }

    /// OBD-II 外気温（PID 0x46）を優先した有効外気温とソースを返します。
    ///
    /// 責務: 有限な OBD-II 実測外気温が存在する場合は `.obdAmbient` を優先し、無ければ WeatherKit 外気温または `.unavailable` を返します。
    /// - Parameter obdAmbientCelsius: セッションから取得した OBD-II PID 0x46 外気温（°C）。
    /// - Returns: 有効外気温（°C）と採用ソースの組。
    public func effectiveTemperature(obdAmbientCelsius: Double?) -> (celsius: Double?, source: DrivingEnvironmentTemperatureSource) {
        if let obdAmbientCelsius, obdAmbientCelsius.isFinite {
            return (obdAmbientCelsius, .obdAmbient)
        }
        if let temperatureCelsius, temperatureCelsius.isFinite {
            return (temperatureCelsius, .weatherKit)
        }
        return (nil, .unavailable)
    }
}
