import Foundation

/// 解析 6 画面の純粋プレゼンテーションが出力する全ローカライズキーと日英の客観的観察文言を定義するカタログです。
///
/// 確定方針 1（`SessionAnalysisSafetyValidator` 準拠）に基づき、診断・故障断定・寿命予測・修理処方・健全ベースライン表現を排除しています。
nonisolated enum AnalysisPresentationTextCatalog {
    /// 言語種別です。
    nonisolated enum Language: Equatable, Sendable {
        /// 日本語です。
        case ja
        /// 英語です。
        case en
    }

    /// 1 キー分のローカライズ定義エントリです。
    nonisolated struct Entry: Equatable, Sendable {
        /// `Localizable.xcstrings` に対応するローカライズキーです。
        let key: String
        /// 日本語の客観的観察文言です。
        let ja: String
        /// 英語の客観的観察文言です。
        let en: String
    }

    /// 全解析画面のカタログエントリ一覧を返します。
    ///
    /// 責務: ハブ・5 詳細画面・共通フィルタ・整備ケア・エラーの全文言を網羅して提供します。
    static var allEntries: [Entry] {
        commonEntries + hubEntries + engineEntries + thermalEntries
            + drivetrainEntries + drivingEntries + electricalEntries + phase4Entries
    }

    /// キーに対する指定言語の文言を返します。
    ///
    /// 責務: カタログに存在するキーを日本語または英語の安全表現へ解決します。
    static func text(for key: String, language: Language) -> String? {
        guard let entry = entriesByKey[key] else { return nil }
        switch language {
        case .ja: return entry.ja
        case .en: return entry.en
        }
    }

    private static let entriesByKey: [String: Entry] = Dictionary(
        uniqueKeysWithValues: allEntries.map { ($0.key, $0) }
    )

    static let commonEntries: [Entry] = [
        Entry(key: "analysis.period_filter.all", ja: "全期間", en: "All Time"),
        Entry(key: "analysis.period_filter.last30Days", ja: "直近 30 日", en: "Last 30 Days"),
        Entry(key: "analysis.period_filter.last90Days", ja: "直近 90 日", en: "Last 90 Days"),
        Entry(key: "analysis.period_filter.last1Year", ja: "直近 1 年", en: "Last 1 Year"),
        Entry(key: "analysis.weather_filter.all", ja: "全天候", en: "All Weather"),
        Entry(key: "analysis.weather_filter.dryAndClear", ja: "晴天・乾燥", en: "Dry & Clear"),
        Entry(key: "analysis.weather_filter.rainOrWet", ja: "雨天・湿潤", en: "Rain / Wet"),
        Entry(key: "analysis.weather_filter.strongWind", ja: "強風条件", en: "Strong Wind"),
        Entry(key: "analysis.weather_filter.lowTemperature", ja: "低温（10°C未満）", en: "Low Temp (< 10°C)"),
        Entry(key: "analysis.weather_filter.highTemperature", ja: "高温（30°C以上）", en: "High Temp (>= 30°C)"),
        Entry(key: "analysis.weather_metric.temperatureCelsius", ja: "外気温", en: "Ambient Temperature"),
        Entry(key: "analysis.weather_metric.humidityRatio", ja: "相対湿度", en: "Relative Humidity"),
        Entry(key: "analysis.weather_metric.pressureHectopascals", ja: "気圧", en: "Atmospheric Pressure"),
        Entry(key: "analysis.weather_metric.precipitationIntensityMillimetersPerHour", ja: "降水強度", en: "Precipitation Intensity"),
        Entry(key: "analysis.weather_metric.windSpeedMetersPerSecond", ja: "風速", en: "Wind Speed"),
        Entry(key: "analysis.weather_metric.windDirectionDegrees", ja: "風向", en: "Wind Direction"),
        Entry(key: "analysis.weather_metric.conditionCode", ja: "天気状態", en: "Weather Condition"),
        Entry(key: "analysis.weather_metric.symbolName", ja: "天気アイコン", en: "Weather Symbol"),
        Entry(key: "analysis.maintenance_domain.engine", ja: "エンジン系整備記録", en: "Engine Maintenance Records"),
        Entry(key: "analysis.maintenance_domain.thermalManagement", ja: "熱マネジメント系整備記録", en: "Thermal Maintenance Records"),
        Entry(key: "analysis.maintenance_domain.drivetrain", ja: "駆動・ミッション系整備記録", en: "Drivetrain Maintenance Records"),
        Entry(key: "analysis.maintenance_domain.electrical", ja: "電装系整備記録", en: "Electrical Maintenance Records"),
        Entry(key: "analysis.maintenance.domain_empty", ja: "この系統に該当する整備記録はありません", en: "No maintenance records in this system"),
        Entry(key: "analysis.maintenance.target_remaining_km", ja: "設定目安まで 約 %lld km", en: "Approx. %lld km to target"),
        Entry(key: "analysis.maintenance.target_exceeded_km", ja: "設定目安から 約 %lld km 超過", en: "Approx. %lld km past target"),
        Entry(key: "analysis.maintenance.target_remaining_days", ja: "設定目安まで 約 %lld 日", en: "Approx. %lld days to target"),
        Entry(key: "analysis.maintenance.target_exceeded_days", ja: "設定目安から 約 %lld 日超過", en: "Approx. %lld days past target"),
        Entry(key: "analysis.maintenance.target_configured", ja: "設定目安あり", en: "Target configured"),
        Entry(key: "analysis.workspace.error.load_failed", ja: "解析データの読み込みに失敗しました", en: "Failed to load analysis data"),
        Entry(key: "analysis.batch_download.error.estimate", ja: "未ダウンロード件数の見積りに失敗しました", en: "Failed to estimate pending downloads"),
        Entry(key: "analysis.batch_download.error.failed", ja: "一括ダウンロードの実行に失敗しました", en: "Batch download failed"),
        Entry(key: "analysis.batch_download.error.partial", ja: "一部のセッションは取得できませんでした", en: "Some sessions could not be downloaded"),
        Entry(key: "analysis.preferences.error.save_failed", ja: "解析設定の保存に失敗しました", en: "Failed to save analysis preferences")
    ]

    static let hubEntries: [Entry] = [
        Entry(key: "analysis.hub.overall_stability.title", ja: "観察安定指標", en: "Observation Stability Index"),
        Entry(key: "analysis.hub.stability_trend.stable", ja: "安定傾向", en: "Stable Trend"),
        Entry(key: "analysis.hub.stability_trend.attentionRecommended", ja: "確認目安あり", en: "Review Recommended"),
        Entry(key: "analysis.hub.stability_trend.insufficientData", ja: "データ不足", en: "Insufficient Data"),
        Entry(key: "analysis.hub.system.engine.title", ja: "エンジン", en: "Engine"),
        Entry(key: "analysis.hub.system.thermalManagement.title", ja: "熱マネジメント", en: "Thermal Management"),
        Entry(key: "analysis.hub.system.drivetrain.title", ja: "駆動・ミッション", en: "Drivetrain"),
        Entry(key: "analysis.hub.system.drivingBehavior.title", ja: "走行・ドライビング", en: "Driving Behavior"),
        Entry(key: "analysis.hub.system.electrical.title", ja: "電装・電源", en: "Electrical & Power"),
        Entry(key: "analysis.hub.system.insufficient_data", ja: "観測データ不足", en: "Insufficient observation data"),
        Entry(key: "analysis.hub.system.engine.highlight.stable", ja: "基準値近傍（取得範囲内）", en: "Near reference range (within observed data)"),
        Entry(key: "analysis.hub.system.engine.highlight.attention", ja: "トリムまたは O2 偏位を観測", en: "Trim or O2 offset observed"),
        Entry(key: "analysis.hub.system.thermal.highlight.stable", ja: "取得範囲内で安定推移", en: "Stable within observed data"),
        Entry(key: "analysis.hub.system.thermal.highlight.attention", ja: "高油温・未暖気・水温変動を観測", en: "Elevated thermal load or coolant variation observed"),
        Entry(key: "analysis.hub.system.drivetrain.highlight.stable", ja: "取得範囲内で安定推移", en: "Stable within observed data"),
        Entry(key: "analysis.hub.system.drivetrain.highlight.attention", ja: "レシオ滞留または高油温を観測", en: "Ratio holding or elevated ATF temp observed"),
        Entry(key: "analysis.hub.system.driving.highlight.stable", ja: "高負荷比率は基準目安内", en: "High-load ratio within reference range"),
        Entry(key: "analysis.hub.system.driving.highlight.attention", ja: "高負荷走行項目の比率が高め", en: "Elevated ratio in severe-condition items"),
        Entry(key: "analysis.hub.system.electrical.highlight.stable", ja: "始動・充電電圧は安定推移", en: "Starting & charging voltages stable"),
        Entry(key: "analysis.hub.system.electrical.highlight.attention", ja: "電圧低下・変動または MIL 記録あり", en: "Voltage drop/variation or MIL record observed"),
        Entry(key: "analysis.hub.batch_download.hidden.title", ja: "解析対象ログなし", en: "No logs to analyze"),
        Entry(key: "analysis.hub.batch_download.hidden.detail", ja: "走行ログ記録後に集計されます", en: "Metrics appear after recording sessions"),
        Entry(key: "analysis.hub.batch_download.up_to_date.title", ja: "全セッション解析済み", en: "All sessions available locally"),
        Entry(key: "analysis.hub.batch_download.up_to_date.detail", ja: "対象セッションはすべて端末内に保持されています", en: "All target sessions are stored locally"),
        Entry(key: "analysis.hub.batch_download.available.title", ja: "未ダウンロードの走行ログがあります", en: "Pending session logs available"),
        Entry(key: "analysis.hub.batch_download.available.detail", ja: "一括ダウンロードで全期間の解析精度を高められます", en: "Batch download improves multi-session coverage"),
        Entry(key: "analysis.hub.batch_download.estimating.title", ja: "未ダウンロード容量を確認中", en: "Estimating download size"),
        Entry(key: "analysis.hub.batch_download.estimating.detail", ja: "対象件数と推定データ容量を集計しています", en: "Calculating session count and estimated size"),
        Entry(key: "analysis.hub.batch_download.downloading.title", ja: "走行ログを一括ダウンロード中", en: "Downloading session logs"),
        Entry(key: "analysis.hub.batch_download.downloading.detail", ja: "1 セッションずつ安全に復元しています", en: "Restoring sessions sequentially"),
        Entry(key: "analysis.hub.batch_download.completed.title", ja: "一括ダウンロード完了", en: "Batch download completed"),
        Entry(key: "analysis.hub.batch_download.completed.detail", ja: "解析結果を最新データで再集計しました", en: "Analysis refreshed with downloaded logs"),
        Entry(key: "analysis.hub.batch_download.partial.title", ja: "一部セッションを除き復元しました", en: "Partially restored"),
        Entry(key: "analysis.hub.batch_download.partial.detail", ja: "残りのセッションは再試行できます", en: "You can retry remaining sessions"),
        Entry(key: "analysis.hub.batch_download.failed.title", ja: "ダウンロードを完了できませんでした", en: "Could not complete download"),
        Entry(key: "analysis.hub.batch_download.failed.detail", ja: "通信状況を確認して再試行してください", en: "Check connectivity and retry"),
        Entry(key: "analysis.hub.batch_download.confirm.title", ja: "一括ダウンロードの確認", en: "Confirm Batch Download"),
        Entry(key: "analysis.hub.batch_download.confirm.message", ja: "未ダウンロードの走行ログを一括ダウンロードしますか？", en: "Download pending driving log sessions?"),
        Entry(key: "analysis.hub.batch_download.confirm.action", ja: "ダウンロード開始", en: "Start Download"),
        Entry(key: "analysis.hub.batch_download.confirm.cancel", ja: "キャンセル", en: "Cancel"),
        Entry(key: "analysis.hub.maintenance_care.empty", ja: "設定目安が登録されたケア項目はありません", en: "No maintenance target items configured"),
        Entry(key: "analysis.hub.empty.no_vehicle", ja: "車両を選択してください", en: "Select a vehicle"),
        Entry(
            key: "analysis.hub.empty.no_sessions",
            ja: "この車両の走行セッションがまだありません",
            en: "No driving sessions recorded for this vehicle"
        ),
        Entry(
            key: "analysis.hub.empty.filtered_empty",
            ja: "選択中の期間・天候条件に一致するセッションがありません",
            en: "No sessions match the selected period and weather filter"
        )
    ]

    static let engineEntries: [Entry] = [
        Entry(key: "analysis.engine.ltft_air_density.title", ja: "湿り空気密度補正 LTFT", en: "Air-Density Corrected LTFT"),
        Entry(key: "analysis.engine.warm_idle.title", ja: "暖気後アイドリング定点観察", en: "Warm Idle Observation"),
        Entry(key: "analysis.engine.deceleration_vacuum.title", ja: "減速時吸気負圧観察", en: "Deceleration Manifold Vacuum"),
        Entry(key: "analysis.engine.ignition_margin.title", ja: "高負荷時点火時期マージン", en: "High-Load Ignition Timing Margin"),
        Entry(key: "analysis.engine.o2_fluctuation.title", ja: "上流・下流 O2 揺らぎ比", en: "Upstream / Downstream O2 Fluctuation Ratio"),
        Entry(key: "analysis.engine.ltft.tendency.insufficientData.badge", ja: "データ不足", en: "Insufficient Data"),
        Entry(key: "analysis.engine.ltft.tendency.insufficientData.detail", ja: "LTFT サンプル不足のため集計対象外です", en: "Insufficient LTFT samples for observation"),
        Entry(key: "analysis.engine.ltft.tendency.withinReferenceRange.badge", ja: "基準値近傍（取得範囲内）", en: "Near reference range (within observed data)"),
        Entry(
            key: "analysis.engine.ltft.tendency.withinReferenceRange.detail",
            ja: "補正後 LTFT 偏位は参考範囲内に収まっています",
            en: "Corrected LTFT offset is within reference range"
        ),
        Entry(key: "analysis.engine.ltft.tendency.weatherDominated.badge", ja: "気象変動要因が主", en: "Weather-driven variation"),
        Entry(
            key: "analysis.engine.ltft.tendency.weatherDominated.detail",
            ja: "実測 LTFT 偏位は湿り空気密度変化で概ね説明可能です",
            en: "Observed LTFT offset aligns with moist air density changes"
        ),
        Entry(
            key: "analysis.engine.ltft.tendency.leanSideDeviation.badge",
            ja: "正側偏位（確認目安）",
            en: "Positive offset (check reference)"
        ),
        Entry(
            key: "analysis.engine.ltft.tendency.leanSideDeviation.detail",
            ja: "LTFT 補正偏位（燃料供給側・吸気系確認目安）",
            en: "LTFT corrected offset (fuel/intake check reference)"
        ),
        Entry(
            key: "analysis.engine.ltft.tendency.richSideDeviation.badge",
            ja: "負側偏位（確認目安）",
            en: "Negative offset (check reference)"
        ),
        Entry(
            key: "analysis.engine.ltft.tendency.richSideDeviation.detail",
            ja: "LTFT 補正偏位（燃圧・吸気計測系確認目安）",
            en: "LTFT corrected offset (fuel pressure/airflow check reference)"
        ),
        Entry(key: "analysis.engine.o2.signal.voltage", ja: "狭域 O2 電圧", en: "Narrowband O2 Voltage"),
        Entry(key: "analysis.engine.o2.signal.equivalence_ratio", ja: "広域空燃比等価比", en: "Wideband Equivalence Ratio")
    ]

    static let thermalEntries: [Entry] = [
        Entry(key: "analysis.thermal.preset.standard", ja: "標準（純正相当）", en: "Standard"),
        Entry(key: "analysis.thermal.preset.lowViscosity", ja: "低粘度省燃費（0W-16等）", en: "Low Viscosity (0W-16)"),
        Entry(key: "analysis.thermal.preset.highViscosity", ja: "高粘度スポーツ（5W-40等）", en: "High Viscosity (5W-40+)"),
        Entry(key: "analysis.thermal.preset.heavyDuty", ja: "耐熱重視（サーキット等）", en: "Heavy Duty"),
        Entry(key: "analysis.thermal.preset.custom", ja: "手動設定", en: "Custom"),
        Entry(key: "analysis.thermal.threshold_source.user_override", ja: "手動設定適用中", en: "Manual override applied"),
        Entry(key: "analysis.thermal.threshold_source.maintenance_record", ja: "整備記録から自動解決", en: "Resolved from maintenance record"),
        Entry(key: "analysis.thermal.threshold_source.default_standard", ja: "標準既定値（距離・時間ベース）", en: "Standard target reference"),
        Entry(key: "analysis.thermal.oil_heat_load.title", ja: "油温熱負荷指数", en: "Oil Thermal Load Index"),
        Entry(key: "analysis.thermal.cold_run_stress.title", ja: "未暖気高回転・高負荷", en: "Cold-Run High RPM / Load"),
        Entry(key: "analysis.thermal.cooling_recovery.title", ja: "冷却リカバリー速度", en: "Cooling Recovery Rate"),
        Entry(key: "analysis.thermal.cruise_coolant.title", ja: "巡航時水温安定帯", en: "Cruise Coolant Stability Band"),
        Entry(key: "analysis.thermal.cruise_tendency.insufficient_data.badge", ja: "データ不足", en: "Insufficient Data"),
        Entry(key: "analysis.thermal.cruise_tendency.insufficient_data.detail", ja: "巡航条件の水温サンプルが不足しています", en: "Insufficient cruise coolant samples"),
        Entry(key: "analysis.thermal.cruise_tendency.overcooling_tendency.badge", ja: "低温側推移", en: "Lower temperature trend"),
        Entry(
            key: "analysis.thermal.cruise_tendency.overcooling_tendency.detail",
            ja: "巡航時平均水温が 78.0°C 未満で推移（サーモ開弁保持等確認目安）",
            en: "Cruise coolant avg below 78.0°C (thermostat check reference)"
        ),
        Entry(key: "analysis.thermal.cruise_tendency.stable_band.badge", ja: "安定帯推移", en: "Stable Band"),
        Entry(
            key: "analysis.thermal.cruise_tendency.stable_band.detail",
            ja: "巡航時水温が 78.0〜100.0°C で安定推移しています",
            en: "Cruise coolant remains stable between 78.0 and 100.0°C"
        ),
        Entry(key: "analysis.thermal.cruise_tendency.elevated_temperature_tendency.badge", ja: "高温側推移", en: "Elevated temperature trend"),
        Entry(
            key: "analysis.thermal.cruise_tendency.elevated_temperature_tendency.detail",
            ja: "巡航時平均水温が 100.0°C 超で推移（冷却循環確認目安）",
            en: "Cruise coolant avg above 100.0°C (cooling circulation check reference)"
        ),
        Entry(key: "analysis.thermal.cruise_tendency.wide_fluctuation.badge", ja: "変動幅拡大", en: "Wide fluctuation"),
        Entry(
            key: "analysis.thermal.cruise_tendency.wide_fluctuation.detail",
            ja: "巡航時水温の標準偏差が大きく推移しています",
            en: "Elevated coolant temperature standard deviation observed"
        )
    ]
}
