import Foundation

/// ECU 電圧 3 ライン・外気温帯トレンド・電源/充電切り分け・充電収支・MIL/消去後距離を算出する電装・ヘルス解析ポリシーです。
nonisolated public struct ElectricalHealthAnalysisPolicy: Sendable {
    /// クランキング判定を行わない場合の始動初期ウィンドウ（秒）です。
    public let startupWindowSeconds: TimeInterval
    /// クランキング回転数条件を適用する開始ウィンドウ（秒）です。
    public let crankingWindowSeconds: TimeInterval
    /// クランキング域とみなす回転数上限（rpm 未満）です。
    public let crankingMaxRPM: Double
    /// アイドリングとみなす回転数上限（rpm 以下）です。
    public let idleMaxRPM: Double
    /// アイドリングとみなす車速上限（km/h 以下）です。
    public let idleMaxSpeedKilometersPerHour: Double
    /// アイドリング抽出時に優先する暖気完了水温（°C 以上）です。
    public let warmedCoolantThresholdCelsius: Double
    /// 走行・充電区間とみなす回転数下限（rpm 以上）です。
    public let drivingMinRPM: Double
    /// 走行・充電区間とみなす車速下限（km/h 以上）です。
    public let drivingMinSpeedKilometersPerHour: Double
    /// 始動時最低電圧の低下傾向目安（V 未満）です。
    public let lowStartingVoltageThresholdVolts: Double
    /// 適正充電電圧帯の下限（V）です。
    public let adequateChargingMinVolts: Double
    /// 適正充電電圧帯の上限（V）です。
    public let adequateChargingMaxVolts: Double
    /// 走行中充電電圧の変動幅拡大目安（V 以上）です。
    public let chargingSpreadInstabilityThresholdVolts: Double
    /// 短距離トリップとみなす走行距離上限（km 未満）です。
    public let shortTripDistanceThresholdKilometers: Double
    /// 距離欠損時に短距離トリップとみなす走行時間上限（秒未満）です。
    public let shortTripDurationThresholdSeconds: TimeInterval
    /// 滞在時間積算時の隣接サンプル間最大許容ギャップ（秒）です。
    public let maxSampleGapSeconds: TimeInterval
    /// 適応ギャップ上限を有効化する場合の任意プロファイルです（明示 `maxSampleGapSeconds` 未指定時のみ適用）。
    public let adaptiveGapProfile: AdaptiveTelemetryGapPolicy.Profile?
    private let usesExplicitMaxSampleGapSeconds: Bool

    /// 電装・ヘルス解析ポリシーを初期化します。
    ///
    /// 責務: 電圧 3 ライン抽出・傾向判定・充電収支算出の基準しきい値を決定論的パラメータとして固定します。
    public init(
        startupWindowSeconds: TimeInterval = 30.0,
        crankingWindowSeconds: TimeInterval = 60.0,
        crankingMaxRPM: Double = 600.0,
        idleMaxRPM: Double = 1_100.0,
        idleMaxSpeedKilometersPerHour: Double = 3.0,
        warmedCoolantThresholdCelsius: Double = 60.0,
        drivingMinRPM: Double = 1_200.0,
        drivingMinSpeedKilometersPerHour: Double = 10.0,
        lowStartingVoltageThresholdVolts: Double = 10.5,
        adequateChargingMinVolts: Double = 13.2,
        adequateChargingMaxVolts: Double = 15.0,
        chargingSpreadInstabilityThresholdVolts: Double = 1.5,
        shortTripDistanceThresholdKilometers: Double = 5.0,
        shortTripDurationThresholdSeconds: TimeInterval = 600.0,
        maxSampleGapSeconds: TimeInterval? = nil,
        adaptiveGapProfile: AdaptiveTelemetryGapPolicy.Profile? = nil
    ) {
        self.startupWindowSeconds = max(1.0, startupWindowSeconds)
        self.crankingWindowSeconds = max(1.0, crankingWindowSeconds)
        self.crankingMaxRPM = max(100.0, crankingMaxRPM)
        self.idleMaxRPM = max(300.0, idleMaxRPM)
        self.idleMaxSpeedKilometersPerHour = max(0.0, idleMaxSpeedKilometersPerHour)
        self.warmedCoolantThresholdCelsius = warmedCoolantThresholdCelsius
        self.drivingMinRPM = max(500.0, drivingMinRPM)
        self.drivingMinSpeedKilometersPerHour = max(1.0, drivingMinSpeedKilometersPerHour)
        self.lowStartingVoltageThresholdVolts = lowStartingVoltageThresholdVolts
        self.adequateChargingMinVolts = adequateChargingMinVolts
        self.adequateChargingMaxVolts = max(adequateChargingMinVolts + 0.1, adequateChargingMaxVolts)
        self.chargingSpreadInstabilityThresholdVolts = max(0.2, chargingSpreadInstabilityThresholdVolts)
        self.shortTripDistanceThresholdKilometers = max(0.5, shortTripDistanceThresholdKilometers)
        self.shortTripDurationThresholdSeconds = max(60.0, shortTripDurationThresholdSeconds)
        let resolvedExplicitGap = maxSampleGapSeconds.map { max(1.0, $0) }
        self.maxSampleGapSeconds = resolvedExplicitGap ?? 10.0
        self.usesExplicitMaxSampleGapSeconds = resolvedExplicitGap != nil
        self.adaptiveGapProfile = adaptiveGapProfile
    }

    /// 複数セッションの電装観測入力から統合電装・ヘルス解析結果を算出します。
    ///
    /// 責務: ECU 電圧 3 ライン・外気温帯トレンド・電源/充電切り分け・充電収支・MIL/消去履歴・算出根拠を決定論的に生成します。
    /// - Parameter sessions: 対象セッション群の入力配列。
    /// - Returns: 電装・ヘルス解析結果。
    public func analyze(sessions: [ElectricalHealthSessionInput]) -> ElectricalHealthAnalysisResult {
        let sortedSessions = sessions.sorted { lhs, rhs in
            if lhs.startedAt != rhs.startedAt {
                return lhs.startedAt < rhs.startedAt
            }
            return lhs.sessionID.rawValue.uuidString < rhs.sessionID.rawValue.uuidString
        }
        let extractorParams = extractionParameters
        let perSession = sortedSessions.map {
            ElectricalHealthSessionExtractor.extract(session: $0, parameters: extractorParams)
        }
        let trends = perSession.map(\.trend)
        let allDrivingVoltages = perSession.flatMap(\.drivingVoltages)
        let totalVoltageCount = trends.reduce(0) { $0 + $1.validVoltageSampleCount }
        let bandSummaries = buildTemperatureBandSummaries(from: trends)
        let sourceTendency = assessSourceTendency(trends: trends, allDrivingVoltages: allDrivingVoltages)
        let resolvedMaxGapSeconds = resolveMaxSampleGapSeconds(perSession: perSession)
        let chargingParams = chargingParameters(maxGapSeconds: resolvedMaxGapSeconds)
        let chargingBalance = ElectricalHealthChargingEvaluator.computeChargingBalance(
            sessions: sortedSessions,
            perSession: perSession,
            parameters: chargingParams
        )
        let distanceHistory = buildDiagnosticDistanceHistory(from: sortedSessions)
        let overall = computeOverallSummary(
            trends: trends,
            allDrivingVoltages: allDrivingVoltages,
            chargingBalance: chargingBalance,
            distanceHistory: distanceHistory,
            totalVoltageCount: totalVoltageCount,
            chargingParameters: chargingParams
        )
        let evidences = ElectricalHealthEvidenceBuilder.build(
            parameters: evidenceParameters(maxGapSeconds: resolvedMaxGapSeconds),
            totalValidVoltageSampleCount: totalVoltageCount,
            drivingSampleCount: allDrivingVoltages.count,
            evaluatedTripCount: chargingBalance.evaluatedTripCount,
            diagnosticEntryCount: distanceHistory.entries.count
        )
        return ElectricalHealthAnalysisResult(
            analyzedSessionCount: sortedSessions.count,
            totalValidVoltageSampleCount: totalVoltageCount,
            overallStartingMinimumVoltageVolts: overall.startingMin,
            overallStartingAverageVoltageVolts: overall.startingAvg,
            latestStartingMinimumVoltageVolts: overall.startingLatest,
            overallIdleAverageVoltageVolts: overall.idleAvg,
            overallDrivingAverageVoltageVolts: overall.drivingAvg,
            overallDrivingMaximumVoltageVolts: overall.drivingMax,
            observationStabilityScore: overall.stabilityScore,
            sessionTrends: trends,
            temperatureBandSummaries: bandSummaries,
            sourceTendency: sourceTendency,
            chargingBalance: chargingBalance,
            diagnosticDistanceHistory: distanceHistory,
            evidences: evidences
        )
    }

    /// セッション抽出ヘルパー向けのパラメータ変換です。
    private var extractionParameters: ElectricalHealthSessionExtractor.Parameters {
        ElectricalHealthSessionExtractor.Parameters(
            startupWindowSeconds: startupWindowSeconds,
            crankingWindowSeconds: crankingWindowSeconds,
            crankingMaxRPM: crankingMaxRPM,
            idleMaxRPM: idleMaxRPM,
            idleMaxSpeedKilometersPerHour: idleMaxSpeedKilometersPerHour,
            warmedCoolantThresholdCelsius: warmedCoolantThresholdCelsius,
            drivingMinRPM: drivingMinRPM,
            drivingMinSpeedKilometersPerHour: drivingMinSpeedKilometersPerHour
        )
    }

    /// 充電収支および算出根拠に適用する最大許容ギャップ（秒）を解決します。
    ///
    /// 責務: 明示指定された固定値を最優先し、未指定かつ適応プロファイル指定時のみ実測サンプリング間隔から上限を決定します。
    private func resolveMaxSampleGapSeconds(
        perSession: [ElectricalHealthSessionExtractor.SessionExtraction]
    ) -> TimeInterval {
        guard !usesExplicitMaxSampleGapSeconds, let adaptiveGapProfile else {
            return maxSampleGapSeconds
        }
        let sessionEvaluations = perSession.compactMap { extraction -> AdaptiveTelemetryGapPolicy.Evaluation? in
            let timestamps = extraction.validVoltages.map(\.observedAt)
            let evaluation = AdaptiveTelemetryGapPolicy.evaluate(
                timestamps: timestamps,
                profile: adaptiveGapProfile
            )
            return evaluation.medianGapSeconds != nil ? evaluation : nil
        }
        if let coarsest = sessionEvaluations.max(by: {
            ($0.medianGapSeconds ?? 0) < ($1.medianGapSeconds ?? 0)
        }) {
            return coarsest.maxGapSeconds
        }
        return AdaptiveTelemetryGapPolicy.evaluate(
            timestamps: [],
            profile: adaptiveGapProfile
        ).maxGapSeconds
    }

    /// 充電収支評価ヘルパー向けのパラメータ変換です。
    ///
    /// 責務: 解決済み最大許容ギャップを含む充電収支計算パラメータを生成します。
    private func chargingParameters(maxGapSeconds: TimeInterval) -> ElectricalHealthChargingEvaluator.Parameters {
        ElectricalHealthChargingEvaluator.Parameters(
            lowStartingVoltageThresholdVolts: lowStartingVoltageThresholdVolts,
            adequateChargingMinVolts: adequateChargingMinVolts,
            adequateChargingMaxVolts: adequateChargingMaxVolts,
            shortTripDistanceThresholdKilometers: shortTripDistanceThresholdKilometers,
            shortTripDurationThresholdSeconds: shortTripDurationThresholdSeconds,
            maxSampleGapSeconds: maxGapSeconds
        )
    }

    /// 算出根拠ビルダー向けの設定パラメータスナップショットです。
    ///
    /// 責務: 解決済み最大許容ギャップを含む算出根拠パラメータを生成します。
    private func evidenceParameters(maxGapSeconds: TimeInterval) -> ElectricalHealthEvidenceBuilder.Parameters {
        ElectricalHealthEvidenceBuilder.Parameters(
            crankingMaxRPM: crankingMaxRPM,
            startupWindowSeconds: startupWindowSeconds,
            idleMaxRPM: idleMaxRPM,
            drivingMinRPM: drivingMinRPM,
            drivingMinSpeedKilometersPerHour: drivingMinSpeedKilometersPerHour,
            lowStartingVoltageThresholdVolts: lowStartingVoltageThresholdVolts,
            adequateChargingMinVolts: adequateChargingMinVolts,
            adequateChargingMaxVolts: adequateChargingMaxVolts,
            shortTripDistanceThresholdKilometers: shortTripDistanceThresholdKilometers,
            shortTripDurationThresholdSeconds: shortTripDurationThresholdSeconds,
            maxSampleGapSeconds: maxGapSeconds
        )
    }

    /// 外気温帯別の始動最低電圧・走行電圧サマリーを構築します。
    ///
    /// 責務: 低温・常温・高温の 3 温度帯ごとに該当セッションの始動最低電圧統計を集計します。
    private func buildTemperatureBandSummaries(
        from trends: [ElectricalHealthAnalysisResult.SessionVoltageTrend]
    ) -> [ElectricalHealthAnalysisResult.TemperatureBandVoltageSummary] {
        ElectricalAmbientTemperatureBand.allCases.map { band in
            let matched = trends.filter { $0.temperatureBand == band && $0.validVoltageSampleCount > 0 }
            let startingValues = matched.compactMap(\.startingMinimumVoltageVolts)
            let drivingAverages = matched.compactMap(\.drivingAverageVoltageVolts)
            return ElectricalHealthAnalysisResult.TemperatureBandVoltageSummary(
                band: band,
                sessionCount: matched.count,
                minimumStartingVoltageVolts: startingValues.min(),
                averageStartingVoltageVolts: ElectricalHealthSessionExtractor.mean(of: startingValues),
                latestStartingVoltageVolts: startingValues.last,
                averageDrivingVoltageVolts: ElectricalHealthSessionExtractor.mean(of: drivingAverages)
            )
        }
    }

    /// バッテリー側とオルタネーター側の客観的な傾向切り分けを行います。
    ///
    /// 責務: 始動最低電圧の低下傾向と走行中充電電圧の低位/高位/変動傾向を独立にフラグ化します。
    private func assessSourceTendency(
        trends: [ElectricalHealthAnalysisResult.SessionVoltageTrend],
        allDrivingVoltages: [Double]
    ) -> ElectricalHealthAnalysisResult.SourceTendencyAssessment {
        let battery = evaluateBatteryTendency(trends: trends)
        let alternator = evaluateAlternatorTendency(trends: trends, allDrivingVoltages: allDrivingVoltages)
        return ElectricalHealthAnalysisResult.SourceTendencyAssessment(
            batteryStatus: battery.status,
            batterySummaryKey: battery.summaryKey,
            isLowStartingVoltageTendencyObserved: battery.isLowObserved,
            lowStartingVoltageSessionCount: battery.lowCount,
            alternatorStatus: alternator.status,
            alternatorSummaryKey: alternator.summaryKey,
            isLowChargingVoltageTendencyObserved: alternator.isLowObserved,
            isHighChargingVoltageTendencyObserved: alternator.isHighObserved,
            isChargingVoltageUnstableTendencyObserved: alternator.isUnstableObserved,
            lowChargingVoltageSessionCount: alternator.lowCount,
            highChargingVoltageSessionCount: alternator.highCount
        )
    }

    /// バッテリー側（始動時最低電圧）の傾向を評価します。
    ///
    /// 責務: 始動最低電圧がしきい値未満の件数・最新値・比率から客観ステータスを決定します。
    private func evaluateBatteryTendency(
        trends: [ElectricalHealthAnalysisResult.SessionVoltageTrend]
    ) -> (
        status: ElectricalHealthAnalysisResult.SourceTendencyAssessment.ObservationStatus,
        summaryKey: String,
        isLowObserved: Bool,
        lowCount: Int
    ) {
        let startingValues = trends.compactMap(\.startingMinimumVoltageVolts)
        guard !startingValues.isEmpty else {
            return (.insufficientData, "analysis.electrical.battery_tendency.insufficient_data", false, 0)
        }
        let lowCount = startingValues.filter { $0 < lowStartingVoltageThresholdVolts }.count
        let latestLow = (startingValues.last ?? Double.infinity) < lowStartingVoltageThresholdVolts
        let lowRatio = Double(lowCount) / Double(startingValues.count)
        let isLowObserved = latestLow || lowCount >= 2 || lowRatio >= 0.3
        if isLowObserved {
            return (.attentionRecommended, "analysis.electrical.battery_tendency.low_starting_voltage", true, lowCount)
        }
        return (.stable, "analysis.electrical.battery_tendency.stable", false, lowCount)
    }

    /// オルタネーター側（走行・充電時電圧）の傾向を評価します。
    ///
    /// 責務: 充電電圧の低位・高位・変動幅を独立に検証し客観ステータスを決定します。
    private func evaluateAlternatorTendency(
        trends: [ElectricalHealthAnalysisResult.SessionVoltageTrend],
        allDrivingVoltages: [Double]
    ) -> (
        status: ElectricalHealthAnalysisResult.SourceTendencyAssessment.ObservationStatus,
        summaryKey: String,
        isLowObserved: Bool,
        isHighObserved: Bool,
        isUnstableObserved: Bool,
        lowCount: Int,
        highCount: Int
    ) {
        guard !allDrivingVoltages.isEmpty else {
            return (.insufficientData, "analysis.electrical.alternator_tendency.insufficient_data", false, false, false, 0, 0)
        }
        let lowSessions = trends.filter { ($0.drivingAverageVoltageVolts ?? Double.infinity) < adequateChargingMinVolts }.count
        let highSessions = trends.filter { ($0.drivingMaximumVoltageVolts ?? -Double.infinity) > adequateChargingMaxVolts }.count
        let lowRatio = Double(allDrivingVoltages.filter { $0 < adequateChargingMinVolts }.count) / Double(allDrivingVoltages.count)
        let highRatio = Double(allDrivingVoltages.filter { $0 > adequateChargingMaxVolts }.count) / Double(allDrivingVoltages.count)
        let isLow = lowSessions > 0 || lowRatio >= 0.25
        let isHigh = highSessions > 0 || highRatio >= 0.05
        let spread = (allDrivingVoltages.max() ?? 0) - (allDrivingVoltages.min() ?? 0)
        let isUnstable = spread >= chargingSpreadInstabilityThresholdVolts
        let (status, summaryKey) = resolveAlternatorLabel(isLow: isLow, isHigh: isHigh, isUnstable: isUnstable)
        return (status, summaryKey, isLow, isHigh, isUnstable, lowSessions, highSessions)
    }

    /// オルタネーター側フラグ群から代表ステータスとローカライズキーを返します。
    ///
    /// 責務: 高位・低位・変動幅の優先順で客観表現ラベルを決定します。
    private func resolveAlternatorLabel(
        isLow: Bool,
        isHigh: Bool,
        isUnstable: Bool
    ) -> (ElectricalHealthAnalysisResult.SourceTendencyAssessment.ObservationStatus, String) {
        if isHigh {
            return (.attentionRecommended, "analysis.electrical.alternator_tendency.high_charging")
        }
        if isLow {
            return (.attentionRecommended, "analysis.electrical.alternator_tendency.low_charging")
        }
        if isUnstable {
            return (.attentionRecommended, "analysis.electrical.alternator_tendency.unstable")
        }
        return (.stable, "analysis.electrical.alternator_tendency.stable")
    }

    /// MIL 点灯距離（`01/21`）と DTC 消去後距離（`01/31`）の履歴を構築します。
    ///
    /// 責務: 取得済みの非負距離のみを履歴点として記録し、未取得を `0` に潰さず最新値・最大値を集計します。
    private func buildDiagnosticDistanceHistory(
        from sessions: [ElectricalHealthSessionInput]
    ) -> ElectricalHealthAnalysisResult.DiagnosticDistanceHistory {
        var entries: [ElectricalHealthAnalysisResult.DiagnosticDistanceHistory.Entry] = []
        var milValues: [Double] = []
        var clearedValues: [Double] = []

        for session in sessions {
            let mil = ElectricalHealthSessionExtractor.validRange(
                session.milOnDistanceKilometers,
                min: 0.0,
                max: 10_000_000.0
            )
            let cleared = ElectricalHealthSessionExtractor.validRange(
                session.distanceSinceCodesClearedKilometers,
                min: 0.0,
                max: 10_000_000.0
            )
            if let mil { milValues.append(mil) }
            if let cleared { clearedValues.append(cleared) }
            if mil != nil || cleared != nil {
                entries.append(
                    ElectricalHealthAnalysisResult.DiagnosticDistanceHistory.Entry(
                        sessionID: session.sessionID,
                        startedAt: session.startedAt,
                        milOnDistanceKilometers: mil,
                        distanceSinceCodesClearedKilometers: cleared
                    )
                )
            }
        }
        let maxMIL = milValues.max()
        return ElectricalHealthAnalysisResult.DiagnosticDistanceHistory(
            latestMILOnDistanceKilometers: milValues.last,
            maximumMILOnDistanceKilometers: maxMIL,
            latestDistanceSinceCodesClearedKilometers: clearedValues.last,
            hasPositiveMILOnDistance: (maxMIL ?? 0) > 0,
            entries: entries
        )
    }

    /// 全体代表統計と観察安定指標（`0...100`）を算出します。
    ///
    /// 責務: 3 ライン全体値および充電・電圧評価から統合観察安定指標を算出します（電圧サンプル 0 件時は `nil`）。
    private func computeOverallSummary(
        trends: [ElectricalHealthAnalysisResult.SessionVoltageTrend],
        allDrivingVoltages: [Double],
        chargingBalance: ElectricalHealthAnalysisResult.ChargingBalanceSummary,
        distanceHistory: ElectricalHealthAnalysisResult.DiagnosticDistanceHistory,
        totalVoltageCount: Int,
        chargingParameters: ElectricalHealthChargingEvaluator.Parameters
    ) -> (
        startingMin: Double?,
        startingAvg: Double?,
        startingLatest: Double?,
        idleAvg: Double?,
        drivingAvg: Double?,
        drivingMax: Double?,
        stabilityScore: Double?
    ) {
        let startingValues = trends.compactMap(\.startingMinimumVoltageVolts)
        let idleValues = trends.compactMap(\.idleAverageVoltageVolts)
        let startingMin = startingValues.min()
        let startingAvg = ElectricalHealthSessionExtractor.mean(of: startingValues)
        let startingLatest = startingValues.last
        let idleAvg = ElectricalHealthSessionExtractor.mean(of: idleValues)
        let drivingAvg = ElectricalHealthSessionExtractor.mean(of: allDrivingVoltages)
        let drivingMax = allDrivingVoltages.max()

        let stabilityScore: Double? = totalVoltageCount > 0
            ? ElectricalHealthChargingEvaluator.computeObservationStabilityScore(
                startingMin: startingMin,
                drivingAvg: drivingAvg,
                drivingMax: drivingMax,
                chargingBalance: chargingBalance,
                latestMILOnDistance: distanceHistory.latestMILOnDistanceKilometers,
                parameters: chargingParameters
            )
            : nil

        return (startingMin, startingAvg, startingLatest, idleAvg, drivingAvg, drivingMax, stabilityScore)
    }
}
