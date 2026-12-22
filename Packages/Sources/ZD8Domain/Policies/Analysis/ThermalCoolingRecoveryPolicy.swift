import Foundation

/// 高負荷・高温後の負荷低下時における水温・油温の冷却リカバリー速度を算出するポリシーです。
nonisolated public struct ThermalCoolingRecoveryPolicy: Sendable {
    /// 1 回の冷却リカバリー区間統計です。
    private struct RecoveryEpisode {
        let coolantDropRate: Double?
        let oilDropRate: Double?
        let sampleCount: Int
    }

    /// 冷却リカバリー抽出の追跡状態です。
    private struct RecoveryTracker {
        var armed = false
        var startSample: SessionTelemetrySampleInput?
        var lastSample: SessionTelemetrySampleInput?
        var startOil: Double?
        var lastOil: Double?
        var activeCount = 0
        var episodes: [RecoveryEpisode] = []
    }

    private static let triggerLoadPercent: Double = 60.0
    private static let triggerRPM: Double = 3_500.0
    private static let triggerCoolantCelsius: Double = 98.0
    private static let lowLoadPercent: Double = 40.0
    private static let lowRPM: Double = 2_500.0
    private static let resumeHighLoadPercent: Double = 55.0
    private static let minDurationSeconds: TimeInterval = 15.0
    private static let maxDurationSeconds: TimeInterval = 300.0
    private static let maxGapSeconds: TimeInterval = 15.0

    /// ポリシーを初期化します。
    ///
    /// 責務: 決定論的な冷却リカバリー解析ポリシーを生成します。
    public init() {}

    /// 複数セッションの時系列索引から冷却リカバリー観察結果を算出します。
    ///
    /// 責務: 各セッションの有効回復区間を抽出し、水温・油温の降下速度（°C/min）を集計します。
    /// - Parameters:
    ///   - seriesList: 時刻昇順整列済みのセッション別時系列索引配列。
    ///   - warningOilTemp: 油温トリガーに用いる注意帯下限温度（°C）。
    /// - Returns: 算出根拠付きの冷却リカバリー観察結果。
    public func analyze(
        seriesList: [AnalysisTelemetrySeries],
        warningOilTemp: Double
    ) -> ThermalManagementAnalysisResult.CoolingRecoveryObservation {
        let episodes = seriesList.flatMap {
            extractRecoveryEpisodes(series: $0, warningOilTemp: warningOilTemp)
        }
        let coolantRates = episodes.compactMap(\.coolantDropRate)
        let oilRates = episodes.compactMap(\.oilDropRate)
        let totalSamples = episodes.reduce(0) { $0 + $1.sampleCount }

        return ThermalManagementAnalysisResult.CoolingRecoveryObservation(
            recoveryEpisodeCount: episodes.count,
            averageCoolantDropRateCelsiusPerMinute: AnalysisTelemetrySeries.mean(of: coolantRates),
            maximumCoolantDropRateCelsiusPerMinute: coolantRates.max(),
            averageOilDropRateCelsiusPerMinute: AnalysisTelemetrySeries.mean(of: oilRates),
            maximumOilDropRateCelsiusPerMinute: oilRates.max(),
            sampleCount: totalSamples,
            evidence: ThermalManagementEvidence.coolingRecoveryDescriptor(
                episodeCount: episodes.count,
                sampleCount: totalSamples
            )
        )
    }

    /// 1 セッション内から冷却リカバリー区間を抽出します。
    ///
    /// 責務: 状態追跡構造体を用いて高負荷・高温後の負荷低下回復区間を順次検出します。
    private func extractRecoveryEpisodes(
        series: AnalysisTelemetrySeries,
        warningOilTemp: Double
    ) -> [RecoveryEpisode] {
        let coolants = series.samples(for: OBDPIDRequest(service: 0x01, pid: 0x05))
        let hasLoad = !series.samples(for: OBDPIDRequest(service: 0x01, pid: 0x04)).isEmpty
        let hasRPM = !series.samples(for: OBDPIDRequest(service: 0x01, pid: 0x0C)).isEmpty
        guard coolants.count >= 2, hasLoad || hasRPM else { return [] }

        var tracker = RecoveryTracker()
        for sample in coolants {
            stepRecovery(tracker: &tracker, sample: sample, series: series, warningOilTemp: warningOilTemp)
        }
        if let start = tracker.startSample, let end = tracker.lastSample,
           let ep = finalizeEpisode(start: start, end: end, tracker: tracker) {
            tracker.episodes.append(ep)
        }
        return tracker.episodes
    }

    /// 冷却リカバリー追跡状態を 1 サンプル分だけ進めます。
    ///
    /// 責務: 追跡中の完了判定と新規区間開始判定を浅い制御構造で処理します。
    private func stepRecovery(
        tracker: inout RecoveryTracker,
        sample: SessionTelemetrySampleInput,
        series: AnalysisTelemetrySeries,
        warningOilTemp: Double
    ) {
        guard let coolant = sample.value else { return }
        let load = series.nearestValue(for: OBDPIDRequest(service: 0x01, pid: 0x04), around: sample.observedAt)
        let rpm = series.nearestValue(for: OBDPIDRequest(service: 0x01, pid: 0x0C), around: sample.observedAt)
        let oil = series.nearestValue(for: OBDPIDRequest(service: 0x01, pid: 0x5C), around: sample.observedAt)

        if let start = tracker.startSample, let prev = tracker.lastSample {
            if shouldContinueRecovery(sample: sample, start: start, prev: prev, load: load, rpm: rpm) {
                tracker.lastSample = sample
                if let oil { tracker.lastOil = oil }
                tracker.activeCount += 1
                return
            }
            if let ep = finalizeEpisode(start: start, end: prev, tracker: tracker) {
                tracker.episodes.append(ep)
            }
            tracker.startSample = nil
        }

        if isRecoveryTrigger(load: load, rpm: rpm, coolant: coolant, oil: oil, warningOilTemp: warningOilTemp) {
            tracker.armed = true
        }
        if tracker.armed && isRecoveryLowLoad(load: load, rpm: rpm) {
            tracker.startSample = sample
            tracker.lastSample = sample
            tracker.startOil = oil
            tracker.lastOil = oil
            tracker.activeCount = 1
            tracker.armed = false
        }
    }

    /// 冷却リカバリー区間を継続できる条件かを判定します。
    ///
    /// 責務: 再加速していないこと、および通信空白と最大追跡時間を超えていないことを確認します。
    private func shouldContinueRecovery(
        sample: SessionTelemetrySampleInput,
        start: SessionTelemetrySampleInput,
        prev: SessionTelemetrySampleInput,
        load: Double?,
        rpm: Double?
    ) -> Bool {
        if let load, load >= Self.resumeHighLoadPercent { return false }
        if load == nil, let rpm, rpm >= Self.triggerRPM { return false }
        let gap = sample.observedAt.timeIntervalSince(prev.observedAt)
        let span = sample.observedAt.timeIntervalSince(start.observedAt)
        return gap <= Self.maxGapSeconds && span <= Self.maxDurationSeconds
    }

    /// 高負荷または高温のトリガー条件に到達したかを判定します。
    ///
    /// 責務: 負荷・回転数・水温・油温のいずれかが基準以上かを返します。
    private func isRecoveryTrigger(
        load: Double?,
        rpm: Double?,
        coolant: Double,
        oil: Double?,
        warningOilTemp: Double
    ) -> Bool {
        if let load, load >= Self.triggerLoadPercent { return true }
        if let rpm, rpm >= Self.triggerRPM { return true }
        if coolant >= Self.triggerCoolantCelsius { return true }
        if let oil, oil >= warningOilTemp { return true }
        return false
    }

    /// 負荷低下状態かを判定します。
    ///
    /// 責務: 計算負荷（不在時は回転数）が回復区間の低負荷基準を下回っているか判定します。
    private func isRecoveryLowLoad(load: Double?, rpm: Double?) -> Bool {
        if let load { return load < Self.lowLoadPercent }
        if let rpm { return rpm < Self.lowRPM }
        return false
    }

    /// 冷却リカバリー区間の始点・終点から降下速度（°C/min）を確定します。
    ///
    /// 責務: 15 秒以上の継続時間を確認し、水温・油温の降下速度を組み立てます。
    private func finalizeEpisode(
        start: SessionTelemetrySampleInput,
        end: SessionTelemetrySampleInput,
        tracker: RecoveryTracker
    ) -> RecoveryEpisode? {
        let elapsed = end.observedAt.timeIntervalSince(start.observedAt)
        guard elapsed >= Self.minDurationSeconds,
              let sCoolant = start.value,
              let eCoolant = end.value else {
            return nil
        }
        let minutes = elapsed / 60.0
        let coolantRate = (sCoolant - eCoolant) / minutes
        let oilRate: Double? = if let sOil = tracker.startOil, let eOil = tracker.lastOil {
            (sOil - eOil) / minutes
        } else {
            nil
        }
        return RecoveryEpisode(coolantDropRate: coolantRate, oilDropRate: oilRate, sampleCount: tracker.activeCount)
    }
}
