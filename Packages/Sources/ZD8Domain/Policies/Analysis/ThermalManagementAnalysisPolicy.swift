import Foundation

/// 熱マネジメント系統（油温熱負荷・未暖気走行・冷却リカバリー・巡航水温安定帯）の物理解析ポリシーです。
nonisolated public struct ThermalManagementAnalysisPolicy: Sendable {
    /// 時系列索引と開始時刻を束ねた内部表現です。
    private struct PreparedSession {
        let startedAt: Date
        let series: AnalysisTelemetrySeries
    }

    /// 油温 3 帯域の累積統計アキュムレータです。
    private struct OilThermalAccumulator {
        var allValues: [Double] = []
        var normalSec = 0.0
        var warningSec = 0.0
        var severeSec = 0.0
        var normalCount = 0
        var warningCount = 0
        var severeCount = 0
    }

    /// 未暖気イベント集計の 1 セッション分中間結果です。
    private struct ColdRunSessionSummary {
        var events = 0
        var duration = 0.0
        var maxRPM: Double?
        var maxLoad: Double?
        var evaluatedCount = 0
        var matchedCount = 0
        var usedCoolantFallback = false
    }

    /// ポリシーを初期化します。
    ///
    /// 責務: 決定論的な熱マネジメント解析ポリシーを生成します。
    public init() {}

    private static let coldRunHighRPM: Double = 3_500.0
    private static let coldRunHighLoadPercent: Double = 60.0
    private static let maxContinuousEventGapSeconds: TimeInterval = 10.0
    private static let cruiseMinSpeedKmh: Double = 40.0
    private static let cruiseWarmupElapsedSeconds: TimeInterval = 300.0
    private static let cruiseWarmupCoolantCelsius: Double = 75.0
    private static let cruiseOvercoolingUpperCelsius: Double = 78.0
    private static let cruiseElevatedLowerCelsius: Double = 100.0
    private static let cruiseWideFluctuationStdDevCelsius: Double = 5.0

    /// 複数セッションのテレメトリから熱マネジメント解析を実行します。
    ///
    /// 責務: 油温熱負荷（`01/5C` 不在時は `nil`）・未暖気走行・冷却リカバリー・巡航水温安定帯を算出します。
    /// - Parameters:
    ///   - sessions: 対象車両のセッション入力配列。
    ///   - oilProfile: 車両設定に基づくオイル熱負荷しきい値（未指定時は `.standard`）。
    /// - Returns: 算出根拠付きの熱マネジメント解析結果。
    public func analyze(
        sessions: [ThermalManagementSessionInput],
        oilProfile: OilThermalThresholdProfile = .standard
    ) -> ThermalManagementAnalysisResult {
        let profile = normalizedProfile(oilProfile)
        let sorted = sessions.sorted { lhs, rhs in
            if lhs.startedAt != rhs.startedAt { return lhs.startedAt < rhs.startedAt }
            return (lhs.sessionID?.rawValue.uuidString ?? "") < (rhs.sessionID?.rawValue.uuidString ?? "")
        }
        let prepared = sorted.map {
            PreparedSession(startedAt: $0.startedAt, series: AnalysisTelemetrySeries(samples: $0.samples))
        }
        return ThermalManagementAnalysisResult(
            analyzedSessionCount: prepared.count,
            appliedProfile: profile,
            oilThermalLoad: analyzeOilThermalLoad(preparedSessions: prepared, profile: profile),
            coldRunStress: analyzeColdRunStress(preparedSessions: prepared, profile: profile),
            coolingRecovery: ThermalCoolingRecoveryPolicy().analyze(
                seriesList: prepared.map(\.series),
                warningOilTemp: profile.warningTemperatureCelsius
            ),
            cruiseCoolantStability: analyzeCruiseCoolantStability(preparedSessions: prepared)
        )
    }

    /// 単一セッションの入力から熱マネジメント解析を実行する簡易インターフェースです。
    ///
    /// 責務: 1 セッション分のサンプルとオイルプロファイルを `analyze(sessions:oilProfile:)` へ委譲します。
    /// - Parameters:
    ///   - samples: デコード済み PID サンプル入力配列。
    ///   - startedAt: セッション開始日時（省略時はサンプルの最古日時、空時は Unix エポック）。
    ///   - endedAt: セッション終了日時。
    ///   - sessionID: 接続セッション識別子（任意）。
    ///   - oilProfile: 適用するオイル熱負荷プロファイル。
    /// - Returns: 算出根拠付きの熱マネジメント解析結果。
    public func analyze(
        samples: [SessionTelemetrySampleInput],
        startedAt: Date? = nil,
        endedAt: Date? = nil,
        sessionID: ConnectionSessionID? = nil,
        oilProfile: OilThermalThresholdProfile = .standard
    ) -> ThermalManagementAnalysisResult {
        let resolvedStartedAt = startedAt ?? samples.map(\.observedAt).min() ?? Date(timeIntervalSince1970: 0)
        return analyze(
            sessions: [
                ThermalManagementSessionInput(
                    sessionID: sessionID,
                    startedAt: resolvedStartedAt,
                    endedAt: endedAt,
                    samples: samples
                )
            ],
            oilProfile: oilProfile
        )
    }

    /// カスタムしきい値の大小不整合を安全に正規化します。
    ///
    /// 責務: 注意温度と高負荷温度の逆転を防ぎ、有限な温度しきい値を保証します。
    private func normalizedProfile(_ profile: OilThermalThresholdProfile) -> OilThermalThresholdProfile {
        let fallback = OilThermalThresholdProfile.standard
        let warnRaw = profile.warningTemperatureCelsius.isFinite ? profile.warningTemperatureCelsius : fallback.warningTemperatureCelsius
        let severeRaw = profile.severeTemperatureCelsius.isFinite ? profile.severeTemperatureCelsius : fallback.severeTemperatureCelsius
        let coldRaw = profile.coldRunThresholdCelsius.isFinite ? profile.coldRunThresholdCelsius : fallback.coldRunThresholdCelsius
        return OilThermalThresholdProfile(
            warningTemperatureCelsius: min(warnRaw, severeRaw),
            severeTemperatureCelsius: max(warnRaw, severeRaw),
            coldRunThresholdCelsius: coldRaw,
            sourcePresetKind: profile.sourcePresetKind
        )
    }

    /// 油温（`01/5C`）の帯別滞在時間・比率・累積熱負荷指数を算出します。
    ///
    /// 責務: `01/5C` 未取得時は `nil` とし、取得時は 3 帯域集計と 0〜100 の客観的熱負荷指数を返します。
    private func analyzeOilThermalLoad(
        preparedSessions: [PreparedSession],
        profile: OilThermalThresholdProfile
    ) -> ThermalManagementAnalysisResult.OilThermalLoadObservation? {
        let oilReq = OBDPIDRequest(service: 0x01, pid: 0x5C)
        var acc = OilThermalAccumulator()
        for session in preparedSessions {
            accumulateOilThermal(points: session.series.samples(for: oilReq), profile: profile, into: &acc)
        }
        guard let maxTemp = acc.allValues.max(),
              let avgTemp = AnalysisTelemetrySeries.mean(of: acc.allValues) else {
            return nil
        }

        let totalDuration = acc.normalSec + acc.warningSec + acc.severeSec
        let totalCount = Double(max(1, acc.allValues.count))
        let normalRatio = totalDuration > 0 ? acc.normalSec / totalDuration : Double(acc.normalCount) / totalCount
        let warningRatio = totalDuration > 0 ? acc.warningSec / totalDuration : Double(acc.warningCount) / totalCount
        let severeRatio = totalDuration > 0 ? acc.severeSec / totalDuration : Double(acc.severeCount) / totalCount

        let ratioScore = min(100.0, warningRatio * 40.0 + severeRatio * 100.0)
        let span = max(1.0, (profile.severeTemperatureCelsius - profile.warningTemperatureCelsius) + 10.0)
        let peakScore = min(100.0, max(0.0, (maxTemp - profile.warningTemperatureCelsius) / span) * 100.0)
        let heatLoadIndex = min(100.0, max(0.0, ratioScore * 0.65 + peakScore * 0.35))

        return ThermalManagementAnalysisResult.OilThermalLoadObservation(
            warningTemperatureCelsius: profile.warningTemperatureCelsius,
            severeTemperatureCelsius: profile.severeTemperatureCelsius,
            normalDurationSeconds: acc.normalSec,
            warningDurationSeconds: acc.warningSec,
            severeDurationSeconds: acc.severeSec,
            totalObservedDurationSeconds: totalDuration,
            normalRatio: normalRatio,
            warningRatio: warningRatio,
            severeRatio: severeRatio,
            maximumOilTemperatureCelsius: maxTemp,
            averageOilTemperatureCelsius: avgTemp,
            cumulativeHeatLoadIndex: heatLoadIndex,
            sampleCount: acc.allValues.count,
            evidence: ThermalManagementEvidence.oilThermalLoadDescriptor(
                profile: profile,
                sampleCount: acc.allValues.count
            )
        )
    }

    /// 1 セッションの油温時系列を 3 帯域へ積算します。
    ///
    /// 責務: 信頼区間秒数およびサンプル件数を通常・注意・高負荷帯へ振り分けます。
    private func accumulateOilThermal(
        points: [SessionTelemetrySampleInput],
        profile: OilThermalThresholdProfile,
        into acc: inout OilThermalAccumulator
    ) {
        guard !points.isEmpty else { return }
        let durations = AnalysisTelemetrySeries.reliableDurations(for: points)
        for (index, sample) in points.enumerated() {
            guard let temp = sample.value else { continue }
            acc.allValues.append(temp)
            let dt = durations[index]
            if temp >= profile.severeTemperatureCelsius {
                acc.severeSec += dt; acc.severeCount += 1
            } else if temp >= profile.warningTemperatureCelsius {
                acc.warningSec += dt; acc.warningCount += 1
            } else {
                acc.normalSec += dt; acc.normalCount += 1
            }
        }
    }

    /// 未暖気状態での高回転／高負荷イベントを集計します。
    ///
    /// 責務: `coldRunThresholdCelsius` 未満での 3500 rpm 以上または負荷 60% 以上の回数・時間・最大回転を算出します。
    private func analyzeColdRunStress(
        preparedSessions: [PreparedSession],
        profile: OilThermalThresholdProfile
    ) -> ThermalManagementAnalysisResult.ColdRunStressObservation {
        var total = ColdRunSessionSummary()
        for session in preparedSessions {
            let partial = evaluateSessionColdRun(series: session.series, threshold: profile.coldRunThresholdCelsius)
            total.events += partial.events
            total.duration += partial.duration
            total.evaluatedCount += partial.evaluatedCount
            total.matchedCount += partial.matchedCount
            if partial.usedCoolantFallback { total.usedCoolantFallback = true }
            if let rpm = partial.maxRPM { total.maxRPM = max(total.maxRPM ?? rpm, rpm) }
            if let load = partial.maxLoad { total.maxLoad = max(total.maxLoad ?? load, load) }
        }
        return ThermalManagementAnalysisResult.ColdRunStressObservation(
            coldRunThresholdCelsius: profile.coldRunThresholdCelsius,
            eventCount: total.events,
            totalDurationSeconds: total.duration,
            maximumEngineSpeedRPM: total.maxRPM,
            maximumEngineLoadPercent: total.maxLoad,
            sampleCount: total.evaluatedCount,
            matchedSampleCount: total.matchedCount,
            evidence: ThermalManagementEvidence.coldRunStressDescriptor(
                thresholdCelsius: profile.coldRunThresholdCelsius,
                evaluatedCount: total.evaluatedCount,
                usedCoolantFallback: total.usedCoolantFallback
            )
        )
    }

    /// 1 セッション内の未暖気高回転／高負荷イベントを集計します。
    ///
    /// 責務: 回転数（不在時は負荷）時系列に沿って連続イベント回数・累積時間・ピーク値を求めます。
    private func evaluateSessionColdRun(
        series: AnalysisTelemetrySeries,
        threshold: Double
    ) -> ColdRunSessionSummary {
        let rpms = series.samples(for: OBDPIDRequest(service: 0x01, pid: 0x0C))
        let loads = series.samples(for: OBDPIDRequest(service: 0x01, pid: 0x04))
        let anchors = rpms.isEmpty ? loads : rpms
        var summary = ColdRunSessionSummary()
        var lastMatchedAt: Date?

        for anchor in anchors {
            recordColdRunAnchor(
                anchor: anchor,
                usesLoadAsAnchor: rpms.isEmpty,
                series: series,
                threshold: threshold,
                summary: &summary,
                lastMatchedAt: &lastMatchedAt
            )
        }
        return summary
    }

    /// 1 件のアンカー時点における未暖気負荷条件を評価して中間集計を更新します。
    ///
    /// 責務: 温度解決・高負荷判定・連続イベント間隔の加算を行います。
    private func recordColdRunAnchor(
        anchor: SessionTelemetrySampleInput,
        usesLoadAsAnchor: Bool,
        series: AnalysisTelemetrySeries,
        threshold: Double,
        summary: inout ColdRunSessionSummary,
        lastMatchedAt: inout Date?
    ) {
        guard let resolved = resolveColdRunTemperature(series: series, at: anchor.observedAt) else { return }
        if resolved.isFallback { summary.usedCoolantFallback = true }
        let rpm = usesLoadAsAnchor ? nil : anchor.value
        let load = usesLoadAsAnchor
            ? anchor.value
            : series.nearestValue(for: OBDPIDRequest(service: 0x01, pid: 0x04), around: anchor.observedAt)
        summary.evaluatedCount += 1

        guard resolved.temperature < threshold && isColdRunHighStress(rpm: rpm, load: load) else {
            lastMatchedAt = nil
            return
        }
        appendColdRunMatch(
            observedAt: anchor.observedAt,
            rpm: rpm,
            load: load,
            summary: &summary,
            lastMatchedAt: &lastMatchedAt
        )
    }

    /// 条件に一致した未暖気ストレスサンプルを中間集計へ加算します。
    ///
    /// 責務: ピーク回転/負荷の更新と連続イベント回数・滞在時間の加算を行います。
    private func appendColdRunMatch(
        observedAt: Date,
        rpm: Double?,
        load: Double?,
        summary: inout ColdRunSessionSummary,
        lastMatchedAt: inout Date?
    ) {
        summary.matchedCount += 1
        if let rpm { summary.maxRPM = max(summary.maxRPM ?? rpm, rpm) }
        if let load { summary.maxLoad = max(summary.maxLoad ?? load, load) }
        if let prev = lastMatchedAt,
           observedAt.timeIntervalSince(prev) >= 0,
           observedAt.timeIntervalSince(prev) <= Self.maxContinuousEventGapSeconds {
            summary.duration += observedAt.timeIntervalSince(prev)
        } else {
            summary.events += 1
        }
        lastMatchedAt = observedAt
    }

    /// 高回転または高負荷のしきい値超過を判定します。
    ///
    /// 責務: 未暖気時のストレス負荷基準（3500 rpm 以上または負荷 60% 以上）を判定します。
    private func isColdRunHighStress(rpm: Double?, load: Double?) -> Bool {
        if let rpm, rpm >= Self.coldRunHighRPM { return true }
        if let load, load >= Self.coldRunHighLoadPercent { return true }
        return false
    }

    /// 未暖気判定用の温度（油温優先、不在時水温フォールバック）を解決します。
    ///
    /// 責務: `01/5C` を優先参照し、未取得時のみ `01/05` を代替温度として返します。
    private func resolveColdRunTemperature(
        series: AnalysisTelemetrySeries,
        at date: Date
    ) -> (temperature: Double, isFallback: Bool)? {
        if let oil = series.nearestValue(for: OBDPIDRequest(service: 0x01, pid: 0x5C), around: date) {
            return (oil, false)
        }
        if let coolant = series.nearestValue(for: OBDPIDRequest(service: 0x01, pid: 0x05), around: date) {
            return (coolant, true)
        }
        return nil
    }

    /// 巡航時の冷却水温安定帯（平均・標準偏差・傾向区分）を算出します。
    ///
    /// 責務: 暖気後または 5 分以上走行後の車速 40 km/h 以上区間から水温安定性と過冷却・高温傾向を観察します。
    private func analyzeCruiseCoolantStability(
        preparedSessions: [PreparedSession]
    ) -> ThermalManagementAnalysisResult.CruiseCoolantStabilityObservation {
        let cruiseCoolants = preparedSessions.flatMap(collectSessionCruiseCoolants)
        let avg = AnalysisTelemetrySeries.mean(of: cruiseCoolants)
        let stdDev = AnalysisTelemetrySeries.sampleStandardDeviation(of: cruiseCoolants)
        let tendency = classifyCruiseTendency(
            average: avg,
            standardDeviation: stdDev,
            sampleCount: cruiseCoolants.count
        )
        return ThermalManagementAnalysisResult.CruiseCoolantStabilityObservation(
            averageCoolantCelsius: avg,
            standardDeviationCoolantCelsius: stdDev,
            minimumCoolantCelsius: cruiseCoolants.min(),
            maximumCoolantCelsius: cruiseCoolants.max(),
            tendency: tendency,
            sampleCount: cruiseCoolants.count,
            evidence: ThermalManagementEvidence.cruiseCoolantDescriptor(sampleCount: cruiseCoolants.count)
        )
    }

    /// 1 セッションから巡航条件に一致する冷却水温値を抽出します。
    ///
    /// 責務: 車速 ≥ 40 km/h かつ（水温 75°C 到達後または開始 300 秒経過後）の水温列を返します。
    private func collectSessionCruiseCoolants(session: PreparedSession) -> [Double] {
        let coolants = session.series.samples(for: OBDPIDRequest(service: 0x01, pid: 0x05))
        let speedReq = OBDPIDRequest(service: 0x01, pid: 0x0D)
        guard !coolants.isEmpty else { return [] }

        var values: [Double] = []
        var reachedWarmup = false
        for sample in coolants {
            guard let coolant = sample.value else { continue }
            if coolant >= Self.cruiseWarmupCoolantCelsius { reachedWarmup = true }
            let elapsed = sample.observedAt.timeIntervalSince(session.startedAt)
            guard reachedWarmup || elapsed >= Self.cruiseWarmupElapsedSeconds else { continue }
            if let speed = session.series.nearestValue(for: speedReq, around: sample.observedAt),
               speed >= Self.cruiseMinSpeedKmh {
                values.append(coolant)
            }
        }
        return values
    }

    /// 巡航時水温の平均・標準偏差から客観的傾向区分を判定します。
    ///
    /// 責務: 過冷却傾向・安定帯・高温傾向・変動幅拡大を診断断定語なしで分類します。
    private func classifyCruiseTendency(
        average: Double?,
        standardDeviation: Double?,
        sampleCount: Int
    ) -> ThermalManagementAnalysisResult.CruiseCoolantTendency {
        guard sampleCount >= 1, let average else { return .insufficientData }
        if average < Self.cruiseOvercoolingUpperCelsius { return .overcoolingTendency }
        if average > Self.cruiseElevatedLowerCelsius { return .elevatedTemperatureTendency }
        if let standardDeviation, standardDeviation >= Self.cruiseWideFluctuationStdDevCelsius {
            return .wideFluctuation
        }
        return .stableBand
    }
}
