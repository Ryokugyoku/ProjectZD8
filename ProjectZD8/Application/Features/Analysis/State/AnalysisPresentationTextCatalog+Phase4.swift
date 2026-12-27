import Foundation

/// `AnalysisPresentationTextCatalog` の Phase 4 拡張診断・Tier 2 動的セクション・3 表現モードチャート文言エントリ群です。
///
/// `SessionAnalysisSafetyValidator` 準拠のため、故障断定・健康度割合・劣化率・残存寿命・修理処方表現を一切含めず、
/// 客観的観察表現のみを定義します。
nonisolated extension AnalysisPresentationTextCatalog {
    /// Phase 4（Slice 5A〜8）で共通参照される全ローカライズエントリ一覧です。
    static let phase4Entries: [Entry] =
        phase4CommonAndChartEntries
            + phase4EngineEntries
            + phase4ThermalEntries
            + phase4DrivetrainEntries
            + phase4DrivingEntries
            + phase4ElectricalEntries

    /// ハブ拡張観察・Tier 2 動的セクション・未観測バッジ・3 表現モードチャート共通エントリです。
    private static let phase4CommonAndChartEntries: [Entry] = [
        Entry(
            key: "analysis.hub.status.extended_observation_only",
            ja: "拡張観察中（客観データあり）",
            en: "Extended Observation (Observed Data)"
        ),
        Entry(
            key: "analysis.phase4.badge.unobserved",
            ja: "期間内データ不足（未観測）",
            en: "Insufficient data in period (unobserved)"
        ),
        Entry(
            key: "analysis.phase4.dynamic_section.title",
            ja: "その他の取得済み指標",
            en: "Other Observed Metrics"
        ),
        Entry(
            key: "analysis.phase4.dynamic_section.subtitle",
            ja: "検証済みの公式・コミュニティ定義から自動分類された追加観測指標です",
            en: "Additional verified metrics grouped from official and community definitions"
        ),
        Entry(key: "analysis.phase4.dynamic_section.stat.min", ja: "最小", en: "Min"),
        Entry(key: "analysis.phase4.dynamic_section.stat.median", ja: "中央値", en: "Median"),
        Entry(key: "analysis.phase4.dynamic_section.stat.p95", ja: "95%点", en: "P95"),
        Entry(key: "analysis.phase4.dynamic_section.stat.max", ja: "最大", en: "Max"),
        Entry(key: "analysis.phase4.dynamic_section.stat.latest", ja: "最新", en: "Latest"),
        Entry(key: "analysis.phase4.dynamic_section.stat.samples", ja: "サンプル数", en: "Samples"),
        Entry(key: "analysis.phase4.dynamic_section.stat.median_gap", ja: "中央間隔", en: "Median Gap"),
        Entry(key: "analysis.phase4.dynamic_section.origin.label", ja: "定義由来", en: "Definition Origin"),
        Entry(key: "analysis.phase4.dynamic_section.revision.label", ja: "改訂", en: "Revision"),
        Entry(
            key: "analysis.phase4.chart.mode.continuous_gapped",
            ja: "連続波形（欠測切断）",
            en: "Continuous Waveform (Gap-Segmented)"
        ),
        Entry(
            key: "analysis.phase4.chart.mode.discrete_step_band",
            ja: "ON/OFF ステップ帯",
            en: "ON/OFF Step Band"
        ),
        Entry(
            key: "analysis.phase4.chart.mode.sparse_point_plot",
            ja: "低頻度実測点プロット",
            en: "Low-Frequency Sample Plot"
        ),
        Entry(key: "analysis.phase4.chart.unmeasured_gap", ja: "未計測区間", en: "Unmeasured Interval"),
        Entry(key: "analysis.phase4.chart.observed_point", ja: "実測点", en: "Observed Point"),
        Entry(key: "analysis.phase4.chart.legend.median_gap", ja: "中央サンプリング間隔", en: "Median Sampling Interval")
    ]

    /// エンジン系統（#13）Tier 1 拡張見出し・サブ指標・タイトルエントリです。
    private static let phase4EngineEntries: [Entry] = [
        Entry(
            key: "analysis.phase4.engine.vvt_knock.section.title",
            ja: "VVT 追従・ノック観察",
            en: "VVT Tracking & Knock Observation"
        ),
        Entry(
            key: "analysis.phase4.engine.roughness_misfire.section.title",
            ja: "気筒別ラフネス・失火観察",
            en: "Per-Cylinder Roughness & Misfire"
        ),
        Entry(
            key: "analysis.phase4.engine.fuel_torque.section.title",
            ja: "燃圧・トルク・燃料消費・EGR 観察",
            en: "Fuel Pressure, Torque, Fuel Rate & EGR"
        ),
        Entry(key: "analysis.phase4.engine.vvt.actual", ja: "実進角", en: "Actual Angle"),
        Entry(key: "analysis.phase4.engine.vvt.target", ja: "目標角", en: "Target Angle"),
        Entry(key: "analysis.phase4.engine.vvt.mean_abs_deviation", ja: "平均絶対偏差", en: "Mean Abs. Deviation"),
        Entry(key: "analysis.phase4.engine.vvt.p95_abs_deviation", ja: "95%絶対偏差", en: "P95 Abs. Deviation"),
        Entry(key: "analysis.phase4.engine.vvt.max_abs_deviation", ja: "最大絶対偏差", en: "Max Abs. Deviation"),
        Entry(key: "analysis.phase4.engine.vvt.paired_samples", ja: "結合ペア数", en: "Paired Samples"),
        Entry(key: "analysis.phase4.engine.knock.nonzero_events", ja: "非ゼロ観測数", en: "Non-Zero Events"),
        Entry(key: "analysis.phase4.engine.roughness.peak_cylinder", ja: "最大値気筒", en: "Peak Cylinder"),
        Entry(
            key: "analysis.phase4.engine.roughness.inter_cylinder_median_range",
            ja: "気筒間中央値レンジ",
            en: "Inter-Cylinder Median Range"
        ),
        Entry(
            key: "analysis.phase4.engine.roughness.inter_cylinder_max_range",
            ja: "気筒間最大値レンジ",
            en: "Inter-Cylinder Max Range"
        ),
        Entry(key: "analysis.phase4.engine.misfire.session_increment", ja: "期間内増分", en: "Session Increment"),
        Entry(key: "analysis.phase4.engine.misfire.total_increment", ja: "全気筒増分合計", en: "Total Increment"),
        Entry(
            key: "analysis.phase4.engine.misfire.occurred_cylinders",
            ja: "増分・非ゼロ観測気筒",
            en: "Observed Cylinders"
        ),
        Entry(key: "analysis.engine.fuel_rail_pressure_relative.title", ja: "相対燃圧", en: "Relative Fuel Rail Pressure"),
        Entry(key: "analysis.engine.fuel_rail_gauge_pressure.title", ja: "ゲージ燃圧", en: "Gauge Fuel Rail Pressure"),
        Entry(key: "analysis.engine.fuel_rail_absolute_pressure.title", ja: "絶対燃圧", en: "Absolute Fuel Rail Pressure"),
        Entry(key: "analysis.engine.actual_engine_torque.title", ja: "実エンジントルク比", en: "Actual Engine Torque"),
        Entry(key: "analysis.engine.engine_reference_torque.title", ja: "基準エンジントルク", en: "Engine Reference Torque"),
        Entry(key: "analysis.engine.fuel_rate.title", ja: "エンジン燃料消費率", en: "Engine Fuel Rate"),
        Entry(key: "analysis.engine.commanded_egr.title", ja: "指令 EGR 開度", en: "Commanded EGR"),
        Entry(key: "analysis.engine.vvt.intake_bank1.title", ja: "吸気 VVT（バンク 1）", en: "Intake VVT (Bank 1)"),
        Entry(key: "analysis.engine.vvt.exhaust_bank1.title", ja: "排気 VVT（バンク 1）", en: "Exhaust VVT (Bank 1)"),
        Entry(key: "analysis.engine.vvt.intake_bank2.title", ja: "吸気 VVT（バンク 2）", en: "Intake VVT (Bank 2)"),
        Entry(key: "analysis.engine.vvt.exhaust_bank2.title", ja: "排気 VVT（バンク 2）", en: "Exhaust VVT (Bank 2)"),
        Entry(key: "analysis.engine.knock.correction.title", ja: "ノック補正学習値", en: "Knock Correction"),
        Entry(key: "analysis.engine.knock.retard.title", ja: "ノック遅角量", en: "Knock Retard"),
        Entry(key: "analysis.engine.roughness.summary.title", ja: "気筒別ラフネス比較", en: "Cylinder Roughness Comparison"),
        Entry(key: "analysis.engine.roughness.cyl1.title", ja: "第 1 気筒ラフネス", en: "Cylinder 1 Roughness"),
        Entry(key: "analysis.engine.roughness.cyl2.title", ja: "第 2 気筒ラフネス", en: "Cylinder 2 Roughness"),
        Entry(key: "analysis.engine.roughness.cyl3.title", ja: "第 3 気筒ラフネス", en: "Cylinder 3 Roughness"),
        Entry(key: "analysis.engine.roughness.cyl4.title", ja: "第 4 気筒ラフネス", en: "Cylinder 4 Roughness"),
        Entry(
            key: "analysis.engine.misfire.summary.title",
            ja: "気筒別失火カウンタ比較",
            en: "Cylinder Misfire Counter Comparison"
        ),
        Entry(key: "analysis.engine.misfire.cyl1.title", ja: "第 1 気筒失火カウンタ", en: "Cylinder 1 Misfire Counter"),
        Entry(key: "analysis.engine.misfire.cyl2.title", ja: "第 2 気筒失火カウンタ", en: "Cylinder 2 Misfire Counter"),
        Entry(key: "analysis.engine.misfire.cyl3.title", ja: "第 3 気筒失火カウンタ", en: "Cylinder 3 Misfire Counter"),
        Entry(key: "analysis.engine.misfire.cyl4.title", ja: "第 4 気筒失火カウンタ", en: "Cylinder 4 Misfire Counter")
    ]

    /// 熱マネジメント系統（#14）Tier 1 拡張見出し・サブ指標・タイトルエントリです。
    private static let phase4ThermalEntries: [Entry] = [
        Entry(
            key: "analysis.phase4.thermal.extended.section.title",
            ja: "補助熱管理・補機温度観察",
            en: "Auxiliary Thermal & Component Temps"
        ),
        Entry(key: "analysis.phase4.thermal.extended.median", ja: "中央値", en: "Median"),
        Entry(key: "analysis.phase4.thermal.extended.p95", ja: "95%点", en: "P95"),
        Entry(key: "analysis.phase4.thermal.extended.peak", ja: "最大値", en: "Peak"),
        Entry(key: "analysis.phase4.thermal.extended.latest", ja: "最新値", en: "Latest"),
        Entry(
            key: "analysis.thermal.extended.catalyst_temp_b1s1.title",
            ja: "触媒温度（バンク 1 センサー 1）",
            en: "Catalyst Temperature (B1S1)"
        ),
        Entry(
            key: "analysis.thermal.extended.mt_diff_oil_temp.title",
            ja: "MT / デフ油温",
            en: "MT / Differential Oil Temperature"
        ),
        Entry(
            key: "analysis.thermal.extended.intercooler_outlet_temp.title",
            ja: "インタークーラー出口温度",
            en: "Intercooler Outlet Temperature"
        ),
        Entry(key: "analysis.thermal.extended.dpf_temp.title", ja: "DPF 温度", en: "DPF Temperature"),
        Entry(key: "analysis.thermal.extended.cooling_fan_duty.title", ja: "冷却ファンデューティ", en: "Cooling Fan Duty")
    ]

    /// 駆動・ミッション系統（#15）Tier 1 拡張見出し・サブ指標・タイトルエントリです。
    private static let phase4DrivetrainEntries: [Entry] = [
        Entry(
            key: "analysis.phase4.drivetrain.extended.section.title",
            ja: "駆動系拡張観察（トルコン・ギア・ライン圧）",
            en: "Extended Drivetrain Observation"
        ),
        Entry(
            key: "analysis.phase4.drivetrain.torque_converter.title",
            ja: "トルコン速度比・スリップ回転差",
            en: "Torque Converter Ratio & Slip"
        ),
        Entry(
            key: "analysis.phase4.drivetrain.discrete_states.title",
            ja: "ギア・シフト・クラッチ状態分布",
            en: "Gear, Shift & Clutch State Distribution"
        ),
        Entry(
            key: "analysis.phase4.drivetrain.line_pressure.title",
            ja: "トランスミッションライン圧",
            en: "Transmission Line Pressure"
        ),
        Entry(
            key: "analysis.phase4.drivetrain.torque_converter.speed_ratio",
            ja: "速度比（タービン/エンジン）",
            en: "Speed Ratio (Turbine/Engine)"
        ),
        Entry(key: "analysis.phase4.drivetrain.torque_converter.slip_rpm", ja: "スリップ回転差", en: "Slip RPM"),
        Entry(key: "analysis.phase4.drivetrain.torque_converter.joined_pairs", ja: "結合ペア数", en: "Joined Pairs"),
        Entry(key: "analysis.phase4.drivetrain.torque_converter.tolerance", ja: "結合許容窓", en: "Join Window"),
        Entry(key: "analysis.phase4.drivetrain.discrete.on_ratio", ja: "ON 比率", en: "ON Ratio"),
        Entry(key: "analysis.phase4.drivetrain.discrete.on_transitions", ja: "ON 切替回数", en: "ON Transitions"),
        Entry(key: "analysis.phase4.drivetrain.gear_position.title", ja: "ギアポジション", en: "Gear Position"),
        Entry(key: "analysis.phase4.drivetrain.shift_position.title", ja: "シフトレバー位置", en: "Shift Position"),
        Entry(key: "analysis.phase4.drivetrain.clutch_switch.title", ja: "クラッチスイッチ", en: "Clutch Switch"),
        Entry(
            key: "analysis.phase4.drivetrain.lockup_clutch_state.title",
            ja: "ロックアップクラッチ状態",
            en: "Lockup Clutch State"
        ),
        Entry(
            key: "analysis.drivetrain.torque_converter.evidence.title",
            ja: "トルコン速度比・スリップ回転差",
            en: "Torque Converter Speed Ratio & Slip"
        ),
        Entry(
            key: "analysis.drivetrain.extended.status.unjoined",
            ja: "対応時刻のペア未結合",
            en: "No time-aligned pairs joined"
        )
    ]

    /// 走行・ドライビング系統（#16）Tier 1 シャシー拡張見出し・サブ指標・タイトルエントリです。
    private static let phase4DrivingEntries: [Entry] = [
        Entry(
            key: "analysis.phase4.driving.chassis.section.title",
            ja: "シャシー・運動ダイナミクス観察",
            en: "Chassis & Motion Dynamics"
        ),
        Entry(
            key: "analysis.phase4.driving.wheel_speeds.section.title",
            ja: "4 輪車輪速・輪間速度差",
            en: "4-Wheel Speeds & Speed Differences"
        ),
        Entry(key: "analysis.phase4.driving.chassis.steering.left_max", ja: "左最大舵角", en: "Max Left Angle"),
        Entry(key: "analysis.phase4.driving.chassis.steering.right_max", ja: "右最大舵角", en: "Max Right Angle"),
        Entry(key: "analysis.phase4.driving.chassis.steering.abs_max", ja: "最大絶対舵角", en: "Max Abs. Angle"),
        Entry(key: "analysis.phase4.driving.chassis.brake.on_events", ja: "ブレーキ ON 回数", en: "Brake ON Events"),
        Entry(key: "analysis.phase4.driving.chassis.brake.on_ratio", ja: "ブレーキ ON 割合", en: "Brake ON Ratio"),
        Entry(key: "analysis.phase4.driving.chassis.brake.on_duration", ja: "ブレーキ ON 積算時間", en: "Brake ON Duration"),
        Entry(key: "analysis.phase4.driving.chassis.wheel.fl", ja: "前左 (FL)", en: "Front Left (FL)"),
        Entry(key: "analysis.phase4.driving.chassis.wheel.fr", ja: "前右 (FR)", en: "Front Right (FR)"),
        Entry(key: "analysis.phase4.driving.chassis.wheel.rl", ja: "後左 (RL)", en: "Rear Left (RL)"),
        Entry(key: "analysis.phase4.driving.chassis.wheel.rr", ja: "後右 (RR)", en: "Rear Right (RR)"),
        Entry(key: "analysis.phase4.driving.chassis.wheel.lr_diff", ja: "左右輪速度差", en: "Left-Right Diff"),
        Entry(key: "analysis.phase4.driving.chassis.wheel.fr_diff", ja: "前後輪速度差", en: "Front-Rear Diff"),
        Entry(key: "analysis.driving.chassis.steering_angle.evidence.title", ja: "ステアリング舵角", en: "Steering Angle"),
        Entry(
            key: "analysis.driving.chassis.brake_switch.evidence.title",
            ja: "ブレーキスイッチ作動",
            en: "Brake Switch Activity"
        ),
        Entry(key: "analysis.driving.chassis.brake_pressure.evidence.title", ja: "ブレーキ油圧", en: "Brake Pressure"),
        Entry(key: "analysis.driving.chassis.wheel_speed_fl.evidence.title", ja: "車輪速（前左 FL）", en: "Wheel Speed (FL)"),
        Entry(key: "analysis.driving.chassis.wheel_speed_fr.evidence.title", ja: "車輪速（前右 FR）", en: "Wheel Speed (FR)"),
        Entry(key: "analysis.driving.chassis.wheel_speed_rl.evidence.title", ja: "車輪速（後左 RL）", en: "Wheel Speed (RL)"),
        Entry(key: "analysis.driving.chassis.wheel_speed_rr.evidence.title", ja: "車輪速（後右 RR）", en: "Wheel Speed (RR)"),
        Entry(
            key: "analysis.driving.chassis.wheel_speed_lr_diff.evidence.title",
            ja: "左右輪速度差",
            en: "Left-Right Wheel Speed Difference"
        ),
        Entry(
            key: "analysis.driving.chassis.wheel_speed_fr_diff.evidence.title",
            ja: "前後輪速度差",
            en: "Front-Rear Wheel Speed Difference"
        ),
        Entry(
            key: "analysis.driving.chassis.lateral_acceleration.evidence.title",
            ja: "横加速度（横 G）",
            en: "Lateral Acceleration"
        ),
        Entry(
            key: "analysis.driving.chassis.longitudinal_acceleration.evidence.title",
            ja: "前後加速度（前後 G）",
            en: "Longitudinal Acceleration"
        ),
        Entry(key: "analysis.driving.chassis.yaw_rate.evidence.title", ja: "ヨーレート", en: "Yaw Rate")
    ]

    /// 電装・ヘルス系統（#17）Tier 1 拡張見出し・サブ指標・タイトルエントリです。
    private static let phase4ElectricalEntries: [Entry] = [
        Entry(
            key: "analysis.phase4.electrical.extended.section.title",
            ja: "バッテリー詳細・オドメータ推移観察",
            en: "Extended Battery & Odometer Observation"
        ),
        Entry(key: "analysis.phase4.electrical.odometer.start", ja: "開始時オドメータ", en: "Start Odometer"),
        Entry(key: "analysis.phase4.electrical.odometer.end", ja: "終了時オドメータ", en: "End Odometer"),
        Entry(key: "analysis.phase4.electrical.odometer.delta", ja: "期間内増分距離", en: "Observed Distance Delta"),
        Entry(
            key: "analysis.phase4.electrical.odometer.non_monotonic",
            ja: "逆転検知のため増分未算出",
            en: "Delta withheld (non-monotonic)"
        ),
        Entry(
            key: "analysis.phase4.electrical.odometer.insufficient_points",
            ja: "増分算出には2点以上の記録が必要",
            en: "At least 2 samples required to compute delta"
        ),
        Entry(
            key: "analysis.electrical.extended.battery_current.title",
            ja: "バッテリー充放電電流",
            en: "Battery Charge/Discharge Current"
        ),
        Entry(
            key: "analysis.electrical.extended.battery_temperature.title",
            ja: "バッテリー温度",
            en: "Battery Temperature"
        ),
        Entry(
            key: "analysis.electrical.extended.battery_soc.title",
            ja: "バッテリー充電率（SOC）",
            en: "Battery State of Charge (SOC)"
        ),
        Entry(
            key: "analysis.electrical.extended.alternator_duty.title",
            ja: "オルタネーター制御デューティ",
            en: "Alternator Control Duty"
        ),
        Entry(
            key: "analysis.electrical.extended.odometer.title",
            ja: "オドメータ記録推移",
            en: "Odometer Range Observation"
        )
    ]
}
