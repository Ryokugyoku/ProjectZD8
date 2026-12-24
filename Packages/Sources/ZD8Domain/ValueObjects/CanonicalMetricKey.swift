import Foundation

/// 標準PIDと車種専用拡張PIDを車種・プロトコル横断で一意に結び付ける共通指標キーです。
nonisolated public enum CanonicalMetricKey: String, CaseIterable, Sendable, Hashable, Codable {
    // MARK: - 既存シード互換キー（ユニーク 13 ケース）

    /// 冷却水温（`°C`）です。
    case engineCoolantTemperature = "engine_coolant_temperature"
    /// エンジン回転数（`rpm`）です。
    case engineSpeed = "engine_speed"
    /// 車速（`km/h`）です。
    case vehicleSpeed = "vehicle_speed"
    /// 吸気温（`°C`）です。
    case intakeAirTemperature = "intake_air_temperature"
    /// 絶対スロットル開度（`%`）です。
    case absoluteThrottlePosition = "absolute_throttle_position"
    /// バッテリー／ECU電源電圧（`V`）です。
    case batteryVoltage = "battery_voltage"
    /// エンジン油温（`°C`）です。
    case engineOilTemperature = "engine_oil_temperature"
    /// 現在のギア比／ギア（`ratio`）です。
    case currentGear = "current_gear"
    /// 累積走行距離・オドメータ（`km`）です。
    case odometer = "odometer"
    /// ステアリング舵角（`°`）です。
    case steeringAngle = "steering_angle"
    /// ブレーキスイッチ状態（`state`）です。
    case brakeSwitch = "brake_switch"
    /// ATフルード温度（`°C`）です。
    case atFluidTemperature = "at_fluid_temperature"
    /// トルクコンバータタービン回転数（`rpm`）です。
    case turbineSpeed = "turbine_speed"

    // MARK: - エンジン（標準主要・将来拡張）

    /// 計算エンジン負荷（`%`）です。
    case calculatedEngineLoad = "calculated_engine_load"
    /// 点火進角（`°`）です。
    case timingAdvance = "timing_advance"
    /// 吸入空気流量（`g/s`）です。
    case massAirFlowRate = "mass_air_flow_rate"
    /// インテークマニホールド絶対圧（`kPa`）です。
    case intakeManifoldPressure = "intake_manifold_pressure"
    /// 短期燃料トリム バンク1（`%`）です。
    case shortTermFuelTrimBank1 = "short_term_fuel_trim_bank_1"
    /// 長期燃料トリム バンク1（`%`）です。
    case longTermFuelTrimBank1 = "long_term_fuel_trim_bank_1"
    /// 短期燃料トリム バンク2（`%`）です。
    case shortTermFuelTrimBank2 = "short_term_fuel_trim_bank_2"
    /// 長期燃料トリム バンク2（`%`）です。
    case longTermFuelTrimBank2 = "long_term_fuel_trim_bank_2"
    /// 相対燃圧（`kPa`）です。
    case fuelRailPressureRelative = "fuel_rail_pressure_relative"
    /// ゲージ燃圧（`kPa`）です。
    case fuelRailGaugePressure = "fuel_rail_gauge_pressure"
    /// 絶対燃圧（`kPa`）です。
    case fuelRailAbsolutePressure = "fuel_rail_absolute_pressure"
    /// 指令EGR開度（`%`）です。
    case commandedEGR = "commanded_egr"
    /// エンジン燃料消費率（`L/h`）です。
    case engineFuelRate = "engine_fuel_rate"
    /// 実エンジントルク比（`%`）です。
    case actualEngineTorque = "actual_engine_torque"
    /// 基準エンジントルク（`Nm`）です。
    case engineReferenceTorque = "engine_reference_torque"
    /// 吸気VVT進角 バンク1（`°`）です。
    case vvtIntakeAngleBank1 = "vvt_intake_angle_bank1"
    /// 吸気VVT目標角 バンク1（`°`）です。
    case vvtIntakeTargetBank1 = "vvt_intake_target_bank1"
    /// 排気VVT進角 バンク1（`°`）です。
    case vvtExhaustAngleBank1 = "vvt_exhaust_angle_bank1"
    /// 排気VVT目標角 バンク1（`°`）です。
    case vvtExhaustTargetBank1 = "vvt_exhaust_target_bank1"
    /// 吸気VVT進角 バンク2（`°`）です。
    case vvtIntakeAngleBank2 = "vvt_intake_angle_bank2"
    /// 排気VVT進角 バンク2（`°`）です。
    case vvtExhaustAngleBank2 = "vvt_exhaust_angle_bank2"
    /// ノック補正学習値（`°`）です。
    case knockCorrection = "knock_correction"
    /// ノック遅角量（`°`）です。
    case knockRetard = "knock_retard"
    /// 1番気筒失火回数（`count`）です。
    case misfireCountCyl1 = "misfire_count_cyl1"
    /// 2番気筒失火回数（`count`）です。
    case misfireCountCyl2 = "misfire_count_cyl2"
    /// 3番気筒失火回数（`count`）です。
    case misfireCountCyl3 = "misfire_count_cyl3"
    /// 4番気筒失火回数（`count`）です。
    case misfireCountCyl4 = "misfire_count_cyl4"
    /// 1番気筒ラフネス（`count`）です。
    case cylinderRoughnessCyl1 = "cylinder_roughness_cyl1"
    /// 2番気筒ラフネス（`count`）です。
    case cylinderRoughnessCyl2 = "cylinder_roughness_cyl2"
    /// 3番気筒ラフネス（`count`）です。
    case cylinderRoughnessCyl3 = "cylinder_roughness_cyl3"
    /// 4番気筒ラフネス（`count`）です。
    case cylinderRoughnessCyl4 = "cylinder_roughness_cyl4"

    // MARK: - 熱マネジメント（標準主要・将来拡張）

    /// 触媒温度 バンク1 センサー1（`°C`）です。
    case catalystTemperatureB1S1 = "catalyst_temperature_b1s1"
    /// DPF温度（`°C`）です。
    case dieselParticulateFilterTemperature = "diesel_particulate_filter_temperature"
    /// MTデファレンシャル油温（`°C`）です。
    case mtDifferentialOilTemperature = "mt_differential_oil_temperature"
    /// 冷却ファンデューティ（`%`）です。
    case coolingFanDuty = "cooling_fan_duty"
    /// インタークーラー出口温度（`°C`）です。
    case intercoolerOutletTemperature = "intercooler_outlet_temperature"

    // MARK: - 駆動・ミッション（標準主要・将来拡張）

    /// 相対スロットル開度（`%`）です。
    case relativeThrottlePosition = "relative_throttle_position"
    /// アクセルペダル開度 D（`%`）です。
    case acceleratorPedalPositionD = "accelerator_pedal_position_d"
    /// アクセルペダル開度 E（`%`）です。
    case acceleratorPedalPositionE = "accelerator_pedal_position_e"
    /// アクセルペダル開度 F（`%`）です。
    case acceleratorPedalPositionF = "accelerator_pedal_position_f"
    /// 相対アクセルペダル開度（`%`）です。
    case relativeAcceleratorPedalPosition = "relative_accelerator_pedal_position"
    /// ギアポジション（`gear`）です。
    case gearPosition = "gear_position"
    /// シフトレバー位置（`state`）です。
    case shiftPosition = "shift_position"
    /// クラッチスイッチ状態（`state`）です。
    case clutchSwitch = "clutch_switch"
    /// ロックアップクラッチ状態（`state`）です。
    case lockupClutchState = "lockup_clutch_state"
    /// トランスミッションライン圧（`kPa`）です。
    case linePressure = "line_pressure"
    /// 前左車輪速（`km/h`）です。
    case wheelSpeedFL = "wheel_speed_fl"
    /// 前右車輪速（`km/h`）です。
    case wheelSpeedFR = "wheel_speed_fr"
    /// 後左車輪速（`km/h`）です。
    case wheelSpeedRL = "wheel_speed_rl"
    /// 後右車輪速（`km/h`）です。
    case wheelSpeedRR = "wheel_speed_rr"

    // MARK: - 走行・ドライビング（将来拡張）

    /// ブレーキ油圧（`kPa`）です。
    case brakePressure = "brake_pressure"
    /// 横加速度（`m/s²`）です。
    case lateralAcceleration = "lateral_acceleration"
    /// 前後加速度（`m/s²`）です。
    case longitudinalAcceleration = "longitudinal_acceleration"
    /// ヨーレート（`°/s`）です。
    case yawRate = "yaw_rate"

    // MARK: - 電装・ヘルス（標準主要・将来拡張）

    /// 外気温（`°C`）です。
    case ambientAirTemperature = "ambient_air_temperature"
    /// 大気圧（`kPa`）です。
    case absoluteBarometricPressure = "absolute_barometric_pressure"
    /// 燃料タンク残量（`%`）です。
    case fuelTankLevel = "fuel_tank_level"
    /// エンジン始動後稼働時間（`s`）です。
    case runTimeSinceEngineStart = "run_time_since_engine_start"
    /// MIL点灯中の走行距離（`km`）です。
    case distanceWithMILOn = "distance_with_mil_on"
    /// 診断コード消去後の走行距離（`km`）です。
    case distanceSinceCodesCleared = "distance_since_codes_cleared"
    /// バッテリー電流（`A`）です。
    case batteryCurrent = "battery_current"
    /// バッテリー温度（`°C`）です。
    case batteryTemperature = "battery_temperature"
    /// バッテリー充電率 SOC（`%`）です。
    case batterySOC = "battery_soc"
    /// オルタネーター制御デューティ（`%`）です。
    case alternatorDuty = "alternator_duty"
    /// トリップ走行距離（`km`）です。
    case tripDistance = "trip_distance"
    /// トリップ回数（`count`）です。
    case tripCount = "trip_count"
}
