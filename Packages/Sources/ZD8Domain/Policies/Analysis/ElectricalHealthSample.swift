import Foundation

/// 電装・ヘルス解析へ投入する単一時刻の OBD-II テレメトリ観測サンプルです。
nonisolated public struct ElectricalHealthSample: Codable, Equatable, Sendable {
    /// 観測時刻です。
    public let observedAt: Date
    /// ECU 制御モジュール電圧（`01/42`, V）です。
    public let controlModuleVoltageVolts: Double?
    /// エンジン回転数（`01/0C`, rpm）です。
    public let engineSpeedRPM: Double?
    /// 車速（`01/0D`, km/h）です。
    public let vehicleSpeedKilometersPerHour: Double?
    /// 冷却水温（`01/05`, °C）です。
    public let coolantTemperatureCelsius: Double?
    /// OBD 外気温（`01/46`, °C）です。
    public let ambientTemperatureCelsius: Double?

    /// 1 点の電装・ヘルス解析サンプルを生成します。
    ///
    /// 責務: ECU 電圧と運転状態判定に必要な回転数・車速・水温・外気温を不変な値として保持します。
    /// - Parameters:
    ///   - observedAt: 観測時刻。
    ///   - controlModuleVoltageVolts: ECU 電圧（V）。
    ///   - engineSpeedRPM: エンジン回転数（rpm）。
    ///   - vehicleSpeedKilometersPerHour: 車速（km/h）。
    ///   - coolantTemperatureCelsius: 冷却水温（°C）。
    ///   - ambientTemperatureCelsius: OBD 外気温（°C）。
    public init(
        observedAt: Date,
        controlModuleVoltageVolts: Double? = nil,
        engineSpeedRPM: Double? = nil,
        vehicleSpeedKilometersPerHour: Double? = nil,
        coolantTemperatureCelsius: Double? = nil,
        ambientTemperatureCelsius: Double? = nil
    ) {
        self.observedAt = observedAt
        self.controlModuleVoltageVolts = controlModuleVoltageVolts
        self.engineSpeedRPM = engineSpeedRPM
        self.vehicleSpeedKilometersPerHour = vehicleSpeedKilometersPerHour
        self.coolantTemperatureCelsius = coolantTemperatureCelsius
        self.ambientTemperatureCelsius = ambientTemperatureCelsius
    }
}
