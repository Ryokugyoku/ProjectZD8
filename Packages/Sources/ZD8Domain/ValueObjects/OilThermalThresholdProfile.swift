import Foundation

/// 車両ごとのエンジンオイル熱負荷判定および未暖気判定に用いる温度しきい値設定です。
nonisolated public struct OilThermalThresholdProfile: Equatable, Codable, Sendable {
    /// 高油温の注意域として集計する境界温度（°C）です。
    public var warningTemperatureCelsius: Double
    /// 高油温のシビア域として集計する境界温度（°C）です。
    public var severeTemperatureCelsius: Double
    /// 未暖気状態として扱う上限油温（°C）です。
    public var coldRunThresholdCelsius: Double
    /// 適用元となったプリセット種別です。
    public var sourcePresetKind: OilThermalPresetKind

    /// 標準的な既定しきい値プロファイルです。
    public static let standard = OilThermalThresholdProfile(
        warningTemperatureCelsius: 115.0,
        severeTemperatureCelsius: 125.0,
        coldRunThresholdCelsius: 70.0,
        sourcePresetKind: .standard
    )

    /// プリセット種別に応じた推奨しきい値プロファイルを返します。
    ///
    /// 責務: 選択されたオイル種別プリセットに対応する注意・シビア・未暖気の各温度境界を提供します。
    /// - Parameter kind: プリセット種別。
    /// - Returns: 種別に対応する温度しきい値プロファイル。
    public static func preset(for kind: OilThermalPresetKind) -> OilThermalThresholdProfile {
        switch kind {
        case .standard:
            return .standard
        case .lowViscosity:
            return OilThermalThresholdProfile(
                warningTemperatureCelsius: 110.0,
                severeTemperatureCelsius: 120.0,
                coldRunThresholdCelsius: 65.0,
                sourcePresetKind: .lowViscosity
            )
        case .highViscosity:
            return OilThermalThresholdProfile(
                warningTemperatureCelsius: 120.0,
                severeTemperatureCelsius: 130.0,
                coldRunThresholdCelsius: 75.0,
                sourcePresetKind: .highViscosity
            )
        case .heavyDuty:
            return OilThermalThresholdProfile(
                warningTemperatureCelsius: 125.0,
                severeTemperatureCelsius: 135.0,
                coldRunThresholdCelsius: 75.0,
                sourcePresetKind: .heavyDuty
            )
        case .custom:
            return OilThermalThresholdProfile(
                warningTemperatureCelsius: 115.0,
                severeTemperatureCelsius: 125.0,
                coldRunThresholdCelsius: 70.0,
                sourcePresetKind: .custom
            )
        }
    }

    /// 各温度しきい値とプリセット種別を指定して生成します。
    ///
    /// 責務: 車両固有のオイル熱負荷しきい値設定を保持します。
    /// - Parameters:
    ///   - warningTemperatureCelsius: 注意域の境界温度（°C）。
    ///   - severeTemperatureCelsius: シビア域の境界温度（°C）。
    ///   - coldRunThresholdCelsius: 未暖気上限温度（°C）。
    ///   - sourcePresetKind: 適用元プリセット種別。
    public init(
        warningTemperatureCelsius: Double = 115.0,
        severeTemperatureCelsius: Double = 125.0,
        coldRunThresholdCelsius: Double = 70.0,
        sourcePresetKind: OilThermalPresetKind = .standard
    ) {
        self.warningTemperatureCelsius = warningTemperatureCelsius
        self.severeTemperatureCelsius = severeTemperatureCelsius
        self.coldRunThresholdCelsius = coldRunThresholdCelsius
        self.sourcePresetKind = sourcePresetKind
    }
}
