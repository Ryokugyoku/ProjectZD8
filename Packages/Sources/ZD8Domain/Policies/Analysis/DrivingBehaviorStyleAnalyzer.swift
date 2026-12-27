import Foundation

/// 速度微分ベースの急加減速・定速巡航・高回転/高負荷・低速滞在を算出する内部計算器です。
nonisolated enum DrivingBehaviorStyleAnalyzer {
    /// 全セッション合算のテレメトリ走行スタイル中間集計です。
    struct TelemetryStyleAggregate {
        var totalDurationSeconds: Double = 0
        var speedMeasuredDurationSeconds: Double = 0
        var lowSpeedDurationSeconds: Double = 0
        var idleDurationSeconds: Double = 0
        var steadyCruiseDurationSeconds: Double = 0
        var movingDurationSeconds: Double = 0
        var movingSpeedTimeSum: Double = 0
        var maxSpeedKmh: Double?
        var speedSampleCount: Int = 0

        var rpmMeasuredDurationSeconds: Double = 0
        var highRPMDurationSeconds: Double = 0
        var rpmValues: [Double] = []
        var rpmSampleCount: Int = 0

        var loadMeasuredDurationSeconds: Double = 0
        var highLoadDurationSeconds: Double = 0
        var loadSampleCount: Int = 0

        var highRPMOrLoadMeasuredDurationSeconds: Double = 0
        var highRPMOrLoadDurationSeconds: Double = 0

        var harshAccelerationCount: Int = 0
        var harshBrakingCount: Int = 0
        var speedIntegratedDistanceKm: Double = 0
    }

    private struct TimeBucket {
        var rpmSum: Double = 0
        var rpmCount: Int = 0
        var loadSum: Double = 0
        var loadCount: Int = 0
    }

    private static let speedRequest = OBDPIDRequest(service: 0x01, pid: 0x0D)
    private static let rpmRequest = OBDPIDRequest(service: 0x01, pid: 0x0C)
    private static let loadRequest = OBDPIDRequest(service: 0x01, pid: 0x04)
    private static let harshEventCooldownSeconds: Double = 2.0

    /// 複数セッションから運転スタイルおよび負荷・速度帯滞在時間を集計します。
    ///
    /// 責務: 速度微分・時間積分・1秒バケット統合により、急加減速・巡航・低速・高回転/高負荷を算出します。
    static func analyze(
        sessions: [DrivingBehaviorSessionInput],
        configuration: DrivingBehaviorAnalysisConfiguration
    ) -> TelemetryStyleAggregate {
        var aggregate = TelemetryStyleAggregate()
        for session in sessions {
            let sessionDuration = resolveSessionDurationSeconds(session: session)
            aggregate.totalDurationSeconds += sessionDuration
            accumulateSpeedMetrics(
                samples: extractValidSamples(request: speedRequest, in: session.telemetrySamples),
                configuration: configuration,
                into: &aggregate
            )
            accumulateRPMAndLoad(
                session: session,
                configuration: configuration,
                into: &aggregate
            )
        }
        return aggregate
    }

    /// 集計結果と総距離から公開用 `DrivingStyleProfile` を構築します。
    ///
    /// 責務: 100 km あたり発生頻度・各比率・p95 回転数・算出根拠記述を生成します。
    static func buildProfile(
        from aggregate: TelemetryStyleAggregate,
        totalDistanceKilometers: Double,
        configuration: DrivingBehaviorAnalysisConfiguration
    ) -> DrivingStyleProfile {
        let accelPer100Km = totalDistanceKilometers > 0.1
            ? (Double(aggregate.harshAccelerationCount) / totalDistanceKilometers) * 100.0
            : nil
        let brakePer100Km = totalDistanceKilometers > 0.1
            ? (Double(aggregate.harshBrakingCount) / totalDistanceKilometers) * 100.0
            : nil
        let steadyRatio = aggregate.speedMeasuredDurationSeconds > 0
            ? aggregate.steadyCruiseDurationSeconds / aggregate.speedMeasuredDurationSeconds
            : nil
        let highRPMRatio = aggregate.rpmMeasuredDurationSeconds > 0
            ? aggregate.highRPMDurationSeconds / aggregate.rpmMeasuredDurationSeconds
            : nil
        let sortedRPM = aggregate.rpmValues.sorted()
        let averageRPM = sortedRPM.isEmpty ? nil : sortedRPM.reduce(0, +) / Double(sortedRPM.count)
        let p95RPM = sortedRPM.isEmpty ? nil : TelemetryMetricStatistics.quantile(sortedRPM, ratio: 0.95)
        let baseDuration = aggregate.speedMeasuredDurationSeconds > 0
            ? aggregate.speedMeasuredDurationSeconds
            : aggregate.totalDurationSeconds
        let idleRatio = baseDuration > 0 ? aggregate.idleDurationSeconds / baseDuration : nil
        let avgSpeed = aggregate.movingDurationSeconds > 0
            ? aggregate.movingSpeedTimeSum / aggregate.movingDurationSeconds
            : nil

        let evidence = makeStyleEvidence(
            aggregate: aggregate,
            totalDistanceKilometers: totalDistanceKilometers,
            configuration: configuration
        )
        return DrivingStyleProfile(
            harshAccelerationCount: aggregate.harshAccelerationCount,
            harshBrakingCount: aggregate.harshBrakingCount,
            harshAccelerationPer100Km: accelPer100Km,
            harshBrakingPer100Km: brakePer100Km,
            steadyCruiseRatio: steadyRatio,
            steadyCruiseDurationSeconds: aggregate.steadyCruiseDurationSeconds,
            highRPMUsageRatio: highRPMRatio,
            averageDrivingRPM: averageRPM,
            p95DrivingRPM: p95RPM,
            idleDurationSeconds: aggregate.idleDurationSeconds,
            idleRatio: idleRatio,
            averageSpeedKilometersPerHour: avgSpeed,
            maximumSpeedKilometersPerHour: aggregate.maxSpeedKmh,
            evidence: evidence
        )
    }

    /// 車速時系列から急加速・急減速・定速巡航・低速・アイドリング・移動速度を集計します。
    ///
    /// 責務: 速度微分および時間積分を用いて、サンプリング間隔の揺れに強い車速統計を算出します。
    private static func accumulateSpeedMetrics(
        samples: [(observedAt: Date, sequence: Int64, value: Double)],
        configuration: DrivingBehaviorAnalysisConfiguration,
        into aggregate: inout TelemetryStyleAggregate
    ) {
        guard !samples.isEmpty else { return }
        aggregate.speedSampleCount += samples.count
        let sessionMax = samples.map(\.value).max()
        if let sessionMax {
            aggregate.maxSpeedKmh = max(aggregate.maxSpeedKmh ?? sessionMax, sessionMax)
        }
        guard samples.count >= 2 else { return }

        let (durations, _) = AdaptiveTelemetryGapPolicy.reliableDurations(
            timestamps: samples.map(\.observedAt),
            profile: .highFrequencyControl
        )
        var lastHarshAccelAt: Date?
        var lastHarshBrakeAt: Date?
        for idx in 1..<samples.count {
            let dt = durations[idx - 1]
            guard dt > 0 else { continue }
            let prev = samples[idx - 1]
            let curr = samples[idx]
            let rawDt = curr.observedAt.timeIntervalSince(prev.observedAt)

            let avgSpeedKmh = (prev.value + curr.value) * 0.5
            aggregate.speedMeasuredDurationSeconds += dt
            aggregate.speedIntegratedDistanceKm += (avgSpeedKmh / 3600.0) * dt
            if avgSpeedKmh < configuration.lowSpeedThresholdKilometersPerHour {
                aggregate.lowSpeedDurationSeconds += dt
            }
            if avgSpeedKmh < 3.0 {
                aggregate.idleDurationSeconds += dt
            } else if avgSpeedKmh >= 5.0 {
                aggregate.movingDurationSeconds += dt
                aggregate.movingSpeedTimeSum += avgSpeedKmh * dt
            }
            evaluateDerivativeEvents(
                prev: prev,
                curr: curr,
                rawDt: rawDt,
                dt: dt,
                configuration: configuration,
                lastHarshAccelAt: &lastHarshAccelAt,
                lastHarshBrakeAt: &lastHarshBrakeAt,
                into: &aggregate
            )
        }
    }

    /// 隣接車速サンプル間の加速度から急加減速イベントおよび定速巡航時間を判定します。
    ///
    /// 責務: 有効な微分間隔（0.2〜3.0 秒）かつクールダウン 2.0 秒で急加減速を計数します。
    private static func evaluateDerivativeEvents(
        prev: (observedAt: Date, sequence: Int64, value: Double),
        curr: (observedAt: Date, sequence: Int64, value: Double),
        rawDt: Double,
        dt: Double,
        configuration: DrivingBehaviorAnalysisConfiguration,
        lastHarshAccelAt: inout Date?,
        lastHarshBrakeAt: inout Date?,
        into aggregate: inout TelemetryStyleAggregate
    ) {
        guard rawDt >= 0.2, rawDt <= 3.0 else { return }
        let accelMps2 = ((curr.value - prev.value) / 3.6) / rawDt
        let avgSpeedKmh = (prev.value + curr.value) * 0.5
        if avgSpeedKmh >= configuration.steadyCruiseMinimumSpeedKmh,
           abs(accelMps2) <= configuration.steadyCruiseMaxAccelerationMagnitude {
            aggregate.steadyCruiseDurationSeconds += dt
        }
        if accelMps2 >= configuration.harshAccelerationThresholdMetersPerSecondSquared {
            let cooled = lastHarshAccelAt.map { curr.observedAt.timeIntervalSince($0) >= harshEventCooldownSeconds } ?? true
            if cooled {
                aggregate.harshAccelerationCount += 1
                lastHarshAccelAt = curr.observedAt
            }
        } else if accelMps2 <= -configuration.harshBrakingThresholdMetersPerSecondSquared {
            let cooled = lastHarshBrakeAt.map { curr.observedAt.timeIntervalSince($0) >= harshEventCooldownSeconds } ?? true
            if cooled {
                aggregate.harshBrakingCount += 1
                lastHarshBrakeAt = curr.observedAt
            }
        }
    }

    /// 回転数とエンジン負荷を 1 秒バケット統合して滞在時間を集計します。
    ///
    /// 責務: 回転数単独・負荷単独・いずれか超過（OR）の時間比率を正確に算出します。
    private static func accumulateRPMAndLoad(
        session: DrivingBehaviorSessionInput,
        configuration: DrivingBehaviorAnalysisConfiguration,
        into aggregate: inout TelemetryStyleAggregate
    ) {
        let rpmSamples = extractValidSamples(request: rpmRequest, in: session.telemetrySamples)
        let loadSamples = extractValidSamples(request: loadRequest, in: session.telemetrySamples)
        aggregate.rpmSampleCount += rpmSamples.count
        aggregate.loadSampleCount += loadSamples.count
        aggregate.rpmValues.append(contentsOf: rpmSamples.map(\.value))

        let buckets = buildTimeBuckets(
            startedAt: session.startedAt,
            rpmSamples: rpmSamples,
            loadSamples: loadSamples
        )
        integrateTimeBuckets(
            buckets: buckets,
            configuration: configuration,
            into: &aggregate
        )
    }

    /// 回転数と負荷サンプルを 1 秒単位の時間バケットへ集約します。
    ///
    /// 責務: 開始時刻基準で各秒バケットの回転数・負荷合計と件数をまとめます。
    private static func buildTimeBuckets(
        startedAt: Date,
        rpmSamples: [(observedAt: Date, sequence: Int64, value: Double)],
        loadSamples: [(observedAt: Date, sequence: Int64, value: Double)]
    ) -> [Int: TimeBucket] {
        var buckets: [Int: TimeBucket] = [:]
        for sample in rpmSamples {
            let sec = Int(floor(sample.observedAt.timeIntervalSince(startedAt)))
            buckets[sec, default: TimeBucket()].rpmSum += sample.value
            buckets[sec, default: TimeBucket()].rpmCount += 1
        }
        for sample in loadSamples {
            let sec = Int(floor(sample.observedAt.timeIntervalSince(startedAt)))
            buckets[sec, default: TimeBucket()].loadSum += sample.value
            buckets[sec, default: TimeBucket()].loadCount += 1
        }
        return buckets
    }

    /// 1 秒バケット辞書を走査して高回転・高負荷滞在時間を合算します。
    ///
    /// 責務: `AdaptiveTelemetryGapPolicy`（`.highFrequencyControl`）に基づき真の通信途絶を除外して滞在時間を集計します。
    private static func integrateTimeBuckets(
        buckets: [Int: TimeBucket],
        configuration: DrivingBehaviorAnalysisConfiguration,
        into aggregate: inout TelemetryStyleAggregate
    ) {
        let sortedSecs = buckets.keys.sorted()
        guard !sortedSecs.isEmpty else { return }
        let bucketDates = sortedSecs.map { Date(timeIntervalSinceReferenceDate: TimeInterval($0)) }
        let (durations, _) = AdaptiveTelemetryGapPolicy.reliableDurations(
            timestamps: bucketDates,
            profile: .highFrequencyControl
        )
        for idx in sortedSecs.indices {
            let sec = sortedSecs[idx]
            guard let bucket = buckets[sec] else { continue }
            let dt = idx + 1 < sortedSecs.count ? durations[idx] : 1.0
            integrateSingleTimeBucket(
                bucket: bucket,
                dt: dt,
                configuration: configuration,
                into: &aggregate
            )
        }
    }

    /// 単一の 1 秒バケットについて回転数・負荷・OR 条件の滞在時間を加算します。
    ///
    /// 責務: 個別バケットのしきい値判定と継続時間積算を行います。
    private static func integrateSingleTimeBucket(
        bucket: TimeBucket,
        dt: Double,
        configuration: DrivingBehaviorAnalysisConfiguration,
        into aggregate: inout TelemetryStyleAggregate
    ) {
        let isHighRPM = isBucketHighRPM(bucket: bucket, threshold: configuration.highRPMThreshold)
        let isHighLoad = isBucketHighLoad(bucket: bucket, threshold: configuration.highLoadThresholdPercent)
        if bucket.rpmCount > 0 {
            aggregate.rpmMeasuredDurationSeconds += dt
            if isHighRPM { aggregate.highRPMDurationSeconds += dt }
        }
        if bucket.loadCount > 0 {
            aggregate.loadMeasuredDurationSeconds += dt
            if isHighLoad { aggregate.highLoadDurationSeconds += dt }
        }
        aggregate.highRPMOrLoadMeasuredDurationSeconds += dt
        if isHighRPM || isHighLoad {
            aggregate.highRPMOrLoadDurationSeconds += dt
        }
    }

    /// バケット内の平均回転数が高回転しきい値以上かを判定します。
    ///
    /// 責務: 回転数サンプル有無を確認しつつ高回転判定を行います。
    private static func isBucketHighRPM(bucket: TimeBucket, threshold: Double) -> Bool {
        bucket.rpmCount > 0 && (bucket.rpmSum / Double(bucket.rpmCount)) >= threshold
    }

    /// バケット内の平均負荷が高負荷しきい値以上かを判定します。
    ///
    /// 責務: 負荷サンプル有無を確認しつつ高負荷判定を行います。
    private static func isBucketHighLoad(bucket: TimeBucket, threshold: Double) -> Bool {
        bucket.loadCount > 0 && (bucket.loadSum / Double(bucket.loadCount)) >= threshold
    }

    /// セッションの総計測時間（秒）を確定日時またはサンプル範囲から解決します。
    ///
    /// 責務: `endedAt` がない場合もサンプル時刻の差から経過時間を補完します。
    private static func resolveSessionDurationSeconds(session: DrivingBehaviorSessionInput) -> Double {
        if let endedAt = session.endedAt {
            return max(0, endedAt.timeIntervalSince(session.startedAt))
        }
        let latestSample = session.telemetrySamples.map(\.observedAt).max()
        return max(0, (latestSample ?? session.startedAt).timeIntervalSince(session.startedAt))
    }

    /// 指定 PID の有効サンプルを時刻昇順に抽出します。
    ///
    /// 責務: 非有限・未デコード・範囲外サンプルを除外して整列します。
    static func extractValidSamples(
        request: OBDPIDRequest,
        in samples: [SessionTelemetrySampleInput]
    ) -> [(observedAt: Date, sequence: Int64, value: Double)] {
        DrivetrainTransmissionClassifier.extractValidSamples(request: request, in: samples)
    }

    /// 運転スタイルプロファイルの算出根拠記述モデルを生成します。
    ///
    /// 責務: 速度微分・巡航・回転数集計に使用した PID と抽出条件をまとめます。
    private static func makeStyleEvidence(
        aggregate: TelemetryStyleAggregate,
        totalDistanceKilometers: Double,
        configuration: DrivingBehaviorAnalysisConfiguration
    ) -> CalculationEvidenceDescriptor {
        var limitations = [
            "急加減速は OBD 車速（01/0D）のポーリング間隔（0.2〜3.0 秒）に基づく平均加速度であり、瞬間ピーク G とは異なる場合があります。"
        ]
        if totalDistanceKilometers <= 0.1 {
            limitations.append("有効走行距離が不足しているため、100 km あたり急加減速頻度は算出されていません。")
        }
        return CalculationEvidenceDescriptor(
            title: "analysis.driving.style.evidence.title",
            usedPIDs: [
                .init(request: speedRequest, label: "obd.pid.01.0D.name"),
                .init(request: rpmRequest, label: "obd.pid.01.0C.name")
            ],
            usedWeatherMetrics: [],
            extractionConditions: [
                "車速微分 0.2〜3.0 秒区間かつクールダウン 2.0 秒で急加速・急減速を計数",
                "車速 >= \(Int(configuration.steadyCruiseMinimumSpeedKmh)) km/h かつ "
                    + "加速度変化 <= \(String(format: "%.2f", configuration.steadyCruiseMaxAccelerationMagnitude)) m/s^2 を定速巡航として集計"
            ],
            formulaExpression: "accel_mps2 = ((v2 - v1) / 3.6) / dt",
            referenceThresholds: [
                .init(label: "急加速しきい値", valueText: String(format: ">= %.1f m/s^2", configuration.harshAccelerationThresholdMetersPerSecondSquared)),
                .init(label: "急減速しきい値", valueText: String(format: "<= -%.1f m/s^2", configuration.harshBrakingThresholdMetersPerSecondSquared)),
                .init(label: "高回転しきい値", valueText: String(format: ">= %.0f rpm", configuration.highRPMThreshold))
            ],
            sampleCount: aggregate.speedSampleCount + aggregate.rpmSampleCount,
            limitations: limitations
        )
    }
}
