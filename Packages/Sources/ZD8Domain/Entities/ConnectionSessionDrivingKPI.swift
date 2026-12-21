import Foundation

/// 1回の接続セッションにおける走行KPIの代表最大値と算出日時を保持します。
///
/// 未取得の指標は `nil`（0 埋め禁止）とし、非有限値（`NaN` / `±Infinity`）も `nil` へ正規化します。
/// 一方、氷点下の油温・水温などの負の有限値は有効値としてそのまま保持します。
nonisolated public struct ConnectionSessionDrivingKPI: Codable, Equatable, Sendable {
    /// セッション中の最高エンジン回転数（rpm）です。未取得時は `nil` です。
    public var maxRPM: Double?
    /// セッション中の最高車速（km/h）です。未取得時は `nil` です。
    public var maxSpeedKilometersPerHour: Double?
    /// セッション中の最高エンジン油温（°C）です。未取得時は `nil` です。
    public var maxOilTemperatureCelsius: Double?
    /// セッション中の最高冷却水温（°C）です。未取得時は `nil` です。
    public var maxCoolantTemperatureCelsius: Double?
    /// 走行KPIを集計確定した日時です。
    public var computedAt: Date

    /// 4指標のうち少なくとも1件以上の有効な最大値を保持している場合に `true` です。
    public var hasAnyMetric: Bool {
        maxRPM != nil
            || maxSpeedKilometersPerHour != nil
            || maxOilTemperatureCelsius != nil
            || maxCoolantTemperatureCelsius != nil
    }

    /// 走行KPIの代表4指標と算出日時を正規化して生成します。
    ///
    /// 責務: 非有限値を `nil` へ正規化し、負の有限温度を含む有効な指標値だけを保持する走行KPI値型を生成します。
    /// - Parameters:
    ///   - maxRPM: 最高エンジン回転数（rpm）。
    ///   - maxSpeedKilometersPerHour: 最高車速（km/h）。
    ///   - maxOilTemperatureCelsius: 最高エンジン油温（°C）。
    ///   - maxCoolantTemperatureCelsius: 最高冷却水温（°C）。
    ///   - computedAt: 集計確定日時。
    public init(
        maxRPM: Double? = nil,
        maxSpeedKilometersPerHour: Double? = nil,
        maxOilTemperatureCelsius: Double? = nil,
        maxCoolantTemperatureCelsius: Double? = nil,
        computedAt: Date = Date()
    ) {
        self.maxRPM = Self.normalizedMetricValue(maxRPM)
        self.maxSpeedKilometersPerHour = Self.normalizedMetricValue(maxSpeedKilometersPerHour)
        self.maxOilTemperatureCelsius = Self.normalizedMetricValue(maxOilTemperatureCelsius)
        self.maxCoolantTemperatureCelsius = Self.normalizedMetricValue(maxCoolantTemperatureCelsius)
        self.computedAt = computedAt
    }

    /// 符号化キーです。
    private enum CodingKeys: String, CodingKey {
        /// 最高エンジン回転数のキーです。
        case maxRPM
        /// 最高車速のキーです。
        case maxSpeedKilometersPerHour
        /// 最高エンジン油温のキーです。
        case maxOilTemperatureCelsius
        /// 最高冷却水温のキーです。
        case maxCoolantTemperatureCelsius
        /// 集計確定日時のキーです。
        case computedAt
    }

    /// 符号化済み走行KPIを復号し、各指標の非有限値を `nil` へ正規化します。
    ///
    /// 責務: JSON復号経路でも非有限値が混入しないよう各指標を正規化して復元します。
    /// - Parameter decoder: 復号元のdecoder。
    /// - Throws: `computedAt` 欠落または値の型不一致時の `DecodingError`。
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawRPM = try container.decodeIfPresent(Double.self, forKey: .maxRPM)
        let rawSpeed = try container.decodeIfPresent(Double.self, forKey: .maxSpeedKilometersPerHour)
        let rawOil = try container.decodeIfPresent(Double.self, forKey: .maxOilTemperatureCelsius)
        let rawCoolant = try container.decodeIfPresent(Double.self, forKey: .maxCoolantTemperatureCelsius)
        let computedAt = try container.decode(Date.self, forKey: .computedAt)
        self.init(
            maxRPM: rawRPM,
            maxSpeedKilometersPerHour: rawSpeed,
            maxOilTemperatureCelsius: rawOil,
            maxCoolantTemperatureCelsius: rawCoolant,
            computedAt: computedAt
        )
    }

    /// 単一指標値から非有限値を除外した正規化値を返します。
    ///
    /// 責務: CloudKit JSON符号化・永続化で破損原因となる `NaN` や無限大を `nil` へ変換します。
    /// - Parameter value: 正規化対象の指標値。
    /// - Returns: 有限値であればそのままの値、非有限または `nil` であれば `nil`。
    public static func normalizedMetricValue(_ value: Double?) -> Double? {
        guard let value, value.isFinite else { return nil }
        return value
    }
}
