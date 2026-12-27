import Foundation

/// GPS 位置・標高サンプルから Haversine 距離・累積獲得標高・登坂勾配比率を算出する内部計算器です。
nonisolated enum DrivingBehaviorElevationAnalyzer {
    /// 単一セッションの標高・距離・GPS 速度解析結果です。
    struct SessionElevationSummary: Equatable, Sendable {
        let hasValidElevation: Bool
        let horizontalDistanceMeters: Double
        let steepUphillDistanceMeters: Double
        let elevationGainMeters: Double
        let elevationLossMeters: Double
        let gpsSpeedTotalSeconds: Double
        let gpsLowSpeedSeconds: Double
    }

    private static let earthRadiusMeters: Double = 6_371_000.0
    private static let maxVerticalAccuracyMeters: Double = 25.0
    private static let minimumElevationSegmentMeters: Double = 20.0
    private static let elevationDeadbandMeters: Double = 1.5

    /// 単一セッションの `SessionElevationSpeedSample` 列から標高・勾配・距離要約を算出します。
    ///
    /// 責務: 20m 以上の水平移動区間単位で標高差と勾配を評価し、GPS ジッターの影響を抑えた登坂比率を求めます。
    static func analyze(
        samples: [SessionElevationSpeedSample],
        steepUphillGradePercent: Double,
        lowSpeedThresholdKmh: Double
    ) -> SessionElevationSummary {
        guard !samples.isEmpty else {
            return SessionElevationSummary(
                hasValidElevation: false,
                horizontalDistanceMeters: 0,
                steepUphillDistanceMeters: 0,
                elevationGainMeters: 0,
                elevationLossMeters: 0,
                gpsSpeedTotalSeconds: 0,
                gpsLowSpeedSeconds: 0
            )
        }
        let sorted = samples.sorted {
            $0.observedAt != $1.observedAt ? $0.observedAt < $1.observedAt : $0.sequence < $1.sequence
        }
        let distanceStats = accumulateDistanceAndElevation(
            samples: sorted,
            steepUphillGradePercent: steepUphillGradePercent
        )
        let speedStats = accumulateGPSSpeed(
            samples: sorted,
            lowSpeedThresholdKmh: lowSpeedThresholdKmh
        )
        return SessionElevationSummary(
            hasValidElevation: distanceStats.hasValidElevation,
            horizontalDistanceMeters: distanceStats.horizontalDistance,
            steepUphillDistanceMeters: distanceStats.steepUphillDistance,
            elevationGainMeters: distanceStats.gain,
            elevationLossMeters: distanceStats.loss,
            gpsSpeedTotalSeconds: speedStats.totalSeconds,
            gpsLowSpeedSeconds: speedStats.lowSpeedSeconds
        )
    }

    /// Haversine 公式により 2 地点間の地表距離（m）を算出します。
    ///
    /// 責務: 緯度・経度から水平移動距離（m）を正確に計算します。
    static func haversineMeters(
        lat1: Double,
        lon1: Double,
        lat2: Double,
        lon2: Double
    ) -> Double {
        let dLat = (lat2 - lat1) * .pi / 180.0
        let dLon = (lon2 - lon1) * .pi / 180.0
        let rLat1 = lat1 * .pi / 180.0
        let rLat2 = lat2 * .pi / 180.0
        let sinLat = sin(dLat * 0.5)
        let sinLon = sin(dLon * 0.5)
        let a = sinLat * sinLat + cos(rLat1) * cos(rLat2) * sinLon * sinLon
        let c = 2.0 * atan2(sqrt(max(0, a)), sqrt(max(0, 1.0 - a)))
        let meters = earthRadiusMeters * c
        return meters.isFinite ? meters : 0
    }

    /// 距離・獲得標高・下降標高・急勾配距離を累積します。
    ///
    /// 責務: 垂直精度条件を満たす点を使い 20m 区間ごとに勾配判定します。
    private static func accumulateDistanceAndElevation(
        samples: [SessionElevationSpeedSample],
        steepUphillGradePercent: Double
    ) -> (hasValidElevation: Bool, horizontalDistance: Double, steepUphillDistance: Double, gain: Double, loss: Double) {
        var stats = ElevationSegmentState()
        if let first = samples.first, isReliableElevation(first) {
            stats.anchorAltitude = first.altitudeMeters
            stats.hasValidElevation = true
        }
        for idx in 1..<samples.count {
            let prev = samples[idx - 1]
            let curr = samples[idx]
            let stepMeters = haversineMeters(
                lat1: prev.latitude, lon1: prev.longitude,
                lat2: curr.latitude, lon2: curr.longitude
            )
            stats.totalDistance += stepMeters
            stats.segmentDistance += stepMeters
            updateElevationSegment(
                sample: curr,
                steepUphillGradePercent: steepUphillGradePercent,
                into: &stats
            )
        }
        return (
            stats.hasValidElevation,
            stats.totalDistance,
            stats.steepUphillDistance,
            stats.gain,
            stats.loss
        )
    }

    /// 標高累積の作業状態です。
    private struct ElevationSegmentState {
        var hasValidElevation = false
        var totalDistance = 0.0
        var steepUphillDistance = 0.0
        var gain = 0.0
        var loss = 0.0
        var anchorAltitude: Double?
        var segmentDistance = 0.0
    }

    /// 20m 区間の到達時に標高変化と急勾配距離を更新します。
    ///
    /// 責務: 垂直精度条件の確認・アンカー設定・20m 到達時の勾配および獲得標高加算を行います。
    private static func updateElevationSegment(
        sample: SessionElevationSpeedSample,
        steepUphillGradePercent: Double,
        into stats: inout ElevationSegmentState
    ) {
        guard isReliableElevation(sample), let currAlt = sample.altitudeMeters else { return }
        stats.hasValidElevation = true
        guard let anchor = stats.anchorAltitude else {
            stats.anchorAltitude = currAlt
            stats.segmentDistance = 0
            return
        }
        guard stats.segmentDistance >= minimumElevationSegmentMeters else { return }
        let deltaAlt = currAlt - anchor
        let gradePercent = (deltaAlt / stats.segmentDistance) * 100.0
        if deltaAlt >= elevationDeadbandMeters { stats.gain += deltaAlt }
        if -deltaAlt >= elevationDeadbandMeters { stats.loss += -deltaAlt }
        if gradePercent >= steepUphillGradePercent { stats.steepUphillDistance += stats.segmentDistance }
        stats.anchorAltitude = currAlt
        stats.segmentDistance = 0
    }

    /// GPS 速度サンプルから総計測時間と低速滞在時間を積分します。
    ///
    /// 責務: OBD 車速不在時のフォールバック用に `AdaptiveTelemetryGapPolicy` に基づき GPS 対地速度の時間重みを集計します。
    private static func accumulateGPSSpeed(
        samples: [SessionElevationSpeedSample],
        lowSpeedThresholdKmh: Double
    ) -> (totalSeconds: Double, lowSpeedSeconds: Double) {
        guard samples.count >= 2 else { return (0, 0) }
        let (durations, _) = AdaptiveTelemetryGapPolicy.reliableDurations(
            timestamps: samples.map(\.observedAt),
            profile: .highFrequencyControl
        )
        var total = 0.0
        var low = 0.0
        for idx in 1..<samples.count {
            let dt = durations[idx - 1]
            guard dt > 0 else { continue }
            let prev = samples[idx - 1]
            let curr = samples[idx]
            guard let speedMps = curr.speedMetersPerSecond ?? prev.speedMetersPerSecond else { continue }
            total += dt
            if speedMps * 3.6 < lowSpeedThresholdKmh {
                low += dt
            }
        }
        return (total, low)
    }

    /// サンプルの標高値および垂直精度が勾配解析に適しているかを判定します。
    ///
    /// 責務: 標高欠損および垂直精度 25m 超の粗い測位点を除外します。
    private static func isReliableElevation(_ sample: SessionElevationSpeedSample) -> Bool {
        guard let altitude = sample.altitudeMeters,
              let accuracy = sample.verticalAccuracyMeters else {
            return false
        }
        return altitude.isFinite && accuracy.isFinite && accuracy <= maxVerticalAccuracyMeters
    }
}
