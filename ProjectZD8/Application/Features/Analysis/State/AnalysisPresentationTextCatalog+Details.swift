import Foundation

/// `AnalysisPresentationTextCatalog` の駆動・走行・電装ドメイン文言エントリ群です。
extension AnalysisPresentationTextCatalog {
    static let drivetrainEntries: [Entry] = [
        Entry(key: "analysis.drivetrain.transmission_mode.auto", ja: "自動判定", en: "Auto"),
        Entry(key: "analysis.drivetrain.transmission_mode.stepped", ja: "有段（MT/AT/DCT）", en: "Stepped (MT/AT/DCT)"),
        Entry(key: "analysis.drivetrain.transmission_mode.cvt", ja: "無段変速（CVT）", en: "CVT"),
        Entry(key: "analysis.drivetrain.classification.manual_override", ja: "手動設定種別を適用中", en: "Manual transmission mode applied"),
        Entry(key: "analysis.drivetrain.classification.auto_confident", ja: "取得範囲内で自動判定", en: "Automatically classified from observed ratios"),
        Entry(key: "analysis.drivetrain.classification.auto_tentative", ja: "サンプル少・暫定判定", en: "Tentative classification (limited samples)"),
        Entry(key: "analysis.drivetrain.classification.evidence.title", ja: "トランスミッション種別判定", en: "Transmission Classification"),
        Entry(key: "analysis.drivetrain.stepped.source.configured", ja: "設定ギア比基準", en: "Configured Gear Ratios"),
        Entry(key: "analysis.drivetrain.stepped.source.clustered", ja: "実測比クラスタ推定", en: "Clustered Speed/RPM Ratio"),
        Entry(key: "analysis.drivetrain.stepped.evidence.title", ja: "0.5 秒ギア段滞在・シフト頻度", en: "0.5s Gear Usage & Shift Frequency"),
        Entry(key: "analysis.drivetrain.cvt.unit.effective_ratio", ja: "換算総変速比", en: "Effective Ratio"),
        Entry(key: "analysis.drivetrain.cvt.unit.speed_per_1000rpm", ja: "km/h / 1000rpm", en: "km/h per 1000rpm"),
        Entry(key: "analysis.drivetrain.cvt.sticking_elevated", ja: "同一レシオ帯の長時間滞留を観測", en: "Prolonged ratio holding observed"),
        Entry(key: "analysis.drivetrain.cvt.sticking_stable", ja: "取得範囲内で安定推移", en: "Stable within observed data"),
        Entry(key: "analysis.drivetrain.cvt.drift_notable", ja: "巡航回転数ドリフト観測値（実車点検目安）", en: "Observed cruise RPM drift (physical check reference)"),
        Entry(key: "analysis.drivetrain.cvt.drift_stable", ja: "巡航回転数は取得範囲内で安定推移", en: "Cruise RPM stable within observed data"),
        Entry(key: "analysis.drivetrain.cvt.evidence.title", ja: "CVT 連続レシオ・巡航ドリフト", en: "CVT Continuous Ratio & Cruise Drift"),
        Entry(key: "analysis.drivetrain.throttle.evidence.title", ja: "電スロ追従応答", en: "Electronic Throttle Response"),
        Entry(key: "analysis.drivetrain.atf.evidence.title", ja: "AT 油温分布", en: "AT Fluid Temperature Distribution")
    ]

    static let drivingEntries: [Entry] = [
        Entry(key: "analysis.driving.severe.short_trip", ja: "短距離走行比率", en: "Short-Trip Ratio"),
        Entry(key: "analysis.driving.severe.low_speed", ja: "低速・渋滞走行比率", en: "Low-Speed / Congestion Ratio"),
        Entry(key: "analysis.driving.severe.high_rpm_or_load", ja: "高負荷走行比率", en: "High-Load / High-RPM Ratio"),
        Entry(key: "analysis.driving.severe.uphill_mountain", ja: "登坂・山岳走行比率", en: "Uphill / Mountain Ratio"),
        Entry(key: "analysis.driving.severe.adverse_weather", ja: "悪天候・極端気温比率", en: "Adverse Weather / Extreme Temp Ratio"),
        Entry(
            key: "analysis.driving.severe_condition.evidence.title",
            ja: "高負荷走行比率（シビアコンディション項目別集計）",
            en: "High-Load Driving Ratio (Severe Condition Breakdown)"
        ),
        Entry(key: "analysis.driving.fuel_waterfall.step.base", ja: "基準理論燃費", en: "Base Theoretical Fuel Economy"),
        Entry(key: "analysis.driving.fuel_waterfall.step.gradeImpact", ja: "勾配負荷影響", en: "Grade Impact"),
        Entry(key: "analysis.driving.fuel_waterfall.step.weatherAeroImpact", ja: "気象・空力影響", en: "Weather & Aero Impact"),
        Entry(key: "analysis.driving.fuel_waterfall.step.coldAndIdleImpact", ja: "冷間・アイドル影響", en: "Cold & Idle Impact"),
        Entry(key: "analysis.driving.fuel_waterfall.step.actual", ja: "実測理論燃費", en: "Observed Theoretical Fuel Economy"),
        Entry(
            key: "analysis.driving.fuel_waterfall.notice.lambda_assumed",
            ja: "当量比 λ 未取得のため理論空燃比仮定で算出しています",
            en: "Calculated assuming λ = 1.0 (equivalence ratio unavailable)"
        ),
        Entry(
            key: "analysis.driving.fuel_waterfall.notice.no_elevation",
            ja: "標高データ不在のため勾配影響は 0 として算出しています",
            en: "Grade impact set to 0 (elevation data unavailable)"
        ),
        Entry(
            key: "analysis.driving.fuel_waterfall.notice.no_weather",
            ja: "気象データ不在のため空力・空気密度影響は 0 として算出しています",
            en: "Weather/aero impact set to 0 (weather data unavailable)"
        ),
        Entry(key: "analysis.driving.fuel_waterfall.evidence.title", ja: "理論燃費（MAF × λ）負荷分解", en: "Theoretical Fuel Economy Waterfall"),
        Entry(key: "analysis.driving.style.evidence.title", ja: "運転スタイル集計", en: "Driving Style Profile"),
        Entry(
            key: "analysis.driving.road_regulation.excluded_removed_notice",
            ja: "ローカル未保持（.removed）のセッションは車速ログ不在のため集計から除外されています",
            en: "Sessions without local raw logs (.removed) are excluded"
        ),
        Entry(key: "analysis.driving.road_regulation.evidence.title", ja: "交通規制横断集計", en: "Cross-Session Road Regulation Summary")
    ]

