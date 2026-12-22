import Foundation

/// シビアコンディション定量分解・理論燃費気象/勾配ウォーターフォール・運転スタイル集計を行うポリシーです。
nonisolated public struct DrivingBehaviorAnalysisPolicy: Sendable {
    private static let strongWindThresholdMps: Double = 8.0
    private static let speedRequest = OBDPIDRequest(service: 0x01, pid: 0x0D)
    private static let rpmRequest = OBDPIDRequest(service: 0x01, pid: 0x0C)
    private static let loadRequest = OBDPIDRequest(service: 0x01, pid: 0x04)

    /// ポリシーを初期化します。
    ///
    /// 責務: 決定論的な走行・ドライビング解析ポリシーを生成します。
    public init() {}

    /// 複数セッションのテレメトリ・GPS 標高・気象要約から走行解析を実行します。
    ///
    /// 責務: シビアコンディション 5 観点・MAF×λ 理論燃費ウォーターフォール・運転スタイルプロファイルを算出します。
    /// - Parameters:
    ///   - sessions: 解析対象セッション群。
    ///   - configuration: しきい値および車両物理パラメータ設定（既定は `.default`）。
    /// - Returns: 走行・ドライビング解析の統合結果。
    public func analyze(
        sessions: [DrivingBehaviorSessionInput],
        configuration: DrivingBehaviorAnalysisConfiguration = .default
    ) -> DrivingBehaviorAnalysisResult {
        let sortedSessions = sessions.sorted { lhs, rhs in
            lhs.startedAt != rhs.startedAt
                ? lhs.startedAt < rhs.startedAt
                : (lhs.sessionID?.rawValue.uuidString ?? "") < (rhs.sessionID?.rawValue.uuidString ?? "")
        }
        let elevationSummaries = sortedSessions.map { session in
            DrivingBehaviorElevationAnalyzer.analyze(
                samples: session.elevationSpeedSamples,
                steepUphillGradePercent: configuration.steepUphillGradePercent,
                lowSpeedThresholdKmh: configuration.lowSpeedThresholdKilometersPerHour
            )
        }
        let styleAggregate = DrivingBehaviorStyleAnalyzer.analyze(
            sessions: sortedSessions,
            configuration: configuration
        )
        let sessionDistances = zip(sortedSessions, elevationSummaries).map { session, elevation in
            resolveSessionDistanceKilometers(session: session, elevation: elevation)
        }
        let totalDistanceKm = sessionDistances.reduce(0, +)
        let totalDurationSec = max(
            styleAggregate.totalDurationSeconds,
            styleAggregate.speedMeasuredDurationSeconds
        )
        let severeBreakdown = buildSevereConditionBreakdown(
            sessions: sortedSessions,
            sessionDistances: sessionDistances,
            elevationSummaries: elevationSummaries,
            styleAggregate: styleAggregate,
            configuration: configuration
        )
        let waterfall = DrivingBehaviorFuelWaterfallCalculator.calculate(
            sessions: sortedSessions,
            elevationSummaries: elevationSummaries,
            configuration: configuration
        )
        let drivingStyle = DrivingBehaviorStyleAnalyzer.buildProfile(
            from: styleAggregate,
            totalDistanceKilometers: totalDistanceKm,
            configuration: configuration
        )
        return DrivingBehaviorAnalysisResult(
            sessionCount: sortedSessions.count,
            totalDistanceKilometers: totalDistanceKm,
            totalDurationSeconds: totalDurationSec,
            severeConditionBreakdown: severeBreakdown,
            fuelEconomyWaterfall: waterfall,
            drivingStyle: drivingStyle
        )
    }

    /// 5 観点のシビアコンディション定量分解結果を構築します。
    ///
    /// 責務: 短距離・低速渋滞・高回転高負荷・登坂山岳・悪天候極端気温の各比率と算出根拠をまとめます。
    private func buildSevereConditionBreakdown(
        sessions: [DrivingBehaviorSessionInput],
        sessionDistances: [Double],
        elevationSummaries: [DrivingBehaviorElevationAnalyzer.SessionElevationSummary],
        styleAggregate: DrivingBehaviorStyleAnalyzer.TelemetryStyleAggregate,
        configuration: DrivingBehaviorAnalysisConfiguration
    ) -> SevereConditionBreakdown {
        let distanceStats = evaluateShortTripStats(
            distances: sessionDistances,
            thresholdKm: configuration.shortTripThresholdKilometers
        )
        let lowSpeedStats = evaluateLowSpeedStats(
            styleAggregate: styleAggregate,
            elevationSummaries: elevationSummaries
        )
        let highRPMRatio = styleAggregate.rpmMeasuredDurationSeconds > 0
            ? styleAggregate.highRPMDurationSeconds / styleAggregate.rpmMeasuredDurationSeconds
            : nil
        let highLoadRatio = styleAggregate.loadMeasuredDurationSeconds > 0
            ? styleAggregate.highLoadDurationSeconds / styleAggregate.loadMeasuredDurationSeconds
            : nil
        let highRPMOrLoadRatio = styleAggregate.highRPMOrLoadMeasuredDurationSeconds > 0
            ? styleAggregate.highRPMOrLoadDurationSeconds / styleAggregate.highRPMOrLoadMeasuredDurationSeconds
            : nil
        let uphillStats = evaluateUphillStats(elevationSummaries: elevationSummaries)
        let weatherStats = evaluateWeatherStats(sessions: sessions, configuration: configuration)

        let availableRatios = [
            distanceStats.ratio,
            lowSpeedStats.ratio,
            highRPMOrLoadRatio,
            uphillStats.ratio,
            weatherStats.ratio
        ].compactMap { $0 }
        let compositeRatio = availableRatios.isEmpty
            ? nil
            : availableRatios.reduce(0, +) / Double(availableRatios.count)

        let evidence = makeSevereConditionEvidence(
            configuration: configuration,
            styleAggregate: styleAggregate,
            hasElevation: uphillStats.ratio != nil,
            hasWeather: weatherStats.ratio != nil,
            sessionCount: sessions.count
        )
        return SevereConditionBreakdown(
            shortTripRatio: distanceStats.ratio,
            shortTripCount: distanceStats.shortCount,
            eligibleDistanceSessionCount: distanceStats.eligibleCount,
            lowSpeedRatio: lowSpeedStats.ratio,
            lowSpeedDurationSeconds: lowSpeedStats.durationSeconds,
            highRPMOrLoadRatio: highRPMOrLoadRatio,
            highRPMRatio: highRPMRatio,
            highLoadRatio: highLoadRatio,
            uphillMountainRatio: uphillStats.ratio,
            totalElevationGainMeters: uphillStats.totalGainMeters,
            adverseWeatherOrExtremeTempRatio: weatherStats.ratio,
            adverseWeatherSessionCount: weatherStats.adverseCount,
            extremeTemperatureSessionCount: weatherStats.extremeTempCount,
            eligibleWeatherSessionCount: weatherStats.eligibleCount,
            compositeSevereConditionRatio: compositeRatio,
            evidence: evidence
        )
    }

    /// 短距離走行セッションの件数・比率を集計します。
    ///
    /// 責務: 距離が 0 を超えるセッションのうち短距離しきい値未満の割合を算出します。
    private func evaluateShortTripStats(
        distances: [Double],
        thresholdKm: Double
    ) -> (ratio: Double?, shortCount: Int, eligibleCount: Int) {
        let eligible = distances.filter { $0 > 0.01 }
        guard !eligible.isEmpty else { return (nil, 0, 0) }
        let shortCount = eligible.filter { $0 < thresholdKm }.count
        return (Double(shortCount) / Double(eligible.count), shortCount, eligible.count)
    }

    /// OBD 車速またはフォールバック GPS 速度から低速・渋滞滞在比率を算出します。
    ///
    /// 責務: OBD 車速を優先し、不在時は GPS 対地速度で低速時間比率を補完します。
    private func evaluateLowSpeedStats(
        styleAggregate: DrivingBehaviorStyleAnalyzer.TelemetryStyleAggregate,
        elevationSummaries: [DrivingBehaviorElevationAnalyzer.SessionElevationSummary]
    ) -> (ratio: Double?, durationSeconds: Double) {
        if styleAggregate.speedMeasuredDurationSeconds > 0 {
            let ratio = styleAggregate.lowSpeedDurationSeconds / styleAggregate.speedMeasuredDurationSeconds
            return (ratio, styleAggregate.lowSpeedDurationSeconds)
        }
        let gpsTotal = elevationSummaries.reduce(0.0) { $0 + $1.gpsSpeedTotalSeconds }
        let gpsLow = elevationSummaries.reduce(0.0) { $0 + $1.gpsLowSpeedSeconds }
        guard gpsTotal > 0 else { return (nil, 0) }
        return (gpsLow / gpsTotal, gpsLow)
    }

    /// 標高要約群から登坂・山岳距離比率および累積獲得標高を算出します。
    ///
    /// 責務: 有効標高および水平距離が存在するセッション群から登坂勾配比率を計算します。
    private func evaluateUphillStats(
        elevationSummaries: [DrivingBehaviorElevationAnalyzer.SessionElevationSummary]
    ) -> (ratio: Double?, totalGainMeters: Double) {
        let validElevation = elevationSummaries.filter { $0.hasValidElevation && $0.horizontalDistanceMeters > 10.0 }
        let totalGain = elevationSummaries.reduce(0.0) { $0 + $1.elevationGainMeters }
        guard !validElevation.isEmpty else { return (nil, totalGain) }
        let totalDistance = validElevation.reduce(0.0) { $0 + $1.horizontalDistanceMeters }
        let steepDistance = validElevation.reduce(0.0) { $0 + $1.steepUphillDistanceMeters }
        guard totalDistance > 0 else { return (nil, totalGain) }
        return (steepDistance / totalDistance, totalGain)
    }

    /// 環境要約群から悪天候・極端気温走行比率を集計します。
    ///
    /// 責務: 降水・湿潤・強風および極端気温に該当するセッションの割合を算出します。
    private func evaluateWeatherStats(
        sessions: [DrivingBehaviorSessionInput],
        configuration: DrivingBehaviorAnalysisConfiguration
    ) -> (ratio: Double?, adverseCount: Int, extremeTempCount: Int, eligibleCount: Int) {
        let summaries = sessions.compactMap(\.environmentSummary)
        guard !summaries.isEmpty else { return (nil, 0, 0, 0) }
        var adverseCount = 0
        var extremeTempCount = 0
        var combinedCount = 0
        for summary in summaries {
            let isAdverse = isAdverseWeather(summary)
            let isExtremeTemp = isExtremeTemperature(summary, configuration: configuration)
            if isAdverse { adverseCount += 1 }
            if isExtremeTemp { extremeTempCount += 1 }
            if isAdverse || isExtremeTemp { combinedCount += 1 }
        }
        return (
            Double(combinedCount) / Double(summaries.count),
            adverseCount,
            extremeTempCount,
            summaries.count
        )
    }

    /// 単一セッション環境要約が悪天候（降水・湿潤・強風）に該当するかを判定します。
    ///
    /// 責務: 共通天候フィルタの雨天・強風基準に基づいて悪天候判定を行います。
    private func isAdverseWeather(_ summary: AnalysisEnvironmentSessionSummary) -> Bool {
        if AnalysisWeatherFilter.rainOrWet.matches(summary: summary) { return true }
        if AnalysisWeatherFilter.strongWind.matches(summary: summary) { return true }
        if let avgWind = summary.averageWindSpeedMetersPerSecond,
           avgWind.isFinite, avgWind >= Self.strongWindThresholdMps {
            return true
        }
        return false
    }

    /// 単一セッション環境要約が極端気温（低温下限未満または高温下限以上）かを判定します。
    ///
    /// 責務: 外気温設定しきい値を用いて極寒・猛暑セッションを識別します。
    private func isExtremeTemperature(
        _ summary: AnalysisEnvironmentSessionSummary,
        configuration: DrivingBehaviorAnalysisConfiguration
    ) -> Bool {
        guard let temp = summary.averageTemperatureCelsius, temp.isFinite else { return false }
        return temp < configuration.extremeLowTemperatureCelsius
            || temp >= configuration.extremeHighTemperatureCelsius
    }

    /// 単一セッションの有効走行距離（km）を解決します。
    ///
    /// 責務: 確定距離、GPS 距離、車速積分距離の優先順で走行距離を決定します。
    private func resolveSessionDistanceKilometers(
        session: DrivingBehaviorSessionInput,
        elevation: DrivingBehaviorElevationAnalyzer.SessionElevationSummary
    ) -> Double {
        if let explicit = session.distanceKilometers, explicit.isFinite, explicit > 0 {
            return explicit
        }
        if elevation.horizontalDistanceMeters > 0 {
            return elevation.horizontalDistanceMeters / 1000.0
        }
        let speeds = DrivingBehaviorStyleAnalyzer.extractValidSamples(
            request: Self.speedRequest,
            in: session.telemetrySamples
        )
        guard speeds.count >= 2 else { return 0 }
        var distanceKm = 0.0
        for idx in 1..<speeds.count {
            let dt = min(max(0, speeds[idx].observedAt.timeIntervalSince(speeds[idx - 1].observedAt)), 5.0)
            distanceKm += (((speeds[idx - 1].value + speeds[idx].value) * 0.5) / 3600.0) * dt
        }
        return distanceKm
    }

    /// シビアコンディション定量分解の算出根拠記述モデルを構築します。
    ///
    /// 責務: 5 観点で使用した PID・気象項目・しきい値・未取得項目の限界事項を記録します。
    private func makeSevereConditionEvidence(
        configuration: DrivingBehaviorAnalysisConfiguration,
        styleAggregate: DrivingBehaviorStyleAnalyzer.TelemetryStyleAggregate,
        hasElevation: Bool,
        hasWeather: Bool,
        sessionCount: Int
    ) -> CalculationEvidenceDescriptor {
        var pids: [CalculationEvidenceDescriptor.PIDReference] = [
            .init(request: Self.speedRequest, label: "obd.pid.01.0D.name"),
            .init(request: Self.rpmRequest, label: "obd.pid.01.0C.name"),
            .init(request: Self.loadRequest, label: "obd.pid.01.04.name")
        ]
        if styleAggregate.loadSampleCount == 0 {
            pids.removeLast()
        }
        let weatherMetrics: [AnalysisWeatherMetricKind] = hasWeather
            ? [.temperatureCelsius, .humidityRatio, .precipitationIntensityMillimetersPerHour, .windSpeedMetersPerSecond, .conditionCode]
            : []
        var limitations: [String] = []
        if !hasElevation {
            limitations.append("有効な GPS 標高データが未取得のため、登坂・山岳走行比率は算出されていません。")
        }
        if !hasWeather {
            limitations.append("WeatherKit 環境データが未取得のため、悪天候・極端気温走行比率は算出されていません。")
        }
        limitations.append("各比率はシビアコンディション項目別の客観的な運転条件集計であり、車両状態の診断や整備要否を断定するものではありません。")
        return CalculationEvidenceDescriptor(
            title: "analysis.driving.severe_condition.evidence.title",
            usedPIDs: pids,
            usedWeatherMetrics: weatherMetrics,
            extractionConditions: [
                "短距離走行：距離 < \(String(format: "%.1f", configuration.shortTripThresholdKilometers)) km のセッション割合",
                "低速渋滞・高回転高負荷：有効サンプル間の時間積分比率",
                "登坂・山岳：垂直精度 <= 25m・水平 20m 区間単位で勾配 >= \(String(format: "%.1f", configuration.steepUphillGradePercent))% を判定"
            ],
            formulaExpression: "composite_ratio = mean(available_condition_ratios)",
            referenceThresholds: [
                .init(label: "短距離目安", valueText: String(format: "< %.1f km", configuration.shortTripThresholdKilometers)),
                .init(label: "低速目安", valueText: String(format: "< %.0f km/h", configuration.lowSpeedThresholdKilometersPerHour)),
                .init(
                    label: "高回転/高負荷",
                    valueText: String(
                        format: ">= %.0f rpm / >= %.0f%%",
                        configuration.highRPMThreshold,
                        configuration.highLoadThresholdPercent
                    )
                ),
                .init(label: "登坂勾配", valueText: String(format: ">= %.1f%%", configuration.steepUphillGradePercent))
            ],
            sampleCount: max(sessionCount, styleAggregate.speedSampleCount),
            limitations: limitations
        )
    }
}
