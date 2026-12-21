import Foundation
import ZD8Domain

/// 走行環境サマリーと風向矢印を画面表示用（テキスト・ローカライズキー）へ整形する純粋型です。
///
/// iOS と macOS の解析画面で共有します。`String(localized:)` は使用せず、文言キーのみを返して View 側で解決します。
nonisolated struct RouteAnalysisEnvironmentFormatter: Sendable {
    /// 環境カードに表示する 1 指標分の整形済み項目です。
    nonisolated struct MetricItem: Identifiable, Equatable, Sendable {
        /// 一意な識別子です。
        let id: String
        /// 項目名のローカライズキーです。
        let titleKey: String
        /// 整形済みの数値と単位の文字列です。
        let valueText: String
        /// 併記するバッジのローカライズキーです。不要時は `nil` です。
        let badgeKey: String?
    }

    /// WeatherKit 天気コードから表示用ローカライズキーへの対応表です。
    private static let conditionKeyByCode: [String: String] = [
        "clear": "analysis.route.environment.condition.clear",
        "mostlyClear": "analysis.route.environment.condition.clear",
        "partlyCloudy": "analysis.route.environment.condition.partly_cloudy",
        "mostlyCloudy": "analysis.route.environment.condition.cloudy",
        "cloudy": "analysis.route.environment.condition.cloudy",
        "drizzle": "analysis.route.environment.condition.rain",
        "rain": "analysis.route.environment.condition.rain",
        "sunShowers": "analysis.route.environment.condition.rain",
        "heavyRain": "analysis.route.environment.condition.heavy_rain",
        "thunderstorms": "analysis.route.environment.condition.thunderstorm",
        "isolatedThunderstorms": "analysis.route.environment.condition.thunderstorm",
        "scatteredThunderstorms": "analysis.route.environment.condition.thunderstorm",
        "strongStorms": "analysis.route.environment.condition.thunderstorm",
        "snow": "analysis.route.environment.condition.snow",
        "heavySnow": "analysis.route.environment.condition.snow",
        "flurries": "analysis.route.environment.condition.snow",
        "sleet": "analysis.route.environment.condition.snow",
        "freezingRain": "analysis.route.environment.condition.snow",
        "freezingDrizzle": "analysis.route.environment.condition.snow",
        "wintryMix": "analysis.route.environment.condition.snow",
        "hail": "analysis.route.environment.condition.snow",
        "blizzard": "analysis.route.environment.condition.snow",
        "blowingSnow": "analysis.route.environment.condition.snow",
        "foggy": "analysis.route.environment.condition.fog",
        "haze": "analysis.route.environment.condition.fog",
        "smoky": "analysis.route.environment.condition.fog",
        "blowingDust": "analysis.route.environment.condition.fog",
        "windy": "analysis.route.environment.condition.windy",
        "breezy": "analysis.route.environment.condition.windy"
    ]

    /// 数値フォーマットに使用するロケールです。
    private let locale: Locale

    /// ロケールを指定してフォーマッタを生成します。
    ///
    /// 責務: 数値書式に使用するロケールを保持します。
    /// - Parameter locale: 数値フォーマット用のロケール。既定は `.autoupdatingCurrent`。
    init(locale: Locale = .autoupdatingCurrent) {
        self.locale = locale
    }

    /// 代表的な天気状態を表すローカライズキーを返します。
    ///
    /// 責務: WeatherKit 天気コードを対応キーへ写像し、未定義コード時は降水有無に応じた安全なキーを返します。
    /// - Parameter summary: 走行環境サマリー。
    /// - Returns: 天気状態を表すローカライズキー。
    func conditionTitleKey(for summary: RouteAnalysisEnvironmentSummary) -> String {
        if let code = summary.dominantConditionCode, let mapped = Self.conditionKeyByCode[code] {
            return mapped
        }
        if summary.hasRain {
            return "analysis.route.environment.condition.rain"
        }
        return "analysis.route.environment.condition.observed"
    }

    /// 有効外気温（OBD 優先合成済み）の表示文字列を返します。
    ///
    /// 責務: 有限な有効外気温が存在する場合のみ現在ロケールの `°C` 表記を返します。
    /// - Parameter summary: 走行環境サマリー。
    /// - Returns: 気温文字列（例: `"22.0 °C"`）、未取得時は `nil`。
    func temperatureText(for summary: RouteAnalysisEnvironmentSummary) -> String? {
        formattedMeasurement(summary.effectiveTemperatureCelsius, unit: "°C", maxFractionDigits: 1)
    }

    /// OBD 実測外気温バッジを表示すべきか判定します。
    ///
    /// 責務: 外気温ソースが `.obdAmbient` かつ有効気温値が存在する場合のみ `true` を返します。
    /// - Parameter summary: 走行環境サマリー。
    /// - Returns: OBD 実測バッジを表示する場合は `true`。
    func showsOBDTemperatureBadge(for summary: RouteAnalysisEnvironmentSummary) -> Bool {
        summary.temperatureSource == .obdAmbient && summary.effectiveTemperatureCelsius?.isFinite == true
    }

    /// OBD-II PID 0x46 の参考外気温文字列を返します。
    ///
    /// 責務: 気象データ利用不可時などに別枠表示する OBD 参考外気温を整形します。
    /// - Parameter summary: 走行環境サマリー。
    /// - Returns: 参考外気温文字列、未取得時は `nil`。
    func obdReferenceTemperatureText(for summary: RouteAnalysisEnvironmentSummary) -> String? {
        formattedMeasurement(summary.obdAmbientCelsius, unit: "°C", maxFractionDigits: 1)
    }

    /// 平均相対湿度の表示文字列を返します。
    ///
    /// 責務: 有効な湿度（%）を現在ロケールで `%` 表記へ変換します。
    /// - Parameter summary: 走行環境サマリー。
    /// - Returns: 湿度文字列（例: `"70%"`）、未取得時は `nil`。
    func humidityText(for summary: RouteAnalysisEnvironmentSummary) -> String? {
        guard let percent = summary.averageHumidityPercent else { return nil }
        return "\(percent.formatted(.number.locale(locale)))%"
    }

    /// 最大降水強度の表示文字列を返します。
    ///
    /// 責務: 有限な最大降水強度（mm/h）を整形して返します。
    /// - Parameter summary: 走行環境サマリー。
    /// - Returns: 降水強度文字列（例: `"2.4 mm/h"`）、未取得時は `nil`。
    func precipitationText(for summary: RouteAnalysisEnvironmentSummary) -> String? {
        formattedMeasurement(summary.maxPrecipitationMillimetersPerHour, unit: "mm/h", maxFractionDigits: 1)
    }

    /// 平均向かい風／追い風成分の見出しキーと数値文字列を返します。
    ///
    /// 責務: 負値（閾値以下）を追い風、それ以外を向かい風として分類し、絶対値で速度文字列を組み立てます。
    /// - Parameter summary: 走行環境サマリー。
    /// - Returns: ラベルキーと風速文字列の組、未取得時は `nil`。
    func headwindPresentation(for summary: RouteAnalysisEnvironmentSummary) -> (labelKey: String, valueText: String)? {
        guard let headwind = summary.averageHeadwindMetersPerSecond, headwind.isFinite else {
            return nil
        }
        let isTailwind = headwind <= -0.05
        let labelKey = isTailwind
            ? "analysis.route.environment.tailwind"
            : "analysis.route.environment.headwind"
        guard let valueText = formattedMeasurement(abs(headwind), unit: "m/s", maxFractionDigits: 1) else {
            return nil
        }
        return (labelKey, valueText)
    }

    /// 最大横風成分の表示文字列を返します。
    ///
    /// 責務: 有限な最大横風成分の大きさを `m/s` 表記へ整形します。
    /// - Parameter summary: 走行環境サマリー。
    /// - Returns: 横風文字列（例: `"3.5 m/s"`）、未取得時は `nil`。
    func crosswindText(for summary: RouteAnalysisEnvironmentSummary) -> String? {
        formattedMeasurement(summary.maxCrosswindMetersPerSecond.map(abs), unit: "m/s", maxFractionDigits: 1)
    }

    /// 最大風速の表示文字列を返します。
    ///
    /// 責務: 有限な最大風速を `m/s` 表記へ整形します。
    /// - Parameter summary: 走行環境サマリー。
    /// - Returns: 風速文字列（例: `"7.0 m/s"`）、未取得時は `nil`。
    func maxWindSpeedText(for summary: RouteAnalysisEnvironmentSummary) -> String? {
        formattedMeasurement(summary.maxWindSpeedMetersPerSecond, unit: "m/s", maxFractionDigits: 1)
    }

    /// サンプリング戦略に対応する説明ローカライズキーを返します。
    ///
    /// 責務: 5 km 刻み（最大 10 点）または均等 10 分割に対応するキーを返します。
    /// - Parameter strategy: 適用されたサンプリング戦略。
    /// - Returns: サンプリング方法を表すローカライズキー。
    func samplingMethodKey(for strategy: DrivingEnvironmentSamplingStrategy) -> String {
        switch strategy {
        case .everyFiveKilometers:
            "analysis.route.environment.sampling.every_five_km"
        case .tenEqualDivisions:
            "analysis.route.environment.sampling.ten_equal_divisions"
        }
    }

    /// 環境データ利用不可理由に対応する明示的ローカライズキーを返します。
    ///
    /// 責務: 設定 OFF・軌跡なし・未取得・通信失敗・DB 不可・セッション不在をそれぞれ区別し、晴れ・無風へ潰しません。
    /// - Parameter reason: 環境データ利用不可の理由。
    /// - Returns: 理由を明示するローカライズキー。
    func unavailableReasonKey(for reason: SessionEnvironmentUnavailableReason) -> String {
        switch reason {
        case .disabledBySettings:
            "analysis.route.environment.unavailable.disabled_by_settings"
        case .noLocationTrack:
            "analysis.route.environment.unavailable.no_location_track"
        case .notFetchedYet:
            "analysis.route.environment.unavailable.not_fetched_yet"
        case .offlineOrFailed:
            "analysis.route.environment.unavailable.offline_or_failed"
        case .storageUnavailable:
            "analysis.route.environment.unavailable.storage_unavailable"
        case .sessionNotFound:
            "analysis.route.environment.unavailable.session_not_found"
        }
    }

    /// 利用不可理由に応じて表示すべき再取得ボタンのローカライズキーを返します。
    ///
    /// 責務: 再取得に意味がある理由（未取得・通信失敗）にのみ操作ボタンキーを返し、その他は `nil` を返します。
    /// - Parameter reason: 環境データ利用不可の理由。
    /// - Returns: 再取得ボタンのローカライズキー、操作不可時は `nil`。
    func retryButtonTitleKey(for reason: SessionEnvironmentUnavailableReason) -> String? {
        switch reason {
        case .notFetchedYet:
            "analysis.route.environment.action.fetch"
        case .offlineOrFailed:
            "analysis.route.environment.action.retry"
        case .disabledBySettings, .noLocationTrack, .storageUnavailable, .sessionNotFound:
            nil
        }
    }

    /// 風向矢印 1 点の風速ラベルを現在ロケールで整形します。
    ///
    /// 責務: 有限な風速（m/s）を小数第 1 位まで整形し、非有限値時は空文字を返します。
    /// - Parameter speedMetersPerSecond: 風速（m/s）。
    /// - Returns: 整形済み風速文字列（例: `"6.2 m/s"`）、非有限時は空文字。
    func windSpeedLabel(for speedMetersPerSecond: Double) -> String {
        formattedMeasurement(speedMetersPerSecond, unit: "m/s", maxFractionDigits: 1) ?? ""
    }

    /// 風向矢印 1 点の主成分に対応する VoiceOver 向け要約ローカライズキーを返します。
    ///
    /// 責務: 進行方位に対する向かい風・追い風・横風成分を比較し、主成分に応じた文言キーを返します（無風時は `nil`）。
    /// - Parameter arrow: 走行環境レイヤーの風向矢印。
    /// - Returns: 主成分に対応するローカライズキー、成分不足または無風時は `nil`。
    func windArrowDirectionSummaryKey(for arrow: RouteAnalysisWindArrow) -> String? {
        let headwind = arrow.headwindMetersPerSecond.flatMap { $0.isFinite ? $0 : nil }
        let crosswind = arrow.crosswindMetersPerSecond.flatMap { $0.isFinite ? $0 : nil }
        let headwindMagnitude = headwind.map(abs) ?? 0
        let crosswindMagnitude = crosswind.map(abs) ?? 0
        guard headwindMagnitude >= 0.05 || crosswindMagnitude >= 0.05 else {
            return nil
        }
        if crosswindMagnitude > headwindMagnitude {
            return "analysis.route.environment.crosswind"
        }
        guard let headwind else { return nil }
        return headwind <= -0.05
            ? "analysis.route.environment.tailwind"
            : "analysis.route.environment.headwind"
    }

    /// 利用可能サマリーから画面表示用の指標一覧を組み立てます。
    ///
    /// 責務: 気温（OBD バッジ付き）・降水・湿度・向かい風/追い風・横風・最大風速のうち有効な項目を表示順で返します。
    /// - Parameter summary: 走行環境サマリー。
    /// - Returns: 表示対象の指標項目配列。
    func metricItems(for summary: RouteAnalysisEnvironmentSummary) -> [MetricItem] {
        var items: [MetricItem] = []
        if let tempText = temperatureText(for: summary) {
            let badge = showsOBDTemperatureBadge(for: summary)
                ? "analysis.route.environment.badge.obd_ambient"
                : nil
            items.append(MetricItem(id: "temperature", titleKey: "analysis.route.environment.temperature", valueText: tempText, badgeKey: badge))
        }
        if let rainText = precipitationText(for: summary) {
            items.append(MetricItem(id: "precipitation", titleKey: "analysis.route.environment.precipitation", valueText: rainText, badgeKey: nil))
        }
        if let humidity = humidityText(for: summary) {
            items.append(MetricItem(id: "humidity", titleKey: "analysis.route.environment.humidity", valueText: humidity, badgeKey: nil))
        }
        if let headwind = headwindPresentation(for: summary) {
            items.append(MetricItem(id: "headwind", titleKey: headwind.labelKey, valueText: headwind.valueText, badgeKey: nil))
        }
        if let crosswind = crosswindText(for: summary) {
            items.append(MetricItem(id: "crosswind", titleKey: "analysis.route.environment.crosswind", valueText: crosswind, badgeKey: nil))
        }
        if let maxWind = maxWindSpeedText(for: summary) {
            items.append(MetricItem(id: "max_wind", titleKey: "analysis.route.environment.max_wind_speed", valueText: maxWind, badgeKey: nil))
        }
        return items
    }

    /// 有限な数値と単位を現在ロケールで整形します。
    ///
    /// 責務: 非有限値や `nil` を除外し、小数最大桁数に従った数値と単位の文字列を返します。
    /// - Parameters:
    ///   - value: 対象の数値。
    ///   - unit: 単位記号。
    ///   - maxFractionDigits: 小数点以下の最大桁数。
    /// - Returns: 整形済み文字列、非有限・`nil` 時は `nil`。
    private func formattedMeasurement(
        _ value: Double?,
        unit: String,
        maxFractionDigits: Int
    ) -> String? {
        guard let value, value.isFinite else { return nil }
        let number = value.formatted(.number.precision(.fractionLength(0...maxFractionDigits)).locale(locale))
        return "\(number) \(unit)"
    }
}