    static let electricalEntries: [Entry] = [
        Entry(key: "analysis.electrical.temperature_band.low", ja: "低温帯（10°C未満）", en: "Low Temp (< 10°C)"),
        Entry(key: "analysis.electrical.temperature_band.normal", ja: "常温帯（10〜25°C）", en: "Moderate Temp (10-25°C)"),
        Entry(key: "analysis.electrical.temperature_band.high", ja: "高温帯（25°C以上）", en: "High Temp (>= 25°C)"),
        Entry(
            key: "analysis.electrical.voltage_trends.title",
            ja: "始動・充電電圧傾向（3 ライン × 外気温）",
            en: "Starting & Charging Voltage Trend"
        ),
        Entry(
            key: "analysis.electrical.source_isolation.title",
            ja: "始動側・充電側 電圧傾向切り分け",
            en: "Starting vs Charging Voltage Tendency"
        ),
        Entry(key: "analysis.electrical.charging_balance.title", ja: "充電収支バランス", en: "Charging Balance"),
        Entry(
            key: "analysis.electrical.diagnostic_distance.title",
            ja: "MIL 点灯・消去後距離履歴（取得範囲内）",
            en: "MIL On & Cleared Distance History (Observed Range)"
        ),
        Entry(key: "analysis.electrical.observation_status.insufficient_data", ja: "データ不足", en: "Insufficient Data"),
        Entry(key: "analysis.electrical.observation_status.stable", ja: "取得範囲内で安定推移", en: "Stable within observed data"),
        Entry(key: "analysis.electrical.observation_status.attention_recommended", ja: "確認目安の傾向あり", en: "Check reference observed"),
        Entry(key: "analysis.electrical.battery_tendency.insufficient_data", ja: "始動電圧サンプルが不足しています", en: "Insufficient starting voltage samples"),
        Entry(
            key: "analysis.electrical.battery_tendency.low_starting_voltage",
            ja: "始動時最低電圧の低下傾向が観測されています",
            en: "Lower minimum starting voltage trend observed"
        ),
        Entry(
            key: "analysis.electrical.battery_tendency.stable",
            ja: "始動時最低電圧推移は基準範囲内です",
            en: "Minimum starting voltage trend within reference range"
        ),
        Entry(
            key: "analysis.electrical.alternator_tendency.insufficient_data",
            ja: "走行充電電圧サンプルが不足しています",
            en: "Insufficient driving voltage samples"
        ),
        Entry(
            key: "analysis.electrical.alternator_tendency.high_charging",
            ja: "走行中充電電圧の高位推移傾向が観測されています",
            en: "Elevated driving charging voltage trend observed"
        ),
        Entry(
            key: "analysis.electrical.alternator_tendency.low_charging",
            ja: "走行中充電電圧の低位推移傾向が観測されています",
            en: "Lower driving charging voltage trend observed"
        ),
        Entry(
            key: "analysis.electrical.alternator_tendency.unstable",
            ja: "走行中充電電圧の変動幅拡大傾向が観測されています",
            en: "Wider driving charging voltage variation observed"
        ),
        Entry(
            key: "analysis.electrical.alternator_tendency.stable",
            ja: "走行中充電電圧は取得範囲内で安定推移しています",
            en: "Driving charging voltage stable within observed data"
        ),
        Entry(key: "analysis.electrical.charging_balance.status.insufficient_data", ja: "データ不足", en: "Insufficient Data"),
        Entry(key: "analysis.electrical.charging_balance.status.balanced", ja: "充電収支はバランスしています", en: "Charging balance maintained"),
        Entry(
            key: "analysis.electrical.charging_balance.status.low_recovery_tendency",
            ja: "短距離比率等により充電回復時間少の傾向",
            en: "Lower charging recovery time tendency observed"
        ),
        Entry(key: "analysis.electrical.mil.status.positive_observed", ja: "取得範囲内で MIL 点灯記録が観測されています", en: "MIL on distance > 0 km observed within data"),
        Entry(key: "analysis.electrical.mil.status.zero_observed", ja: "MIL 点灯記録 0 km（取得範囲内）", en: "MIL On Distance 0 km (within observed data)"),
        Entry(key: "analysis.electrical.mil.status.unavailable", ja: "MIL / 消去後距離 PID 未取得", en: "MIL / Cleared distance PIDs not recorded")
    ]
}
