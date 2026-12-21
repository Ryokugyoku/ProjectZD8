import Foundation
import ZD8Domain

/// 走行解析画面の環境カードに表示する走行環境サマリー（天候・気温・風・取得状態）です。
///
/// OBD-II 外気温（Service 0x01 / PID 0x46）が有効な場合は WeatherKit 気温より優先して合成します。
/// ただし環境データ自体が `.unavailable` の場合は気象データありへ偽装せず、OBD 外気温は参考値として別途保持します。
nonisolated struct RouteAnalysisEnvironmentSummary: Equatable, Sendable {
    /// 環境データの取得・利用状態を表します。
    nonisolated enum Phase: Equatable, Sendable {
        /// 保存済みデータの読込または再取得を実行中。
        case loading
        /// 環境スナップショットが利用可能。
        case available
        /// 環境データが利用できない（理由付き）。
        case unavailable(SessionEnvironmentUnavailableReason)
    }

    /// Apple Weather 法的帰属表示ページの URL 文字列です。
    static let defaultAttributionLegalURLString = "https://weatherkit.apple.com/legal-attribution.html"

    /// 取得・利用状態。
    let phase: Phase
    /// 適用されたサンプリング戦略（未取得時は `nil`）。
    let samplingStrategy: DrivingEnvironmentSamplingStrategy?
    /// 取得した気象サンプル件数。
    let sampleCount: Int
    /// 有効外気温（°C、利用可能時に OBD 優先で合成）。
    let effectiveTemperatureCelsius: Double?
    /// 採用された外気温の情報源。
    let temperatureSource: DrivingEnvironmentTemperatureSource
    /// 車両 OBD-II PID 0x46 外気温の平均参考値（°C）。
    let obdAmbientCelsius: Double?
    /// 平均相対湿度（%、0〜100）。
    let averageHumidityPercent: Int?
    /// 最大降水強度（mm/h）。
    let maxPrecipitationMillimetersPerHour: Double?
    /// セッション内で降雨が観測されたか（最大降水強度 > 0）。
    let hasRain: Bool
    /// 平均向かい風成分（m/s、正=向かい風・負=追い風）。
    let averageHeadwindMetersPerSecond: Double?
    /// 最大横風成分の大きさ（m/s）。
    let maxCrosswindMetersPerSecond: Double?
    /// 最大風速（m/s）。
    let maxWindSpeedMetersPerSecond: Double?
    /// 支配的な天気状態コード。
    let dominantConditionCode: String?
    /// 支配的な天気の SF Symbols 名。
    let dominantSymbolName: String?
    /// Apple Weather 法的帰属表示 URL 文字列。
    let attributionLegalURLString: String

    /// 読込中サマリーを生成します。
    ///
    /// 責務: 環境取得中の状態と、既に届いている OBD-II 外気温参考値を保持したサマリーを返します。
    /// - Parameter obdSamples: セッションの OBD 時系列サンプル。
    /// - Returns: `.loading` 状態の環境サマリー。
    static func loading(obdSamples: [SessionLogAnalysisState.TimelineSample]? = nil) -> RouteAnalysisEnvironmentSummary {
        emptySummary(phase: .loading, obdAmbientCelsius: extractOBDAmbientCelsius(from: obdSamples))
    }

    /// 取得結果と OBD-II 時系列サンプルから環境サマリーを構築します。
    ///
    /// 責務: `.available` 時は OBD `0x46` 外気温を優先合成して気象指標を集計し、`.unavailable` 時は参考値のみ分離保持します。
    /// - Parameters:
    ///   - result: 走行環境ポートから得た取得結果。
    ///   - obdSamples: セッションの OBD 時系列サンプル。
    /// - Returns: 画面表示用の環境サマリー。
    static func build(
        result: SessionEnvironmentWeatherResult,
        obdSamples: [SessionLogAnalysisState.TimelineSample]?
    ) -> RouteAnalysisEnvironmentSummary {
        let obdAmbient = extractOBDAmbientCelsius(from: obdSamples)
        switch result {
        case .unavailable(let reason):
            return emptySummary(phase: .unavailable(reason), obdAmbientCelsius: obdAmbient)
        case .available(let snapshot):
            return buildAvailableSummary(from: snapshot, obdAmbientCelsius: obdAmbient)
        }
    }

    /// 時系列サンプルから OBD-II 外気温（Service 0x01 / PID 0x46）の平均値を抽出します。
    ///
    /// 責務: 有限数値の PID 0x46 サンプルだけを抽出して平均し、存在しない場合は `nil` を返します。
    /// - Parameter obdSamples: セッションの OBD 時系列サンプル。
    /// - Returns: 有効な OBD 外気温平均（°C）、または `nil`。
    static func extractOBDAmbientCelsius(from obdSamples: [SessionLogAnalysisState.TimelineSample]?) -> Double? {
        guard let obdSamples else { return nil }
        let values = obdSamples.compactMap { sample -> Double? in
            guard sample.service == 0x01, sample.pid == 0x46, let value = sample.value, value.isFinite else {
                return nil
            }
            return value
        }
        return average(of: values)
    }

    /// 利用可能スナップショットから各気象集計値と外気温ソースを組み立てます。
    ///
    /// 責務: `DrivingEnvironmentSample.effectiveTemperature(obdAmbientCelsius:)` を使って外気温を優先合成し、湿度・降水・風・天気代表値を集計します。
    /// - Parameters:
    ///   - snapshot: 取得済み環境スナップショット。
    ///   - obdAmbientCelsius: OBD-II PID 0x46 の外気温（°C）。
    /// - Returns: `.available` 状態の環境サマリー。
    private static func buildAvailableSummary(
        from snapshot: DrivingEnvironmentSnapshot,
        obdAmbientCelsius: Double?
    ) -> RouteAnalysisEnvironmentSummary {
        let samples = snapshot.samples
        let resolvedTemp = resolveTemperature(samples: samples, obdAmbientCelsius: obdAmbientCelsius)
        let maxPrecipitation = samples.compactMap(\.precipitationIntensityMillimetersPerHour).filter(\.isFinite).max()
        let dominantWeather = resolveDominantWeather(in: samples)
        let humidityRatioAvg = average(of: samples.compactMap(\.humidityRatio).filter(\.isFinite))
        return RouteAnalysisEnvironmentSummary(
            phase: .available,
            samplingStrategy: snapshot.samplingStrategy,
            sampleCount: samples.count,
            effectiveTemperatureCelsius: resolvedTemp.celsius,
            temperatureSource: resolvedTemp.source,
            obdAmbientCelsius: obdAmbientCelsius,
            averageHumidityPercent: humidityRatioAvg.map { min(max(Int(($0 * 100.0).rounded()), 0), 100) },
            maxPrecipitationMillimetersPerHour: maxPrecipitation,
            hasRain: (maxPrecipitation ?? 0) > 0,
            averageHeadwindMetersPerSecond: average(of: samples.compactMap { $0.windProjection?.headwindMetersPerSecond }.filter(\.isFinite)),
            maxCrosswindMetersPerSecond: samples.compactMap { $0.windProjection?.crosswindMagnitudeMetersPerSecond }.filter(\.isFinite).max(),
            maxWindSpeedMetersPerSecond: samples.compactMap(\.windSpeedMetersPerSecond).filter(\.isFinite).max(),
            dominantConditionCode: dominantWeather.conditionCode,
            dominantSymbolName: dominantWeather.symbolName,
            attributionLegalURLString: defaultAttributionLegalURLString
        )
    }

    /// 環境データなし（読込中・利用不可）の空サマリーを生成します。
    ///
    /// 責務: 気象数値を持たない状態で、フェーズと参考値 OBD 外気温・出典 URL だけを保持します。
    /// - Parameters:
    ///   - phase: `.loading` または `.unavailable(reason)`。
    ///   - obdAmbientCelsius: 参考値としての OBD-II 外気温（°C）。
    /// - Returns: 非利用状態の環境サマリー。
    private static func emptySummary(
        phase: Phase,
        obdAmbientCelsius: Double?
    ) -> RouteAnalysisEnvironmentSummary {
        RouteAnalysisEnvironmentSummary(
            phase: phase,
            samplingStrategy: nil,
            sampleCount: 0,
            effectiveTemperatureCelsius: nil,
            temperatureSource: .unavailable,
            obdAmbientCelsius: obdAmbientCelsius,
            averageHumidityPercent: nil,
            maxPrecipitationMillimetersPerHour: nil,
            hasRain: false,
            averageHeadwindMetersPerSecond: nil,
            maxCrosswindMetersPerSecond: nil,
            maxWindSpeedMetersPerSecond: nil,
            dominantConditionCode: nil,
            dominantSymbolName: nil,
            attributionLegalURLString: defaultAttributionLegalURLString
        )
    }

    /// サンプル列と OBD 外気温から有効外気温と情報源を決定します。
    ///
    /// 責務: 各サンプルの `effectiveTemperature(obdAmbientCelsius:)` を介して `.obdAmbient` 優先または `.weatherKit` 平均を返します。
    /// - Parameters:
    ///   - samples: 環境サンプル列。
    ///   - obdAmbientCelsius: OBD-II 外気温（°C）。
    /// - Returns: 有効外気温（°C）と情報源の組。
    private static func resolveTemperature(
        samples: [DrivingEnvironmentSample],
        obdAmbientCelsius: Double?
    ) -> (celsius: Double?, source: DrivingEnvironmentTemperatureSource) {
        let resolvedPairs = samples.map { $0.effectiveTemperature(obdAmbientCelsius: obdAmbientCelsius) }
        if let obdPair = resolvedPairs.first(where: { $0.source == .obdAmbient }), let obdValue = obdPair.celsius {
            return (obdValue, .obdAmbient)
        }
        let weatherKitValues = resolvedPairs.compactMap { pair -> Double? in
            guard pair.source == .weatherKit else { return nil }
            return pair.celsius
        }
        if let avgWeatherKit = average(of: weatherKitValues) {
            return (avgWeatherKit, .weatherKit)
        }
        return (nil, .unavailable)
    }

    /// サンプル列から最頻出の天気状態コードとシンボル名を選出します。
    ///
    /// 責務: 同一天気コードの出現回数を集計し、最多の代表天気（同数は先着優先）を返します。
    /// - Parameter samples: 環境サンプル列。
    /// - Returns: 代表天気の `(conditionCode, symbolName)`。
    private static func resolveDominantWeather(
        in samples: [DrivingEnvironmentSample]
    ) -> (conditionCode: String?, symbolName: String?) {
        var counts: [String: Int] = [:]
        var firstSymbolByCode: [String: String] = [:]
        var order: [String] = []
        for sample in samples {
            guard let code = sample.conditionCode, !code.isEmpty else { continue }
            if counts[code] == nil {
                order.append(code)
            }
            counts[code, default: 0] += 1
            if firstSymbolByCode[code] == nil, let symbol = sample.symbolName, !symbol.isEmpty {
                firstSymbolByCode[code] = symbol
            }
        }
        let dominantCode = order.max { lhs, rhs in
            (counts[lhs] ?? 0) < (counts[rhs] ?? 0)
        }
        if let dominantCode {
            return (dominantCode, firstSymbolByCode[dominantCode])
        }
        let fallbackSymbol = samples.compactMap(\.symbolName).first { !$0.isEmpty }
        return (nil, fallbackSymbol)
    }

    /// 有限数値配列の算術平均を返します。
    ///
    /// 責務: 空配列の場合は `nil`、1 件以上なら合計を件数で割った平均値を返します。
    /// - Parameter values: 有限数値の配列。
    /// - Returns: 算術平均値、または `nil`。
    private static func average(of values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }
}
