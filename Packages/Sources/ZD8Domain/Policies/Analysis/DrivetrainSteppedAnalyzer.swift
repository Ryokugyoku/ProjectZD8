import Foundation

/// 有段トランスミッション解析（ギア段滞在集計・確定シフト回数・算出根拠生成）を行う内部計算器です。
nonisolated enum DrivetrainSteppedAnalyzer {
    /// ギア段割り当ての内部結果です。
    private struct GearAssignmentOutcome {
        let assignments: [Int]
        let referenceRatios: [Double]
        let ratioSource: DrivetrainSteppedAnalysisResult.RatioSource
        let limitations: [String]
    }

    /// ギア段別の集計累積器です。
    private struct GearBucket {
        var windowCount: Int = 0
        var rpmSum: Double = 0
        var minRPM: Double = .infinity
        var maxRPM: Double = -.infinity
    }

    private static let maxContinuousGapBuckets = 4

    /// 有段モードのギア段別集計および確定シフト回数を構築します。
    ///
    /// 責務: 理論比マッチまたは自動クラスタにより各 0.5 秒ウィンドウへギア段を割り当て、滞在指標を集計します。
    static func buildSteppedResult(
        windows: [DrivetrainTransmissionClassifier.RatioWindow],
        profile: TransmissionAnalysisProfile?,
        classification: DrivetrainTransmissionClassifier.ClassificationOutcome
    ) -> DrivetrainSteppedAnalysisResult? {
        guard !windows.isEmpty else { return nil }
        let assigned = assignGears(
            windows: windows,
            profile: profile,
            peakCentersLog: classification.peakCentersLog
        )
        let summaries = summarizeGears(
            windows: windows,
            assignments: assigned.assignments,
            referenceRatios: assigned.referenceRatios,
            isConfigured: assigned.ratioSource == .configuredGearRatios
        )
        let shiftCount = countConfirmedShifts(windows: windows, gearNumbers: assigned.assignments)
        let totalDuration = Double(windows.count) * DrivetrainTransmissionClassifier.windowDurationSeconds
        let shiftsPerMinute = totalDuration > 0 ? Double(shiftCount) / (totalDuration / 60.0) : nil
        let evidence = makeEvidence(
            windowCount: windows.count,
            ratioSource: assigned.ratioSource,
            limitations: classification.limitations + assigned.limitations
        )
        return DrivetrainSteppedAnalysisResult(
            gearSummaries: summaries,
            totalShiftCount: shiftCount,
            shiftsPerMinute: shiftsPerMinute,
            ratioSource: assigned.ratioSource,
            evidence: evidence
        )
    }

    /// 各ウィンドウに対して 1 始まりのギア段番号を割り当てます。
    ///
    /// 責務: 理論ギア比と駆動諸元が揃っていれば最近傍マッチ、不足時はクラスタ中心順位で段数を決定します。
    private static func assignGears(
        windows: [DrivetrainTransmissionClassifier.RatioWindow],
        profile: TransmissionAnalysisProfile?,
        peakCentersLog: [Double]
    ) -> GearAssignmentOutcome {
        let configuredRatios = (profile?.gearRatios ?? []).filter { $0.isFinite && $0 > 0 }
        let hasGeometry = DrivetrainTransmissionClassifier.hasCompleteDriveGeometry(profile)

        if !configuredRatios.isEmpty, hasGeometry {
            let gearNumbers = windows.map { window in
                nearestConfiguredGear(
                    estimatedGearRatio: window.estimatedGearRatio ?? 0,
                    configuredRatios: configuredRatios
                )
            }
            return GearAssignmentOutcome(
                assignments: gearNumbers,
                referenceRatios: configuredRatios,
                ratioSource: .configuredGearRatios,
                limitations: []
            )
        }

        let centersLog = resolvedClusterCentersLog(windows: windows, peakCentersLog: peakCentersLog)
        let referenceRatios = centersLog.map { exp($0) }
        let gearNumbers = windows.map { window in
            nearestClusterGear(speedPer1000RPM: window.speedPer1000RPM, centersLog: centersLog)
        }
        var limitations: [String] = []
        if !configuredRatios.isEmpty && !hasGeometry {
            limitations.append("ファイナル比またはタイヤ外周長が未設定のため、理論ギア比ではなく実測比クラスタ順位で段数を推定しています。")
        } else if configuredRatios.isEmpty {
            limitations.append("ギア比配列が未設定のため、実測された速度/回転数比のピーク順位（1速〜）として段数を割り当てています。")
        }
        return GearAssignmentOutcome(
            assignments: gearNumbers,
            referenceRatios: referenceRatios,
            ratioSource: .clusteredPeaks,
            limitations: limitations
        )
    }

    /// 換算ギア比に最も近い設定ギア比の段番号（1 始まり）を返します。
    ///
    /// 責務: 対数距離最小基準で設定ギア比配列から最近傍段を選出します。
    private static func nearestConfiguredGear(
        estimatedGearRatio: Double,
        configuredRatios: [Double]
    ) -> Int {
        let safeEstimated = max(estimatedGearRatio, 1e-6)
        var bestIndex = 0
        var bestDistance = Double.infinity
        for (index, ratio) in configuredRatios.enumerated() {
            let distance = abs(log(safeEstimated) - log(ratio))
            if distance < bestDistance {
                bestDistance = distance
                bestIndex = index
            }
        }
        return bestIndex + 1
    }

    /// 速度/回転数比に最も近いクラスタ中心の段番号（1 始まり）を返します。
    ///
    /// 責務: 自動検出されたクラスタ中心対数比との距離が最小の段を返します。
    private static func nearestClusterGear(
        speedPer1000RPM: Double,
        centersLog: [Double]
    ) -> Int {
        let targetLog = log(max(speedPer1000RPM, 1e-6))
        var bestIndex = 0
        var bestDistance = Double.infinity
        for (index, center) in centersLog.enumerated() {
            let distance = abs(targetLog - center)
            if distance < bestDistance {
                bestDistance = distance
                bestIndex = index
            }
        }
        return bestIndex + 1
    }

    /// 自動クラスタ用の対数比中心配列を解決します。
    ///
    /// 責務: ピーク検出結果が空の場合でも中央値による最低 1 クラスタを確保します。
    private static func resolvedClusterCentersLog(
        windows: [DrivetrainTransmissionClassifier.RatioWindow],
        peakCentersLog: [Double]
    ) -> [Double] {
        if !peakCentersLog.isEmpty {
            return peakCentersLog
        }
        let sortedLogs = windows.map { log($0.speedPer1000RPM) }.sorted()
        let medianLog = TelemetryMetricStatistics.quantile(sortedLogs, ratio: 0.5)
        return [medianLog]
    }

    /// ギア段ごとの滞在時間・比率・RPM 統計を組み立てます。
    ///
    /// 責務: 実測ウィンドウが 1 件以上存在する各ギア段について統計を集約し、段数昇順に整列します。
    private static func summarizeGears(
        windows: [DrivetrainTransmissionClassifier.RatioWindow],
        assignments: [Int],
        referenceRatios: [Double],
        isConfigured: Bool
    ) -> [DrivetrainGearSummary] {
        var buckets: [Int: GearBucket] = [:]
        for (window, gear) in zip(windows, assignments) {
            var bucket = buckets[gear, default: GearBucket()]
            bucket.windowCount += 1
            bucket.rpmSum += window.rpm
            bucket.minRPM = min(bucket.minRPM, window.rpm)
            bucket.maxRPM = max(bucket.maxRPM, window.rpm)
            buckets[gear] = bucket
        }
        let totalWindows = max(1, windows.count)
        let windowSeconds = DrivetrainTransmissionClassifier.windowDurationSeconds
        return buckets.keys.sorted().compactMap { gear in
            guard let bucket = buckets[gear], bucket.windowCount > 0 else { return nil }
            let ratioIndex = gear - 1
            let refRatio = referenceRatios.indices.contains(ratioIndex) ? referenceRatios[ratioIndex] : 0
            return DrivetrainGearSummary(
                gearNumber: gear,
                referenceRatio: refRatio,
                isConfiguredGearRatio: isConfigured,
                durationSeconds: Double(bucket.windowCount) * windowSeconds,
                usageRatio: Double(bucket.windowCount) / Double(totalWindows),
                averageRPM: bucket.rpmSum / Double(bucket.windowCount),
                minimumRPM: bucket.minRPM,
                maximumRPM: bucket.maxRPM,
                windowCount: bucket.windowCount
            )
        }
    }

    /// 連続 2 ウィンドウ以上の維持を条件に確定シフト回数を計数します。
    ///
    /// 責務: 単発 0.5 秒ウィンドウのノイズ遷移を除外しつつ、連続区間内のギア段変化を数えます。
    private static func countConfirmedShifts(
        windows: [DrivetrainTransmissionClassifier.RatioWindow],
        gearNumbers: [Int]
    ) -> Int {
        guard windows.count >= 2 else { return 0 }
        var shifts = 0
        var lastSession: Int?
        var lastBucket = 0
        var confirmedGear: Int?
        var candidateGear: Int?
        var candidateStreak = 0

        for (window, gear) in zip(windows, gearNumbers) {
            let isContinuous = lastSession == window.sessionIndex && (window.bucketIndex - lastBucket) <= maxContinuousGapBuckets
            lastSession = window.sessionIndex
            lastBucket = window.bucketIndex
            if !isContinuous || confirmedGear == nil {
                confirmedGear = gear
                candidateGear = nil
                candidateStreak = 0
                continue
            }
            if gear == confirmedGear {
                candidateGear = nil
                candidateStreak = 0
                continue
            }
            candidateStreak = (candidateGear == gear) ? (candidateStreak + 1) : 1
            candidateGear = gear
            if candidateStreak >= 2 {
                shifts += 1
                confirmedGear = gear
                candidateGear = nil
                candidateStreak = 0
            }
        }
        return shifts
    }

    /// 有段解析の算出根拠記述モデルを生成します。
    ///
    /// 責務: 使用 PID、抽出条件、算出式、しきい値、サンプル数、限界事項を透明にまとめます。
    private static func makeEvidence(
        windowCount: Int,
        ratioSource: DrivetrainSteppedAnalysisResult.RatioSource,
        limitations: [String]
    ) -> CalculationEvidenceDescriptor {
        let formula = ratioSource == .configuredGearRatios
            ? "gear_ratio = (rpm * 60 * tire_circ) / (speed_kmh * 1000 * final_drive)"
            : "speed_per_1000rpm = (speed_kmh / rpm) * 1000"
        return CalculationEvidenceDescriptor(
            title: "analysis.drivetrain.stepped.evidence.title",
            usedPIDs: [
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x0C), label: "obd.pid.01.0C.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x0D), label: "obd.pid.01.0D.name")
            ],
            usedWeatherMetrics: [],
            extractionConditions: [
                "0.5秒ウィンドウ単位で有効回転数と車速を集約",
                "停止・アイドリング・極低速（rpm < 400 または 車速 < 5 km/h）を除外",
                "同一ギア段が連続 2 ウィンドウ（1.0秒）以上続いた遷移を確定シフトとして計数"
            ],
            formulaExpression: formula,
            referenceThresholds: [
                .init(label: "最小有効回転数", valueText: "400 rpm"),
                .init(label: "最小有効車速", valueText: "5.0 km/h"),
                .init(label: "シフト確定連続幅", valueText: "1.0 s (2 windows)")
            ],
            sampleCount: windowCount,
            limitations: limitations + [
                "クラッチ断続・トルコンスリップ中の過渡ウィンドウでは実測比が一時的に中間値へずれる場合があります。"
            ]
        )
    }
}
