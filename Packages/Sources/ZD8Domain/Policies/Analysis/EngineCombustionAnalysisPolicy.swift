import Foundation

/// エンジン燃焼・吸気・点火・O2 系統の物理解析および算出根拠生成を担うポリシーです。
nonisolated public struct EngineCombustionAnalysisPolicy: Sendable {
    /// 時系列索引と環境要約を束ねた内部表現です。
    private struct PreparedSession {
        let series: AnalysisTelemetrySeries
        let environmentSummary: AnalysisEnvironmentSessionSummary?
    }

    private static let standardAirDensity: Double = 1.225
    private static let ltftDeviationThresholdPercent: Double = 5.0
    private static let warmIdleMinCoolantCelsius: Double = 80.0
    private static let warmIdleMaxSpeedKmh: Double = 1.0
    private static let warmIdleMinRPM: Double = 400.0
    private static let warmIdleMaxRPM: Double = 2_000.0
    private static let decelerationMinSpeedKmh: Double = 5.0
    private static let decelerationMinRPM: Double = 1_200.0
    private static let highLoadThresholdPercent: Double = 60.0
    private static let closedPedalMaxPercent: Double = 2.0
    private static let idlePedalMaxPercent: Double = 5.0
    private static let idleThrottleMaxPercent: Double = 20.0
    private static let closedThrottleMaxPercent: Double = 16.0

    /// ポリシーを初期化します。
    ///
    /// 責務: 決定論的なエンジン燃焼解析ポリシーを生成します。
    public init() {}

    /// 複数セッションのテレメトリと気象要約を横断して燃焼解析を実行します。
    ///
    /// 責務: 湿り空気密度補正 LTFT・暖気後アイドル・減速負圧・高負荷点火マージン・O2 揺らぎ比を一貫算出します。
    /// - Parameter sessions: 対象車両のセッション入力配列。
    /// - Returns: 算出根拠付きのエンジン燃焼解析結果。
    public func analyze(sessions: [EngineCombustionSessionInput]) -> EngineCombustionAnalysisResult {
        let sorted = sessions.sorted { lhs, rhs in
            if lhs.startedAt != rhs.startedAt { return lhs.startedAt < rhs.startedAt }
            return (lhs.sessionID?.rawValue.uuidString ?? "") < (rhs.sessionID?.rawValue.uuidString ?? "")
        }
        let prepared = sorted.map {
            PreparedSession(
                series: AnalysisTelemetrySeries(samples: $0.samples),
                environmentSummary: $0.environmentSummary
            )
        }
        return EngineCombustionAnalysisResult(
            analyzedSessionCount: prepared.count,
            ltftAirDensity: analyzeLTFT(preparedSessions: prepared),
            warmIdle: analyzeWarmIdle(preparedSessions: prepared),
            decelerationVacuum: analyzeDecelerationVacuum(preparedSessions: prepared),
            ignitionMargin: analyzeIgnitionMargin(preparedSessions: prepared),
            oxygenSensorFluctuation: analyzeOxygenFluctuation(preparedSessions: prepared)
        )
    }

    /// 単一セッションの入力から燃焼解析を実行する簡易インターフェースです。
    ///
    /// 責務: 1 セッション分のサンプルと環境要約を `analyze(sessions:)` へ委譲します。
    /// - Parameters:
    ///   - samples: デコード済み PID サンプル入力配列。
    ///   - environmentSummary: 単一セッションの環境要約。
    ///   - sessionID: 接続セッション識別子（任意）。
    ///   - startedAt: セッション開始日時。
    /// - Returns: 算出根拠付きのエンジン燃焼解析結果。
    public func analyze(
        samples: [SessionTelemetrySampleInput],
        environmentSummary: AnalysisEnvironmentSessionSummary? = nil,
        sessionID: ConnectionSessionID? = nil,
        startedAt: Date = Date(timeIntervalSince1970: 0)
    ) -> EngineCombustionAnalysisResult {
        analyze(sessions: [
            EngineCombustionSessionInput(
                sessionID: sessionID,
                startedAt: startedAt,
                samples: samples,
                environmentSummary: environmentSummary
            )
        ])
    }

    /// 湿り空気密度 ρ による LTFT 補正および気象要因切り分けを実行します。
    ///
    /// 責務: Magnus/Tetens 式ベースの空気密度比から理論補正成分を差し引き、気象欠損時は補正なしへフォールバックします。
    private func analyzeLTFT(
        preparedSessions: [PreparedSession]
    ) -> EngineCombustionAnalysisResult.LTFTAirDensityAnalysis {
        let reqB1 = OBDPIDRequest(service: 0x01, pid: 0x07)
        let reqB2 = OBDPIDRequest(service: 0x01, pid: 0x09)
        var b1All: [Double] = []
        var b2All: [Double] = []
        var rawAll: [Double] = []
        var correctedAll: [Double] = []
        var offsets: [Double] = []
        var densities: [Double] = []
        var correctedCount = 0
        var uncorrectedCount = 0

        for session in preparedSessions {
            let b1 = session.series.values(for: reqB1)
            let b2 = session.series.values(for: reqB2)
            let combined = b1 + b2
            guard !combined.isEmpty else { continue }
            b1All.append(contentsOf: b1)
            b2All.append(contentsOf: b2)
            rawAll.append(contentsOf: combined)
            if let density = resolveAirDensity(from: session.environmentSummary) {
                let offset = ((density / Self.standardAirDensity) - 1.0) * 100.0
                densities.append(contentsOf: Array(repeating: density, count: combined.count))
                offsets.append(contentsOf: Array(repeating: offset, count: combined.count))
                correctedAll.append(contentsOf: combined.map { $0 - offset })
                correctedCount += combined.count
            } else {
                correctedAll.append(contentsOf: combined)
                uncorrectedCount += combined.count
            }
        }

        let rawMean = AnalysisTelemetrySeries.mean(of: rawAll)
        let correctedMean = AnalysisTelemetrySeries.mean(of: correctedAll)
        return EngineCombustionAnalysisResult.LTFTAirDensityAnalysis(
            rawLTFTPercent: rawMean,
            bank1LTFTPercent: AnalysisTelemetrySeries.mean(of: b1All),
            bank2LTFTPercent: AnalysisTelemetrySeries.mean(of: b2All),
            airDensityKilogramsPerCubicMeter: AnalysisTelemetrySeries.mean(of: densities),
            weatherCorrectionPercent: AnalysisTelemetrySeries.mean(of: offsets),
            correctedLTFTDeviationPercent: correctedMean,
            isWeatherCorrected: !rawAll.isEmpty && uncorrectedCount == 0,
            weatherCorrectedSampleCount: correctedCount,
            uncorrectedSampleCount: uncorrectedCount,
            tendency: classifyLTFTTendency(
                rawLTFT: rawMean,
                correctedLTFT: correctedMean,
                hasAnyWeatherCorrection: correctedCount > 0
            ),
            evidence: EngineCombustionEvidence.ltftDescriptor(
                hasBank2: !b2All.isEmpty,
                sampleCount: rawAll.count,
                correctedCount: correctedCount,
                uncorrectedCount: uncorrectedCount
            )
        )
    }

    /// 気象要約から有効な湿り空気密度（kg/m^3）を解決します。
    ///
    /// 責務: 既計算密度を優先し、未設定時は気温・相対湿度・気圧から湿り空気密度を算出します。
    private func resolveAirDensity(from summary: AnalysisEnvironmentSessionSummary?) -> Double? {
        guard let summary else { return nil }
        if let precomputed = summary.airDensityKilogramsPerCubicMeter, precomputed.isFinite, precomputed > 0 {
            return precomputed
        }
        return AnalysisEnvironmentAggregator.moistAirDensity(
            temperatureCelsius: summary.averageTemperatureCelsius,
            humidityRatio: summary.averageHumidityRatio,
            pressureHectopascals: summary.averagePressureHectopascals
        )
    }

    /// 補正後 LTFT 偏位から客観的な傾向区分を判定します。
    ///
    /// 責務: 参考しきい値 ±5.0% との比較に基づき気象要因と燃料・吸気系確認目安を分類します。
    private func classifyLTFTTendency(
        rawLTFT: Double?,
        correctedLTFT: Double?,
        hasAnyWeatherCorrection: Bool
    ) -> EngineCombustionAnalysisResult.LTFTAttributionTendency {
        guard let rawLTFT, let correctedLTFT else { return .insufficientData }
        let threshold = Self.ltftDeviationThresholdPercent
        if abs(correctedLTFT) < threshold {
            return (hasAnyWeatherCorrection && abs(rawLTFT) >= threshold) ? .weatherDominated : .withinReferenceRange
        }
        return correctedLTFT >= threshold ? .leanSideDeviation : .richSideDeviation
    }

    /// 暖気後アイドリング定点観察用の集計アキュムレータです。
    private struct WarmIdleAccumulator {
        var rpms: [Double] = []
        var maps: [Double] = []
        var ltfts: [Double] = []
        var stfts: [Double] = []
        var timings: [Double] = []
        var usedFallback = false
    }

    /// 暖気後アイドリング定点観察を実行します。
    ///
    /// 責務: 水温 80°C 以上・車速 1 km/h 以下・低アクセル/低スロットル区間の回転ブレ・MAP・トリム・進角を集計します。
    private func analyzeWarmIdle(
        preparedSessions: [PreparedSession]
    ) -> EngineCombustionAnalysisResult.WarmIdleObservation {
        var acc = WarmIdleAccumulator()
        for session in preparedSessions {
            collectWarmIdle(from: session.series, into: &acc)
        }
        return EngineCombustionAnalysisResult.WarmIdleObservation(
            averageEngineSpeedRPM: AnalysisTelemetrySeries.mean(of: acc.rpms),
            engineSpeedStandardDeviationRPM: AnalysisTelemetrySeries.sampleStandardDeviation(of: acc.rpms),
            averageIntakeManifoldPressureKPa: AnalysisTelemetrySeries.mean(of: acc.maps),
            averageLTFTPercent: AnalysisTelemetrySeries.mean(of: acc.ltfts),
            averageSTFTPercent: AnalysisTelemetrySeries.mean(of: acc.stfts),
            averageTimingAdvanceDegrees: AnalysisTelemetrySeries.mean(of: acc.timings),
            sampleCount: acc.rpms.count,
            evidence: EngineCombustionEvidence.warmIdleDescriptor(
                sampleCount: acc.rpms.count,
                usedThrottleFallback: acc.usedFallback
            )
        )
    }

    /// 単一セッションから暖気後アイドリング定常点を抽出して追記します。
    ///
    /// 責務: 回転数サンプルを起点に同時刻の吸気負圧・燃料トリム・進角を収集します。
    private func collectWarmIdle(from series: AnalysisTelemetrySeries, into acc: inout WarmIdleAccumulator) {
        let ltftPIDs = [OBDPIDRequest(service: 0x01, pid: 0x07), OBDPIDRequest(service: 0x01, pid: 0x09)]
        let stftPIDs = [OBDPIDRequest(service: 0x01, pid: 0x06), OBDPIDRequest(service: 0x01, pid: 0x08)]
        for sample in series.samples(for: OBDPIDRequest(service: 0x01, pid: 0x0C)) {
            let check = evaluateWarmIdlePoint(sample, in: series)
            guard check.matched, let rpm = sample.value else { continue }
            if check.usedFallback { acc.usedFallback = true }
            acc.rpms.append(rpm)
            if let map = series.nearestValue(for: OBDPIDRequest(service: 0x01, pid: 0x0B), around: sample.observedAt) {
                acc.maps.append(map)
            }
            if let timing = series.nearestValue(for: OBDPIDRequest(service: 0x01, pid: 0x0E), around: sample.observedAt) {
                acc.timings.append(timing)
            }
            if let ltft = series.nearestAverageValue(for: ltftPIDs, around: sample.observedAt) {
                acc.ltfts.append(ltft)
            }
            if let stft = series.nearestAverageValue(for: stftPIDs, around: sample.observedAt) {
                acc.stfts.append(stft)
            }
        }
    }

    /// 1 件の回転数サンプルが暖気後定常アイドル条件を満たすか判定します。
    ///
    /// 責務: 回転数域・水温・車速・開度条件を順に検査します。
    private func evaluateWarmIdlePoint(
        _ sample: SessionTelemetrySampleInput,
        in series: AnalysisTelemetrySeries
    ) -> (matched: Bool, usedFallback: Bool) {
        guard let rpm = sample.value, (Self.warmIdleMinRPM...Self.warmIdleMaxRPM).contains(rpm) else {
            return (false, false)
        }
        guard let coolant = series.nearestValue(for: OBDPIDRequest(service: 0x01, pid: 0x05), around: sample.observedAt),
              coolant >= Self.warmIdleMinCoolantCelsius else {
            return (false, false)
        }
        guard let speed = series.nearestValue(for: OBDPIDRequest(service: 0x01, pid: 0x0D), around: sample.observedAt),
              speed <= Self.warmIdleMaxSpeedKmh else {
            return (false, false)
        }
        let opening = checkOpeningWithin(
            at: sample.observedAt,
            in: series,
            pedalLimit: Self.idlePedalMaxPercent,
            absThrottleLimit: Self.idleThrottleMaxPercent
        )
        return (opening.matched ?? true, opening.matched == nil)
    }

    /// 減速時の吸気負圧（MAP 最小・平均）を算出します。
    ///
    /// 責務: 走行中（> 5 km/h）・アクセル閉・回転数 1200 rpm 以上の減速区間から MAP を抽出します。
    private func analyzeDecelerationVacuum(
        preparedSessions: [PreparedSession]
    ) -> EngineCombustionAnalysisResult.DecelerationVacuumObservation {
        var mapValues: [Double] = []
        let mapReq = OBDPIDRequest(service: 0x01, pid: 0x0B)
        for session in preparedSessions {
            for sample in session.series.samples(for: mapReq) {
                guard let mapKPa = sample.value, isDecelerationPoint(at: sample.observedAt, in: session.series) else {
                    continue
                }
                mapValues.append(mapKPa)
            }
        }
        return EngineCombustionAnalysisResult.DecelerationVacuumObservation(
            minimumIntakeManifoldPressureKPa: mapValues.min(),
            averageIntakeManifoldPressureKPa: AnalysisTelemetrySeries.mean(of: mapValues),
            sampleCount: mapValues.count,
            evidence: EngineCombustionEvidence.decelerationVacuumDescriptor(sampleCount: mapValues.count)
        )
    }

    /// 指定時刻が減速負圧抽出条件（車速・回転数・アクセル全閉）を満たすか判定します。
    ///
    /// 責務: 車速 > 5 km/h・回転数 ≥ 1200 rpm・アクセル/スロットル閉の 3 条件を検査します。
    private func isDecelerationPoint(at date: Date, in series: AnalysisTelemetrySeries) -> Bool {
        guard let speed = series.nearestValue(for: OBDPIDRequest(service: 0x01, pid: 0x0D), around: date),
              speed > Self.decelerationMinSpeedKmh else {
            return false
        }
        guard let rpm = series.nearestValue(for: OBDPIDRequest(service: 0x01, pid: 0x0C), around: date),
              rpm >= Self.decelerationMinRPM else {
            return false
        }
        return checkOpeningWithin(
            at: date,
            in: series,
            pedalLimit: Self.closedPedalMaxPercent,
            absThrottleLimit: Self.closedThrottleMaxPercent
        ).matched ?? false
    }

    /// 高負荷時の点火時期マージン統計（平均・最小・最大）を算出します。
    ///
    /// 責務: 高エンジン負荷（≥ 60%）区間の進角 `01/0E` を抽出し、遅角側下限を把握します。
    private func analyzeIgnitionMargin(
        preparedSessions: [PreparedSession]
    ) -> EngineCombustionAnalysisResult.IgnitionTimingMarginObservation {
        var timings: [Double] = []
        let timingReq = OBDPIDRequest(service: 0x01, pid: 0x0E)
        let loadReq = OBDPIDRequest(service: 0x01, pid: 0x04)
        let absLoadReq = OBDPIDRequest(service: 0x01, pid: 0x43)

        for session in preparedSessions {
            for sample in session.series.samples(for: timingReq) {
                guard let advance = sample.value else { continue }
                let load = session.series.nearestValue(for: loadReq, around: sample.observedAt)
                    ?? session.series.nearestValue(for: absLoadReq, around: sample.observedAt)
                if let load, load >= Self.highLoadThresholdPercent {
                    timings.append(advance)
                }
            }
        }
        return EngineCombustionAnalysisResult.IgnitionTimingMarginObservation(
            averageTimingAdvanceDegrees: AnalysisTelemetrySeries.mean(of: timings),
            minimumTimingAdvanceDegrees: timings.min(),
            maximumTimingAdvanceDegrees: timings.max(),
            sampleCount: timings.count,
            evidence: EngineCombustionEvidence.ignitionMarginDescriptor(sampleCount: timings.count)
        )
    }

    /// 上流・下流 O2 センサー揺らぎ比（標準偏差比）を算出します。
    ///
    /// 責務: 同一信号種別（電圧優先、次いで等価比）の上下流標準偏差比を求め、未取得時は `nil` を返します。
    private func analyzeOxygenFluctuation(
        preparedSessions: [PreparedSession]
    ) -> EngineCombustionAnalysisResult.OxygenSensorFluctuationObservation? {
        let voltagePairs = collectO2Values(
            from: preparedSessions,
            upstreamRequests: [OBDPIDRequest(service: 0x01, pid: 0x14), OBDPIDRequest(service: 0x01, pid: 0x18)],
            downstreamRequests: [OBDPIDRequest(service: 0x01, pid: 0x15), OBDPIDRequest(service: 0x01, pid: 0x19)]
        )
        if let result = buildO2Observation(
            signalKind: .voltage,
            upstream: voltagePairs.upstream,
            downstream: voltagePairs.downstream,
            usedPIDs: voltagePairs.usedPIDs
        ) {
            return result
        }
        let ratioPairs = collectO2Values(
            from: preparedSessions,
            upstreamRequests: [OBDPIDRequest(service: 0x01, pid: 0x24), OBDPIDRequest(service: 0x01, pid: 0x34)],
            downstreamRequests: [OBDPIDRequest(service: 0x01, pid: 0x25), OBDPIDRequest(service: 0x01, pid: 0x35)]
        )
        return buildO2Observation(
            signalKind: .equivalenceRatio,
            upstream: ratioPairs.upstream,
            downstream: ratioPairs.downstream,
            usedPIDs: ratioPairs.usedPIDs
        )
    }

    /// 指定した上流・下流 O2 PID 群から有効値と使用 PID 参照を収集します。
    ///
    /// 責務: 全セッションから上下流それぞれの数値列と実際に使われた PID 一覧を取り出します。
    private func collectO2Values(
        from sessions: [PreparedSession],
        upstreamRequests: [OBDPIDRequest],
        downstreamRequests: [OBDPIDRequest]
    ) -> (upstream: [Double], downstream: [Double], usedPIDs: [CalculationEvidenceDescriptor.PIDReference]) {
        var upstream: [Double] = []
        var downstream: [Double] = []
        var found: Set<OBDPIDRequest> = []

        for session in sessions {
            for req in upstreamRequests {
                let vals = session.series.values(for: req)
                if !vals.isEmpty { upstream.append(contentsOf: vals); found.insert(req) }
            }
            for req in downstreamRequests {
                let vals = session.series.values(for: req)
                if !vals.isEmpty { downstream.append(contentsOf: vals); found.insert(req) }
            }
        }
        let orderedPIDs = (upstreamRequests + downstreamRequests)
            .filter { found.contains($0) }
            .map {
                CalculationEvidenceDescriptor.PIDReference(
                    request: $0,
                    label: String(format: "obd.pid.%02X.%02X.name", $0.service, $0.pid)
                )
            }
        return (upstream, downstream, orderedPIDs)
    }

    /// 上下流 O2 数値列から揺らぎ比観察モデルを構築します。
    ///
    /// 責務: 上下流ともに 2 点以上かつ上流標準偏差が正の場合のみ揺らぎ比と算出根拠を返します。
    private func buildO2Observation(
        signalKind: EngineCombustionAnalysisResult.OxygenSensorFluctuationObservation.SignalKind,
        upstream: [Double],
        downstream: [Double],
        usedPIDs: [CalculationEvidenceDescriptor.PIDReference]
    ) -> EngineCombustionAnalysisResult.OxygenSensorFluctuationObservation? {
        guard let upStd = AnalysisTelemetrySeries.sampleStandardDeviation(of: upstream),
              let downStd = AnalysisTelemetrySeries.sampleStandardDeviation(of: downstream),
              upStd > 1e-6 else {
            return nil
        }
        return EngineCombustionAnalysisResult.OxygenSensorFluctuationObservation(
            signalKind: signalKind,
            upstreamStandardDeviation: upStd,
            downstreamStandardDeviation: downStd,
            fluctuationRatio: downStd / upStd,
            upstreamSampleCount: upstream.count,
            downstreamSampleCount: downstream.count,
            evidence: EngineCombustionEvidence.o2FluctuationDescriptor(
                signalKind: signalKind,
                usedPIDs: usedPIDs,
                sampleCount: min(upstream.count, downstream.count)
            )
        )
    }

    /// 指定時刻のアクセル／スロットル開度が指定上限以下かを判定します。
    ///
    /// 責務: ペダル `01/49`、相対スロットル `01/45`、絶対スロットル `01/11` の順に参照し、全未取得時は `nil` を返します。
    private func checkOpeningWithin(
        at date: Date,
        in series: AnalysisTelemetrySeries,
        pedalLimit: Double,
        absThrottleLimit: Double
    ) -> (matched: Bool?, usedPID: OBDPIDRequest?) {
        let pedalReq = OBDPIDRequest(service: 0x01, pid: 0x49)
        if let pedal = series.nearestValue(for: pedalReq, around: date) {
            return (pedal <= pedalLimit, pedalReq)
        }
        let relReq = OBDPIDRequest(service: 0x01, pid: 0x45)
        if let relThrottle = series.nearestValue(for: relReq, around: date) {
            return (relThrottle <= pedalLimit, relReq)
        }
        let absReq = OBDPIDRequest(service: 0x01, pid: 0x11)
        if let absThrottle = series.nearestValue(for: absReq, around: date) {
            return (absThrottle <= absThrottleLimit, absReq)
        }
        return (nil, nil)
    }
}
