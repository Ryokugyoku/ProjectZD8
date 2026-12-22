import Foundation

/// CVT モードの連続レシオ統計・張り付き比率・巡航回転数ドリフトを算出する内部計算器です。
nonisolated enum DrivetrainCVTAnalyzer {
    private static let stickingToleranceRatio: Double = 0.03
    private static let stickingMaxGapBuckets = 3
    private static let stickingMinimumWindows = 20
    private static let cruiseMinSpeedKmh: Double = 40.0
    private static let cruiseMaxSpeedKmh: Double = 110.0
    private static let cruiseSpeedDeltaMaxKmh: Double = 2.0
    private static let cruiseMinimumSamples = 6

    /// CVT モードの連続レシオ・張り付き比率・巡航回転数ドリフトを構築します。
    ///
    /// 責務: 連続レシオ範囲、一定比滞留時間、同一速度帯における巡航回転数ドリフトを計算します。
    static func buildCVTResult(
        windows: [DrivetrainTransmissionClassifier.RatioWindow],
        profile: TransmissionAnalysisProfile?,
        classification: DrivetrainTransmissionClassifier.ClassificationOutcome
    ) -> DrivetrainCVTAnalysisResult? {
        guard !windows.isEmpty else { return nil }
        let usesEffectiveRatio = DrivetrainTransmissionClassifier.hasCompleteDriveGeometry(profile)
        let ratios = windows.map { window in
            usesEffectiveRatio ? (window.estimatedGearRatio ?? window.speedPer1000RPM) : window.speedPer1000RPM
        }
        guard let minRatio = ratios.min(), let maxRatio = ratios.max() else { return nil }
        let medianRatio = TelemetryMetricStatistics.quantile(ratios.sorted(), ratio: 0.5)
        let stickingCount = countRatioStickingWindows(windows: windows, ratios: ratios)
        let stickingRatio = Double(stickingCount) / Double(windows.count)
        let stickingDuration = Double(stickingCount) * DrivetrainTransmissionClassifier.windowDurationSeconds
        let cruiseDrift = computeCruiseRPMDrift(windows: windows)
        let unitKind: DrivetrainCVTAnalysisResult.RatioUnitKind =
            usesEffectiveRatio ? .effectiveTransmissionRatio : .speedPer1000RPM
        let evidence = makeEvidence(
            sampleCount: windows.count,
            unitKind: unitKind,
            hasCruiseDrift: cruiseDrift != nil,
            limitations: classification.limitations
        )
        return DrivetrainCVTAnalysisResult(
            minimumRatio: minRatio,
            maximumRatio: maxRatio,
            medianRatio: medianRatio,
            ratioUnitKind: unitKind,
            ratioStickingRatio: stickingRatio,
            ratioStickingDurationSeconds: stickingDuration,
            cruiseRPMDrift: cruiseDrift,
            evidence: evidence
        )
    }

    /// 一定レシオ帯（アンカー比 ±3%）へ連続 10 秒以上滞留したウィンドウ数を数えます。
    ///
    /// 責務: 連続する 0.5 秒ウィンドウの比変動を監視し、長時間張り付き区間の合算長を求めます。
    private static func countRatioStickingWindows(
        windows: [DrivetrainTransmissionClassifier.RatioWindow],
        ratios: [Double]
    ) -> Int {
        guard !windows.isEmpty else { return 0 }
        var totalSticking = 0
        var runLength = 0
        var anchorRatio = ratios[0]
        var lastSession: Int?
        var lastBucket = 0

        for (window, ratio) in zip(windows, ratios) {
            let isContinuous = lastSession == window.sessionIndex
                && (window.bucketIndex - lastBucket) <= stickingMaxGapBuckets
            let isWithinBand = anchorRatio > 0
                && abs(ratio - anchorRatio) / anchorRatio <= stickingToleranceRatio
            if isContinuous && isWithinBand {
                runLength += 1
            } else {
                if runLength >= stickingMinimumWindows {
                    totalSticking += runLength
                }
                runLength = 1
                anchorRatio = ratio
            }
            lastSession = window.sessionIndex
            lastBucket = window.bucketIndex
        }
        if runLength >= stickingMinimumWindows {
            totalSticking += runLength
        }
        return totalSticking
    }

    /// 同一速度帯の定速巡航区間を抽出し、前回比較およびセッション内回転数ドリフトを算出します。
    ///
    /// 責務: 40〜110 km/h の安定巡航帯から最頻帯を選び、過去比較差分と経時傾きを求めます。
    private static func computeCruiseRPMDrift(
        windows: [DrivetrainTransmissionClassifier.RatioWindow]
    ) -> DrivetrainCVTAnalysisResult.CruiseRPMDrift? {
        let byBand = groupCruiseWindowsByBand(windows)
        guard let targetBand = selectDominantBand(in: byBand) else {
            return nil
        }
        let bandWindows = byBand[targetBand] ?? []
        let bySession = Dictionary(grouping: bandWindows, by: \.sessionIndex)
        guard let latestSessionIndex = bySession.keys.max(),
              let latestWindows = bySession[latestSessionIndex],
              latestWindows.count >= cruiseMinimumSamples else {
            return nil
        }
        let currentMedian = TelemetryMetricStatistics.quantile(latestWindows.map(\.rpm).sorted(), ratio: 0.5)
        let previousMedian = findPreviousSessionMedianRPM(
            bySession: bySession,
            before: latestSessionIndex
        )
        let previousDelta = previousMedian.map { currentMedian - $0 }
        let intraDelta = computeIntraSessionDeltaRPM(windows: latestWindows)
        let slopePerHour = computeSlopeRPMPerHour(windows: latestWindows)
        let lowerKmh = Double(targetBand * 10)
        return DrivetrainCVTAnalysisResult.CruiseRPMDrift(
            speedBandLowerKmh: lowerKmh,
            speedBandUpperKmh: lowerKmh + 10.0,
            sampleCount: latestWindows.count,
            currentMedianRPM: currentMedian,
            previousMedianRPM: previousMedian,
            previousComparisonDeltaRPM: previousDelta,
            intraSessionDeltaRPM: intraDelta,
            intraSessionSlopeRPMPerHour: slopePerHour
        )
    }

    /// 連続巡航条件を満たすウィンドウを 10 km/h 刻み速度帯へ分類します。
    ///
    /// 責務: 加減速の少ない 40〜110 km/h 区間の定速ウィンドウだけを速度帯ごとに収集します。
    private static func groupCruiseWindowsByBand(
        _ windows: [DrivetrainTransmissionClassifier.RatioWindow]
    ) -> [Int: [DrivetrainTransmissionClassifier.RatioWindow]] {
        guard windows.count >= 2 else { return [:] }
        var grouped: [Int: [DrivetrainTransmissionClassifier.RatioWindow]] = [:]
        for idx in 1..<windows.count {
            let prev = windows[idx - 1]
            let curr = windows[idx]
            guard prev.sessionIndex == curr.sessionIndex,
                  (curr.bucketIndex - prev.bucketIndex) <= 2,
                  abs(curr.speedKmh - prev.speedKmh) <= cruiseSpeedDeltaMaxKmh,
                  curr.speedKmh >= cruiseMinSpeedKmh,
                  curr.speedKmh < cruiseMaxSpeedKmh else {
                continue
            }
            let band = Int(floor(curr.speedKmh / 10.0))
            grouped[band, default: []].append(curr)
        }
        return grouped
    }

    /// 十分なサンプル数を持つ速度帯の中から最新セッション優先で代表速度帯を選出します。
    ///
    /// 責務: 最新セッションに 6 件以上ある帯の中で合計サンプル数が最大の 10 km/h 帯を返します。
    private static func selectDominantBand(
        in byBand: [Int: [DrivetrainTransmissionClassifier.RatioWindow]]
    ) -> Int? {
        let latestSession = byBand.values.flatMap { $0 }.map(\.sessionIndex).max()
        guard let latestSession else { return nil }
        let eligible = byBand.filter { _, items in
            items.filter { $0.sessionIndex == latestSession }.count >= cruiseMinimumSamples
        }
        return eligible.max { lhs, rhs in
            if lhs.value.count != rhs.value.count {
                return lhs.value.count < rhs.value.count
            }
            return lhs.key < rhs.key
        }?.key
    }

    /// 直近の過去セッションから同一速度帯の中央値回転数を取得します。
    ///
    /// 責務: 比較可能な最小サンプル数を満たす直近過去セッションの中央値を返します。
    private static func findPreviousSessionMedianRPM(
        bySession: [Int: [DrivetrainTransmissionClassifier.RatioWindow]],
        before latestSessionIndex: Int
    ) -> Double? {
        let previousIndex = bySession.keys
            .filter { $0 < latestSessionIndex && (bySession[$0]?.count ?? 0) >= cruiseMinimumSamples }
            .max()
        guard let previousIndex, let previousWindows = bySession[previousIndex] else {
            return nil
        }
        return TelemetryMetricStatistics.quantile(previousWindows.map(\.rpm).sorted(), ratio: 0.5)
    }

    /// 単一セッション内における前半と後半の巡航回転数中央値差（後半 - 前半）を算出します。
    ///
    /// 責務: 同一セッション内の経時変化（上昇・下降傾向）を前後比較で算出します。
    private static func computeIntraSessionDeltaRPM(
        windows: [DrivetrainTransmissionClassifier.RatioWindow]
    ) -> Double? {
        guard windows.count >= cruiseMinimumSamples else { return nil }
        let half = windows.count / 2
        let firstHalf = windows.prefix(half).map(\.rpm).sorted()
        let secondHalf = windows.suffix(windows.count - half).map(\.rpm).sorted()
        guard !firstHalf.isEmpty, !secondHalf.isEmpty else { return nil }
        let firstMedian = TelemetryMetricStatistics.quantile(firstHalf, ratio: 0.5)
        let secondMedian = TelemetryMetricStatistics.quantile(secondHalf, ratio: 0.5)
        return secondMedian - firstMedian
    }

    /// 単一セッション内の定速巡航ウィンドウから時間あたり回転数傾き（rpm/h）を算出します。
    ///
    /// 責務: 最小二乗法により経時回転数トレンドを算出します。
    private static func computeSlopeRPMPerHour(
        windows: [DrivetrainTransmissionClassifier.RatioWindow]
    ) -> Double? {
        guard windows.count >= cruiseMinimumSamples, let firstDate = windows.first?.observedAt else {
            return nil
        }
        let points = windows.map { (hours: $0.observedAt.timeIntervalSince(firstDate) / 3600.0, rpm: $0.rpm) }
        guard let maxHours = points.map(\.hours).max(), maxHours >= (10.0 / 3600.0) else {
            return nil
        }
        let count = Double(points.count)
        let meanX = points.reduce(0.0) { $0 + $1.hours } / count
        let meanY = points.reduce(0.0) { $0 + $1.rpm } / count
        var numerator = 0.0
        var denominator = 0.0
        for point in points {
            let dx = point.hours - meanX
            numerator += dx * (point.rpm - meanY)
            denominator += dx * dx
        }
        guard denominator > 1e-12 else { return nil }
        let slope = numerator / denominator
        return slope.isFinite ? slope : nil
    }

    /// CVT 解析の算出根拠記述モデルを生成します。
    ///
    /// 責務: 使用 PID、抽出条件、算出式、しきい値、サンプル数、限界事項を整理します。
    private static func makeEvidence(
        sampleCount: Int,
        unitKind: DrivetrainCVTAnalysisResult.RatioUnitKind,
        hasCruiseDrift: Bool,
        limitations: [String]
    ) -> CalculationEvidenceDescriptor {
        let formula = unitKind == .effectiveTransmissionRatio
            ? "total_ratio = (rpm * 60 * tire_circ) / (speed_kmh * 1000 * final_drive)"
            : "speed_per_1000rpm = (speed_kmh / rpm) * 1000"
        var allLimitations = limitations
        if unitKind == .speedPer1000RPM {
            allLimitations.append("ファイナル比またはタイヤ外周長が未設定のため、1000 rpm あたり車速を連続レシオ指標としています。")
        }
        if !hasCruiseDrift {
            allLimitations.append("40〜110 km/h の定速巡航ウィンドウが 6 件未満のため、巡航回転数ドリフトは算出されていません。")
        }
        allLimitations.append("登坂負荷・エアコン負荷・暖機進行による定常回転数差は外部負荷補正なしの実測値として提示しています。")
        return CalculationEvidenceDescriptor(
            title: "analysis.drivetrain.cvt.evidence.title",
            usedPIDs: [
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x0C), label: "obd.pid.01.0C.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x0D), label: "obd.pid.01.0D.name")
            ],
            usedWeatherMetrics: [],
            extractionConditions: [
                "0.5秒ウィンドウ単位で有効回転数と車速を集約（rpm >= 400, 車速 >= 5 km/h）",
                "基準比 ±3% 以内に連続 10.0秒（20 ウィンドウ）以上滞留した割合を張り付き比率として計上",
                "車速 40〜110 km/h・速度変動 2 km/h 以内の連続定速区間を 10 km/h 帯ごとに比較"
            ],
            formulaExpression: formula,
            referenceThresholds: [
                .init(label: "張り付き許容帯域", valueText: "±3.0%"),
                .init(label: "張り付き最小連続時間", valueText: "10.0 s"),
                .init(label: "定速巡航速度変動上限", valueText: "±2.0 km/h")
            ],
            sampleCount: sampleCount,
            limitations: allLimitations
        )
    }
}
