import Foundation

/// 走行・ドライビング解析ポリシーのしきい値および物理パラメータ設定です。
nonisolated public struct DrivingBehaviorAnalysisConfiguration: Equatable, Sendable {
    /// 既定の設定値です。
    public static let `default` = DrivingBehaviorAnalysisConfiguration()

    /// 短距離トリップとして計上する走行距離上限（km）です。
    public let shortTripThresholdKilometers: Double
    /// 低速・渋滞走行として計上する車速上限（km/h）です。
    public let lowSpeedThresholdKilometersPerHour: Double
    /// 高回転走行として計上するエンジン回転数下限（rpm）です。
    public let highRPMThreshold: Double
    /// 高負荷走行として計上するエンジン負荷率下限（%）です。
    public let highLoadThresholdPercent: Double
    /// 登坂・山岳走行として計上する勾配下限（%）です。
    public let steepUphillGradePercent: Double
    /// 極端低温として扱う外気温上限（°C）です。
    public let extremeLowTemperatureCelsius: Double
    /// 極端高温として扱う外気温下限（°C）です。
    public let extremeHighTemperatureCelsius: Double
    /// 急加速判定に用いる加速度下限（m/s^2）です。
    public let harshAccelerationThresholdMetersPerSecondSquared: Double
    /// 急減速判定に用いる減速度大きさの下限（m/s^2）です。
    public let harshBrakingThresholdMetersPerSecondSquared: Double
    /// 定速巡航判定の最低車速（km/h）です。
    public let steadyCruiseMinimumSpeedKmh: Double
    /// 定速巡航判定の加速度大きさ上限（m/s^2）です。
    public let steadyCruiseMaxAccelerationMagnitude: Double
    /// 冷間判定の冷却水温上限（°C）です。
    public let coldEngineCoolantThresholdCelsius: Double
    /// 勾配位置エネルギー概算に用いる車両総質量（kg）です。
    public let vehicleMassKilograms: Double
    /// 空力抵抗差分概算に用いる抗力係数×前面投影面積（m^2）です。
    public let dragCoefficientAreaSquareMeters: Double
    /// ガソリン基準の理論空燃比です。
    public let stoichiometricAFR: Double
    /// 燃料密度（g/L）です。
    public let fuelDensityGramsPerLiter: Double
    /// 燃料低位発熱量から駆動仕事への実効変換効率です。
    public let drivetrainThermalEfficiency: Double

    /// 走行・ドライビング解析の設定値を生成します。
    ///
    /// 責務: シビアコンディションしきい値と物理エネルギー換算定数を不変な設定値として保持します。
    public init(
        shortTripThresholdKilometers: Double = 8.0,
        lowSpeedThresholdKilometersPerHour: Double = 20.0,
        highRPMThreshold: Double = 4500.0,
        highLoadThresholdPercent: Double = 70.0,
        steepUphillGradePercent: Double = 4.0,
        extremeLowTemperatureCelsius: Double = 0.0,
        extremeHighTemperatureCelsius: Double = 32.0,
        harshAccelerationThresholdMetersPerSecondSquared: Double = 2.5,
        harshBrakingThresholdMetersPerSecondSquared: Double = 3.0,
        steadyCruiseMinimumSpeedKmh: Double = 30.0,
        steadyCruiseMaxAccelerationMagnitude: Double = 0.35,
        coldEngineCoolantThresholdCelsius: Double = 75.0,
        vehicleMassKilograms: Double = 1400.0,
        dragCoefficientAreaSquareMeters: Double = 0.70,
        stoichiometricAFR: Double = 14.7,
        fuelDensityGramsPerLiter: Double = 745.0,
        drivetrainThermalEfficiency: Double = 0.28
    ) {
        self.shortTripThresholdKilometers = max(0.1, shortTripThresholdKilometers)
        self.lowSpeedThresholdKilometersPerHour = max(1.0, lowSpeedThresholdKilometersPerHour)
        self.highRPMThreshold = max(500.0, highRPMThreshold)
        self.highLoadThresholdPercent = min(max(1.0, highLoadThresholdPercent), 100.0)
        self.steepUphillGradePercent = max(0.5, steepUphillGradePercent)
        self.extremeLowTemperatureCelsius = extremeLowTemperatureCelsius
        self.extremeHighTemperatureCelsius = extremeHighTemperatureCelsius
        self.harshAccelerationThresholdMetersPerSecondSquared = max(0.5, harshAccelerationThresholdMetersPerSecondSquared)
        self.harshBrakingThresholdMetersPerSecondSquared = max(0.5, harshBrakingThresholdMetersPerSecondSquared)
        self.steadyCruiseMinimumSpeedKmh = max(5.0, steadyCruiseMinimumSpeedKmh)
        self.steadyCruiseMaxAccelerationMagnitude = max(0.05, steadyCruiseMaxAccelerationMagnitude)
        self.coldEngineCoolantThresholdCelsius = coldEngineCoolantThresholdCelsius
        self.vehicleMassKilograms = max(300.0, vehicleMassKilograms)
        self.dragCoefficientAreaSquareMeters = max(0.1, dragCoefficientAreaSquareMeters)
        self.stoichiometricAFR = max(1.0, stoichiometricAFR)
        self.fuelDensityGramsPerLiter = max(400.0, fuelDensityGramsPerLiter)
        self.drivetrainThermalEfficiency = min(max(0.05, drivetrainThermalEfficiency), 0.90)
    }
}
