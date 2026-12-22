import Foundation

/// WeatherKit 全 8 項目から単一・複数セッションの環境要約と湿り空気密度を安全に集計するポリシーです。
nonisolated public enum AnalysisEnvironmentAggregator {
    /// 乾燥空気の気体定数（J / (kg・K)）です。
    private static let dryAirGasConstant = 287.058
    /// 水蒸気の気体定数（J / (kg・K)）です。
    private static let waterVaporGasConstant = 461.495
    /// 絶対零度オフセット（K）です。
    private static let kelvinOffset = 273.15

    /// 1 件の `DrivingEnvironmentSnapshot` から GPS 座標を除去した単一セッション要約を生成します。
    ///
    /// 責務: WeatherKit 全 8 項目、風向投影、湿り空気密度、観測済み項目集合を安全に集約します。
    /// - Parameters:
    ///   - snapshot: 対象セッションの環境スナップショット。
    ///   - obdAmbientCelsius: セッションで得られた OBD-II 外気温（°C）代表値。
    /// - Returns: 座標を含まない環境要約値。
    public static func summarize(
        snapshot: DrivingEnvironmentSnapshot,
        obdAmbientCelsius: Double? = nil
    ) -> AnalysisEnvironmentSessionSummary {
        let samples = snapshot.samples
        let temperatures = samples.compactMap { $0.effectiveTemperature(obdAmbientCelsius: obdAmbientCelsius).celsius }
            .filter(\.isFinite)
        let humidities = finiteValues(samples.compactMap(\.humidityRatio))
        let pressures = finiteValues(samples.compactMap(\.pressureHectopascals))
        let precipitations = finiteValues(samples.compactMap(\.precipitationIntensityMillimetersPerHour))
        let windSpeeds = finiteValues(samples.compactMap(\.windSpeedMetersPerSecond))
        let windDirections = finiteValues(samples.compactMap(\.windDirectionDegrees))
        let headwinds = finiteValues(samples.compactMap { $0.windProjection?.headwindMetersPerSecond })
        let crosswinds = finiteValues(samples.compactMap { $0.windProjection?.crosswindMagnitudeMetersPerSecond })
        let conditionCodes = nonEmptyStrings(samples.compactMap(\.conditionCode))
        let symbolNames = nonEmptyStrings(samples.compactMap(\.symbolName))
        let densities = samples.compactMap {
            moistAirDensity(
                temperatureCelsius: $0.effectiveTemperature(obdAmbientCelsius: obdAmbientCelsius).celsius,
                humidityRatio: $0.humidityRatio,
                pressureHectopascals: $0.pressureHectopascals
            )
        }
        let maxPrecip = precipitations.max()
        let dominantCode = mostFrequentString(in: conditionCodes)
        let dominantSymbol = mostFrequentString(in: symbolNames)

        return AnalysisEnvironmentSessionSummary(
            averageTemperatureCelsius: mean(of: temperatures),
            averageHumidityRatio: mean(of: humidities),
            maxHumidityRatio: humidities.max(),
            averagePressureHectopascals: mean(of: pressures),
            maxPrecipitationIntensityMillimetersPerHour: maxPrecip,
            hasPrecipitation: (maxPrecip ?? 0) > 0,
            averageWindSpeedMetersPerSecond: mean(of: windSpeeds),
            maxWindSpeedMetersPerSecond: windSpeeds.max(),
            dominantWindDirectionDegrees: vectorMeanDegrees(windDirections),
            averageHeadwindMetersPerSecond: mean(of: headwinds),
            maxCrosswindMagnitudeMetersPerSecond: crosswinds.max(),
            dominantConditionCode: dominantCode,
            dominantSymbolName: dominantSymbol,
            airDensityKilogramsPerCubicMeter: mean(of: densities),
            observedMetrics: observedMetricSet(
                samples: samples,
                hasEffectiveTemperature: !temperatures.isEmpty
            ),
            sampleCount: samples.count
        )
    }

    /// 複数セッションの環境スナップショットへ共通天候フィルタを適用して横断集計します。
    ///
    /// 責務: フィルタ条件に一致するセッションのみを集約し、WeatherKit 全 8 項目と利用可能項目集合を返します。
    /// - Parameters:
    ///   - snapshots: セッション ID ごとの環境スナップショット辞書。
    ///   - obdAmbientBySessionID: セッション ID ごとの OBD 外気温（°C）代表値辞書。
    ///   - filter: 適用する共通天候フィルタ。
    /// - Returns: フィルタ済み環境集計結果。
    public static func aggregate(
        snapshots: [ConnectionSessionID: DrivingEnvironmentSnapshot],
        obdAmbientBySessionID: [ConnectionSessionID: Double] = [:],
        filter: AnalysisWeatherFilter = .all
    ) -> AnalysisEnvironmentAggregate {
        var matchedSummaries: [ConnectionSessionID: AnalysisEnvironmentSessionSummary] = [:]
        for (sessionID, snapshot) in snapshots {
            let summary = summarize(
                snapshot: snapshot,
                obdAmbientCelsius: obdAmbientBySessionID[sessionID]
            )
            if filter.matches(summary: summary) {
                matchedSummaries[sessionID] = summary
            }
        }
        return buildAggregate(
            filter: filter,
            totalSnapshotCount: snapshots.count,
            matchedSummaries: matchedSummaries
        )
    }

    /// 気温・相対湿度・気圧から湿り空気密度（kg/m^3）を算出します。
    ///
    /// 責務: Tetens 式で飽和水蒸気圧を求め、乾燥空気と水蒸気の理想気体混合則から空気密度を返します。
    /// - Parameters:
    ///   - temperatureCelsius: 外気温（°C）。
    ///   - humidityRatio: 相対湿度（0...1）。
    ///   - pressureHectopascals: 気圧（hPa）。
    /// - Returns: 湿り空気密度（kg/m^3）。入力欠損または非物理値時は `nil`。
    public static func moistAirDensity(
        temperatureCelsius: Double?,
        humidityRatio: Double?,
        pressureHectopascals: Double?
    ) -> Double? {
        guard let input = validatedMoistAirInputs(
            temperatureCelsius: temperatureCelsius,
            humidityRatio: humidityRatio,
            pressureHectopascals: pressureHectopascals
        ) else {
            return nil
        }
        let kelvin = input.temp + kelvinOffset
        guard kelvin > 0 else { return nil }
        let saturationVaporPressure = 6.1078 * pow(10.0, (7.5 * input.temp) / (input.temp + 237.3))
        let vaporPressure = input.humidity * saturationVaporPressure
        let dryPressure = max(0.0, input.pressure - vaporPressure)
        let dryDensity = (dryPressure * 100.0) / (dryAirGasConstant * kelvin)
        let vaporDensity = (vaporPressure * 100.0) / (waterVaporGasConstant * kelvin)
        let total = dryDensity + vaporDensity
        return total.isFinite ? total : nil
    }

    /// 湿り空気密度算出に必要な温度・湿度・気圧の有限値と物理定義域を検証します。
    ///
    /// 責務: 欠損・非有限値・非正気圧・Tetens 式発散域（`-100.0 °C` 以下または `100.0 °C` 以上）を除外します。
    private static func validatedMoistAirInputs(
        temperatureCelsius: Double?,
        humidityRatio: Double?,
        pressureHectopascals: Double?
    ) -> (temp: Double, humidity: Double, pressure: Double)? {
        guard let temp = temperatureCelsius,
              let humidity = humidityRatio,
              let pressure = pressureHectopascals else {
            return nil
        }
        guard [temp, humidity, pressure].allSatisfy(\.isFinite),
              pressure > 0,
              temp > -100.0,
              temp < 100.0 else {
            return nil
        }
        return (temp, min(max(humidity, 0.0), 1.0), pressure)
    }

    /// フィルタ済みセッション要約辞書から横断集計結果を組み立てます。
    ///
    /// 責務: 各気象項目の平均・最小・最大・最頻・単位ベクトル平均を算出します。
    private static func buildAggregate(
        filter: AnalysisWeatherFilter,
        totalSnapshotCount: Int,
        matchedSummaries: [ConnectionSessionID: AnalysisEnvironmentSessionSummary]
    ) -> AnalysisEnvironmentAggregate {
        let ordered = matchedSummaries.keys
            .sorted { $0.rawValue.uuidString < $1.rawValue.uuidString }
            .compactMap { matchedSummaries[$0] }
        let temps = ordered.compactMap(\.averageTemperatureCelsius)
        let avgHumidities = ordered.compactMap(\.averageHumidityRatio)
        let maxHumidities = ordered.compactMap(\.maxHumidityRatio)
        let pressures = ordered.compactMap(\.averagePressureHectopascals)
        let precips = ordered.compactMap(\.maxPrecipitationIntensityMillimetersPerHour)
        let avgWinds = ordered.compactMap(\.averageWindSpeedMetersPerSecond)
        let maxWinds = ordered.compactMap(\.maxWindSpeedMetersPerSecond)
        let windDirs = ordered.compactMap(\.dominantWindDirectionDegrees)
        let headwinds = ordered.compactMap(\.averageHeadwindMetersPerSecond)
        let crosswinds = ordered.compactMap(\.maxCrosswindMagnitudeMetersPerSecond)
        let codes = ordered.compactMap(\.dominantConditionCode)
        let symbols = ordered.compactMap(\.dominantSymbolName)
        let densities = ordered.compactMap(\.airDensityKilogramsPerCubicMeter)
        let available = ordered.reduce(into: Set<AnalysisWeatherMetricKind>()) { $0.formUnion($1.observedMetrics) }

        return AnalysisEnvironmentAggregate(
            appliedFilter: filter,
            totalSnapshotCount: totalSnapshotCount,
            matchedSessionCount: ordered.count,
            totalSampleCount: ordered.reduce(0) { $0 + $1.sampleCount },
            averageTemperatureCelsius: mean(of: temps),
            minimumTemperatureCelsius: temps.min(),
            maximumTemperatureCelsius: temps.max(),
            averageHumidityRatio: mean(of: avgHumidities),
            maximumHumidityRatio: maxHumidities.max(),
            averagePressureHectopascals: mean(of: pressures),
            minimumPressureHectopascals: pressures.min(),
            maximumPressureHectopascals: pressures.max(),
            maximumPrecipitationIntensityMillimetersPerHour: precips.max(),
            precipitationSessionCount: ordered.filter(\.hasPrecipitation).count,
            averageWindSpeedMetersPerSecond: mean(of: avgWinds),
            maximumWindSpeedMetersPerSecond: maxWinds.max(),
            dominantWindDirectionDegrees: vectorMeanDegrees(windDirs),
            averageHeadwindMetersPerSecond: mean(of: headwinds),
            maximumCrosswindMagnitudeMetersPerSecond: crosswinds.max(),
            dominantConditionCode: mostFrequentString(in: codes),
            dominantSymbolName: mostFrequentString(in: symbols),
            averageAirDensityKilogramsPerCubicMeter: mean(of: densities),
            availableWeatherMetrics: available,
            matchedSummariesBySessionID: matchedSummaries
        )
    }

    /// 観測済み WeatherKit 項目セットを判定します。
    ///
    /// 責務: 1 サンプルでも有効値が存在する気象項目を `Set<AnalysisWeatherMetricKind>` にまとめます。
    private static func observedMetricSet(
        samples: [DrivingEnvironmentSample],
        hasEffectiveTemperature: Bool
    ) -> Set<AnalysisWeatherMetricKind> {
        var result: Set<AnalysisWeatherMetricKind> = []
        if hasEffectiveTemperature || samples.contains(where: { $0.temperatureCelsius?.isFinite == true }) {
            result.insert(.temperatureCelsius)
        }
        if samples.contains(where: { $0.humidityRatio?.isFinite == true }) { result.insert(.humidityRatio) }
        if samples.contains(where: { $0.pressureHectopascals?.isFinite == true }) { result.insert(.pressureHectopascals) }
        if samples.contains(where: { $0.precipitationIntensityMillimetersPerHour?.isFinite == true }) {
            result.insert(.precipitationIntensityMillimetersPerHour)
        }
        if samples.contains(where: { $0.windSpeedMetersPerSecond?.isFinite == true }) {
            result.insert(.windSpeedMetersPerSecond)
        }
        if samples.contains(where: { $0.windDirectionDegrees?.isFinite == true }) {
            result.insert(.windDirectionDegrees)
        }
        if samples.contains(where: { !($0.conditionCode?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) }) {
            result.insert(.conditionCode)
        }
        if samples.contains(where: { !($0.symbolName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) }) {
            result.insert(.symbolName)
        }
        return result
    }

    /// 有限値のみを抽出します。
    ///
    /// 責務: NaN・無限大を計算対象から除外します。
    private static func finiteValues(_ values: [Double]) -> [Double] {
        values.filter(\.isFinite)
    }

    /// 空でない文字列配列を抽出します。
    ///
    /// 責務: 前後空白を除去して空文字列を除きます。
    private static func nonEmptyStrings(_ values: [String]) -> [String] {
        values.compactMap { raw in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
    }

    /// 数値配列の算術平均を返します。
    ///
    /// 責務: 空配列時は `nil`、非空時は有限値の平均を返します。
    private static func mean(of values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let average = values.reduce(0.0, +) / Double(values.count)
        return average.isFinite ? average : nil
    }

    /// 角度（度）配列の単位ベクトル平均（0..<360）を返します。
    ///
    /// 責務: 0° と 359° の境界跨ぎを正しく平均化し、ベクトル長が極小の場合は `nil` を返します。
    private static func vectorMeanDegrees(_ angles: [Double]) -> Double? {
        guard !angles.isEmpty else { return nil }
        var sumSin = 0.0
        var sumCos = 0.0
        for angle in angles {
            let radians = angle * (.pi / 180.0)
            sumSin += sin(radians)
            sumCos += cos(radians)
        }
        guard hypot(sumSin, sumCos) > 1e-6 else { return nil }
        var degrees = atan2(sumSin, sumCos) * (180.0 / .pi)
        if degrees < 0 {
            degrees += 360.0
        }
        return degrees >= 360.0 ? 0.0 : degrees
    }

    /// 文字列配列から最頻要素を決定論的に返します。
    ///
    /// 責務: 出現回数が最多の文字列を選び、同数の場合は辞書順最小を採用します。
    private static func mostFrequentString(in values: [String]) -> String? {
        guard !values.isEmpty else { return nil }
        var counts: [String: Int] = [:]
        for value in values {
            counts[value, default: 0] += 1
        }
        return counts.max { lhs, rhs in
            if lhs.value != rhs.value {
                return lhs.value < rhs.value
            }
            return lhs.key > rhs.key
        }?.key
    }
}
