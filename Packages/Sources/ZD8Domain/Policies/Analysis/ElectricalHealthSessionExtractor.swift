import Foundation

/// セッション単位の電装・ヘルスサンプルから電圧 3 ラインおよび検証済み数値を抽出するヘルパーです。
nonisolated enum ElectricalHealthSessionExtractor {
    /// 1 セッション分の抽出結果です。
    struct SessionExtraction {
        let trend: ElectricalHealthAnalysisResult.SessionVoltageTrend
        let validVoltages: [(observedAt: Date, voltage: Double)]
        let drivingVoltages: [Double]
    }

    /// 抽出に使用するしきい値パラメータです。
    struct Parameters {
        let startupWindowSeconds: TimeInterval
        let crankingWindowSeconds: TimeInterval
        let crankingMaxRPM: Double
        let idleMaxRPM: Double
        let idleMaxSpeedKilometersPerHour: Double
        let warmedCoolantThresholdCelsius: Double
        let drivingMinRPM: Double
        let drivingMinSpeedKilometersPerHour: Double
    }

    /// 有効電圧とみなす下限（V）です。
    private static let minimumValidVoltageVolts: Double = 0.0
    /// 有効電圧とみなす上限（V）です。
    private static let maximumValidVoltageVolts: Double = 30.0

    /// 1 セッション分の時系列サンプルから電圧 3 ラインと外気温情報を抽出します。
    ///
    /// 責務: 始動最低電圧・アイドリング平均電圧・走行充電電圧・外気温帯を 1 セッション分算出します。
    static func extract(
        session: ElectricalHealthSessionInput,
        parameters: Parameters
    ) -> SessionExtraction {
        let sortedSamples = session.samples.sorted { $0.observedAt < $1.observedAt }
        let voltageSamples = sortedSamples.compactMap { sample -> (sample: ElectricalHealthSample, voltage: Double)? in
            guard let voltage = validVoltage(sample.controlModuleVoltageVolts) else { return nil }
            return (sample, voltage)
        }
        let starting = extractStartingVoltage(from: voltageSamples, parameters: parameters)
        let idleAverage = extractIdleVoltage(from: voltageSamples, parameters: parameters)
        let drivingVoltages = extractDrivingVoltages(from: voltageSamples, parameters: parameters)
        let ambientTemp = resolveAmbientTemperature(for: session, samples: sortedSamples)
        let band = ElectricalAmbientTemperatureBand.band(for: ambientTemp)
        let trend = ElectricalHealthAnalysisResult.SessionVoltageTrend(
            sessionID: session.sessionID,
            startedAt: session.startedAt,
            ambientTemperatureCelsius: ambientTemp,
            temperatureBand: band,
            startingMinimumVoltageVolts: starting.minimum,
            usedCrankingRPMWindow: starting.usedCranking,
            idleAverageVoltageVolts: idleAverage,
            drivingAverageVoltageVolts: mean(of: drivingVoltages),
            drivingMaximumVoltageVolts: drivingVoltages.max(),
            validVoltageSampleCount: voltageSamples.count
        )
        return SessionExtraction(
            trend: trend,
            validVoltages: voltageSamples.map { ($0.sample.observedAt, $0.voltage) },
            drivingVoltages: drivingVoltages
        )
    }

    /// 始動・クランキング相当の最低電圧を抽出します。
    ///
    /// 責務: 開始60秒内の低回転域（クランキング）を優先し、不在時は開始ウィンドウ内の最小電圧を返します。
    private static func extractStartingVoltage(
        from voltageSamples: [(sample: ElectricalHealthSample, voltage: Double)],
        parameters: Parameters
    ) -> (minimum: Double?, usedCranking: Bool) {
        guard let firstTime = voltageSamples.first?.sample.observedAt else {
            return (nil, false)
        }
        let crankingCandidates = voltageSamples.filter { entry in
            let elapsed = entry.sample.observedAt.timeIntervalSince(firstTime)
            guard elapsed <= parameters.crankingWindowSeconds else { return false }
            guard let rpm = validRange(entry.sample.engineSpeedRPM, min: 0.0, max: 20_000.0) else { return false }
            return rpm < parameters.crankingMaxRPM
        }
        if let minCrank = crankingCandidates.map(\.voltage).min() {
            return (minCrank, true)
        }
        let windowCandidates = voltageSamples.filter { entry in
            entry.sample.observedAt.timeIntervalSince(firstTime) <= parameters.startupWindowSeconds
        }
        return (windowCandidates.map(\.voltage).min(), false)
    }

    /// アイドリング時の平均電圧を抽出します。
    ///
    /// 責務: 暖気後の低回転・停車区間を優先し、該当がなければ全温度帯の低回転・停車区間の平均電圧を返します。
    private static func extractIdleVoltage(
        from voltageSamples: [(sample: ElectricalHealthSample, voltage: Double)],
        parameters: Parameters
    ) -> Double? {
        let idleCandidates = voltageSamples.filter { entry in
            guard let rpm = validRange(entry.sample.engineSpeedRPM, min: 0.0, max: 20_000.0),
                  rpm > 0,
                  rpm <= parameters.idleMaxRPM else {
                return false
            }
            if let speed = validRange(entry.sample.vehicleSpeedKilometersPerHour, min: 0.0, max: 400.0),
               speed > parameters.idleMaxSpeedKilometersPerHour {
                return false
            }
            return true
        }
        let warmedCandidates = idleCandidates.filter { entry in
            guard let coolant = validRange(entry.sample.coolantTemperatureCelsius, min: -60.0, max: 200.0) else {
                return false
            }
            return coolant >= parameters.warmedCoolantThresholdCelsius
        }
        let targetVoltages = (warmedCandidates.isEmpty ? idleCandidates : warmedCandidates).map(\.voltage)
        return mean(of: targetVoltages)
    }

    /// 走行・充電域の電圧列を抽出します。
    ///
    /// 責務: 走行回転数以上または車速しきい値以上のサンプルから電圧配列を取り出します。
    private static func extractDrivingVoltages(
        from voltageSamples: [(sample: ElectricalHealthSample, voltage: Double)],
        parameters: Parameters
    ) -> [Double] {
        voltageSamples.compactMap { entry in
            let rpmMatch = validRange(entry.sample.engineSpeedRPM, min: 0.0, max: 20_000.0)
                .map { $0 >= parameters.drivingMinRPM } ?? false
            let speedMatch = validRange(entry.sample.vehicleSpeedKilometersPerHour, min: 0.0, max: 400.0)
                .map { $0 >= parameters.drivingMinSpeedKilometersPerHour } ?? false
            return (rpmMatch || speedMatch) ? entry.voltage : nil
        }
    }

    /// セッションの有効外気温（°C）を解決します。
    ///
    /// 責務: 環境要約の外気温を優先し、欠損時はサンプル内の OBD 外気温（`01/46`）平均へフォールバックします。
    private static func resolveAmbientTemperature(
        for session: ElectricalHealthSessionInput,
        samples: [ElectricalHealthSample]
    ) -> Double? {
        if let summaryTemp = session.environmentSummary?.averageTemperatureCelsius, summaryTemp.isFinite {
            return summaryTemp
        }
        let obdTemps = samples.compactMap { validRange($0.ambientTemperatureCelsius, min: -60.0, max: 200.0) }
        return mean(of: obdTemps)
    }

    /// 有限かつ 0〜30V 範囲の ECU 電圧を検証して返します。
    ///
    /// 責務: 非有限値・負値・0V以下・範囲外高値を除外します。
    private static func validVoltage(_ value: Double?) -> Double? {
        guard let value,
              value.isFinite,
              value > minimumValidVoltageVolts,
              value <= maximumValidVoltageVolts else {
            return nil
        }
        return value
    }

    /// 指定閉区間内の有限値かを検証します。
    ///
    /// 責務: 非有限値および物理的に範囲外の観測値を除外します。
    static func validRange(_ value: Double?, min lower: Double, max upper: Double) -> Double? {
        guard let value, value.isFinite, (lower...upper).contains(value) else {
            return nil
        }
        return value
    }

    /// 数値配列の算術平均を返します。
    ///
    /// 責務: 空配列を `nil` とし、1 件以上の要素から平均値を算出します。
    static func mean(of values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        return values.reduce(0.0, +) / Double(values.count)
    }
}
