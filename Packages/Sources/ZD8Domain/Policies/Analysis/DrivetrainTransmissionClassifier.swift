import Foundation

/// 0.5 秒ウィンドウに基づく速度/回転数比の抽出および有段・CVT 自動判定を行う内部計算器です。
nonisolated enum DrivetrainTransmissionClassifier {
    /// 0.5 秒ウィンドウ単位に集約された走行サンプルです。
    struct RatioWindow: Equatable, Sendable {
        let sessionIndex: Int
        let bucketIndex: Int
        let observedAt: Date
        let speedKmh: Double
        let rpm: Double
        let speedPer1000RPM: Double
        let estimatedGearRatio: Double?
    }

    /// 自動または手動トランスミッション種別の判定結果です。
    struct ClassificationOutcome: Equatable, Sendable {
        let effectiveKind: TransmissionKindSelection
        let isConfident: Bool
        let peakCentersLog: [Double]
        let limitations: [String]
    }

    /// 対数比ヒストグラムの 1 ビンを表します。
    struct HistogramBin: Equatable, Sendable {
        let index: Int
        let count: Int
        let smoothedCount: Double
        var centerLog: Double { (Double(index) + 0.5) * logBinWidth }
    }

    /// 0.5 秒バケット内の回転数・車速累積器です。
    private struct BucketAccumulator {
        var rpmSum: Double = 0
        var rpmCount: Int = 0
        var speedSum: Double = 0
        var speedCount: Int = 0
        var latestObservedAt: Date?
    }

    private static let rpmRequest = OBDPIDRequest(service: 0x01, pid: 0x0C)
    private static let speedRequest = OBDPIDRequest(service: 0x01, pid: 0x0D)
    static let windowDurationSeconds: Double = 0.5
    private static let logBinWidth: Double = 0.04
    private static let minimumClassificationWindows = 20

    /// 複数セッションのテレメトリから有効な 0.5 秒ウィンドウ列を抽出します。
    ///
    /// 責務: 停止・極低速・非有限値・範囲外値を除外し、RPM と車速が揃った 0.5 秒ウィンドウを構築します。
    static func extractRatioWindows(
        from sessions: [DrivetrainAnalysisSessionInput],
        profile: TransmissionAnalysisProfile?
    ) -> [RatioWindow] {
        var result: [RatioWindow] = []
        for (sessionIndex, session) in sessions.enumerated() {
            let windows = extractSessionWindows(
                session: session,
                sessionIndex: sessionIndex,
                profile: profile
            )
            result.append(contentsOf: windows)
        }
        return result
    }

    /// 0.5 秒ウィンドウ分布と設定プロファイルから有段 / CVT 種別を判定します。
    ///
    /// 責務: 手動指定時はそのまま尊重し、`.auto` 時は対数比ヒストグラムのピーク集中度と谷深さから自動判定します。
    static func classifyKind(
        windows: [RatioWindow],
        profile: TransmissionAnalysisProfile?
    ) -> ClassificationOutcome {
        let configuredMode = profile?.mode ?? .auto
        let histogram = buildLogHistogram(from: windows)
        let peaks = detectIndependentPeaks(in: histogram, totalCount: windows.count)
        let peakLogs = peaks.map(\.centerLog).sorted()

        if configuredMode != .auto {
            return ClassificationOutcome(
                effectiveKind: configuredMode,
                isConfident: true,
                peakCentersLog: peakLogs,
                limitations: []
            )
        }
        return evaluateAutoClassification(
            windows: windows,
            histogram: histogram,
            peaks: peaks,
            peakLogs: peakLogs,
            profile: profile
        )
    }

    /// ファイナルギア比とタイヤ外周長が両方有効に設定されているかを判定します。
    ///
    /// 責務: 換算ギア比の算出可否を事前確認します。
    static func hasCompleteDriveGeometry(_ profile: TransmissionAnalysisProfile?) -> Bool {
        guard let profile,
              let finalDrive = profile.finalDriveRatio,
              let circumference = profile.tireCircumferenceMeters else {
            return false
        }
        return finalDrive.isFinite && circumference.isFinite && finalDrive > 0 && circumference > 0
    }

    /// 指定 PID の有効サンプルを時刻昇順に抽出します。
    ///
    /// 責務: 欠測・非有限・範囲外を除外し、時系列順に整列した点列を返します。
    static func extractValidSamples(
        request: OBDPIDRequest,
        in samples: [SessionTelemetrySampleInput]
    ) -> [(observedAt: Date, sequence: Int64, value: Double)] {
        samples.compactMap { sample in
            guard sample.request == request, sample.isDecodable,
                  let value = sample.value, value.isFinite,
                  isWithinSampleRange(sample: sample, value: value) else {
                return nil
            }
            return (sample.observedAt, sample.sequence, value)
        }.sorted { lhs, rhs in
            lhs.observedAt != rhs.observedAt ? lhs.observedAt < rhs.observedAt : lhs.sequence < rhs.sequence
        }
    }

    /// 単一セッションから有効な 0.5 秒ウィンドウ配列を抽出します。
    ///
    /// 責務: セッション開始時刻基準で 0.5 秒バケットを作り、RPM・車速の有効平均をペアリングします。
    private static func extractSessionWindows(
        session: DrivetrainAnalysisSessionInput,
        sessionIndex: Int,
        profile: TransmissionAnalysisProfile?
    ) -> [RatioWindow] {
        var buckets: [Int: BucketAccumulator] = [:]
        for sample in session.samples where sample.isDecodable {
            guard let value = sample.value, value.isFinite,
                  isWithinSampleRange(sample: sample, value: value) else {
                continue
            }
            let bucket = Int(floor(sample.observedAt.timeIntervalSince(session.startedAt) / windowDurationSeconds))
            if sample.request == rpmRequest {
                updateBucket(&buckets[bucket, default: BucketAccumulator()], rpm: value, at: sample.observedAt)
            } else if sample.request == speedRequest {
                updateBucket(&buckets[bucket, default: BucketAccumulator()], speed: value, at: sample.observedAt)
            }
        }
        return buildSortedWindows(buckets: buckets, sessionIndex: sessionIndex, profile: profile)
    }

    /// 0.5 秒バケット累積器へ回転数または車速のサンプルを加算します。
    ///
    /// 責務: バケット内の合計・件数・最新観測時刻を更新します。
    private static func updateBucket(
        _ acc: inout BucketAccumulator,
        rpm: Double? = nil,
        speed: Double? = nil,
        at date: Date
    ) {
        if let rpm {
            acc.rpmSum += rpm
            acc.rpmCount += 1
        }
        if let speed {
            acc.speedSum += speed
            acc.speedCount += 1
        }
        if let current = acc.latestObservedAt {
            if date > current { acc.latestObservedAt = date }
        } else {
            acc.latestObservedAt = date
        }
    }

    /// バケット辞書から時系列昇順かつ物理条件を満たすウィンドウ列を構築します。
    ///
    /// 責務: 停止・アイドリング・非物理的レシオを除外し、有効ウィンドウを生成します。
    private static func buildSortedWindows(
        buckets: [Int: BucketAccumulator],
        sessionIndex: Int,
        profile: TransmissionAnalysisProfile?
    ) -> [RatioWindow] {
        var windows: [RatioWindow] = []
        for bucket in buckets.keys.sorted() {
            guard let acc = buckets[bucket],
                  acc.rpmCount > 0, acc.speedCount > 0,
                  let observedAt = acc.latestObservedAt else {
                continue
            }
            let rpm = acc.rpmSum / Double(acc.rpmCount)
            let speed = acc.speedSum / Double(acc.speedCount)
            guard rpm >= 400.0, speed >= 5.0 else { continue }
            let speedPer1000 = (speed / rpm) * 1000.0
            guard speedPer1000 >= 2.0, speedPer1000 <= 120.0 else { continue }
            let gearRatio = computeEffectiveGearRatio(speedKmh: speed, rpm: rpm, profile: profile)
            windows.append(RatioWindow(
                sessionIndex: sessionIndex,
                bucketIndex: bucket,
                observedAt: observedAt,
                speedKmh: speed,
                rpm: rpm,
                speedPer1000RPM: speedPer1000,
                estimatedGearRatio: gearRatio
            ))
        }
        return windows
    }

    /// サンプル値が定義済みの上下限範囲内に収まっているかを判定します。
    ///
    /// 責務: 異常値・定義外サンプルの混入を防ぎます。
    static func isWithinSampleRange(sample: SessionTelemetrySampleInput, value: Double) -> Bool {
        if let minVal = sample.minimumValue, minVal.isFinite, value < minVal { return false }
        if let maxVal = sample.maximumValue, maxVal.isFinite, value > maxVal { return false }
        return true
    }

    /// ファイナル比とタイヤ外周長を用いて換算ギア比を算出します。
    ///
    /// 責務: 車両諸元が揃っている場合のみ物理換算された変速比を計算します。
    private static func computeEffectiveGearRatio(
        speedKmh: Double,
        rpm: Double,
        profile: TransmissionAnalysisProfile?
    ) -> Double? {
        guard hasCompleteDriveGeometry(profile),
              let finalDrive = profile?.finalDriveRatio,
              let circumference = profile?.tireCircumferenceMeters,
              speedKmh > 0 else {
            return nil
        }
        let totalRatio = (rpm * 60.0 * circumference) / (speedKmh * 1000.0)
        let gearRatio = totalRatio / finalDrive
        return gearRatio.isFinite && gearRatio > 0 ? gearRatio : nil
    }

    /// 対数比 `log(speedPer1000RPM)` の 3 点平滑化ヒストグラムを構築します。
    ///
    /// 責務: 比の乗算的対称性を保ったまま離散ピーク検出用の頻度分布を生成します。
    private static func buildLogHistogram(from windows: [RatioWindow]) -> [HistogramBin] {
        guard !windows.isEmpty else { return [] }
        var counts: [Int: Int] = [:]
        var minIndex = Int.max
        var maxIndex = Int.min
        for window in windows {
            let idx = Int(floor(log(window.speedPer1000RPM) / logBinWidth))
            counts[idx, default: 0] += 1
            minIndex = min(minIndex, idx)
            maxIndex = max(maxIndex, idx)
        }
        return (minIndex...maxIndex).map { idx in
            let current = counts[idx, default: 0]
            let prev = Double(counts[idx - 1, default: 0])
            let next = Double(counts[idx + 1, default: 0])
            let smoothed = 0.2 * prev + 0.6 * Double(current) + 0.2 * next
            return HistogramBin(index: idx, count: current, smoothedCount: smoothed)
        }
    }

    /// ヒストグラムから十分に離間した独立ピーク群を抽出します。
    ///
    /// 責務: 隣接ピークとの間隔と最小頻度条件を満たす局所極大ビンを抽出します。
    private static func detectIndependentPeaks(
        in histogram: [HistogramBin],
        totalCount: Int
    ) -> [HistogramBin] {
        guard !histogram.isEmpty, totalCount > 0 else { return [] }
        let minPeakCount = max(4, Int(Double(totalCount) * 0.06))
        let candidates = collectPeakCandidates(in: histogram, minPeakCount: minPeakCount)
        return selectSeparatedPeaks(from: candidates)
    }

    /// ヒストグラム上の局所極大候補ビンを収集します。
    ///
    /// 責務: 左右ビン以上かつ近傍サンプル数が下限以上のピーク候補を返します。
    private static func collectPeakCandidates(
        in histogram: [HistogramBin],
        minPeakCount: Int
    ) -> [HistogramBin] {
        var candidates: [HistogramBin] = []
        for position in histogram.indices {
            let current = histogram[position]
            let left = position > 0 ? histogram[position - 1].smoothedCount : 0
            let right = position + 1 < histogram.count ? histogram[position + 1].smoothedCount : 0
            if current.smoothedCount >= left,
               current.smoothedCount >= right,
               current.count >= 2,
               nearBinCount(in: histogram, position: position) >= minPeakCount {
                candidates.append(current)
            }
        }
        return candidates
    }

    /// 候補群から間隔 3 ビン以上離間した上位ピークを最大 10 件選出します。
    ///
    /// 責務: 頻度降順で距離制約を満たす独立ピークのみ採用し、インデックス昇順に並べます。
    private static func selectSeparatedPeaks(from candidates: [HistogramBin]) -> [HistogramBin] {
        let sortedByHeight = candidates.sorted { $0.smoothedCount > $1.smoothedCount }
        var selected: [HistogramBin] = []
        for candidate in sortedByHeight where selected.count < 10 {
            if selected.allSatisfy({ abs($0.index - candidate.index) >= 3 }) {
                selected.append(candidate)
            }
        }
        return selected.sorted { $0.index < $1.index }
    }

    /// 指定ビンとその前後 1 ビンの合計サンプル数を返します。
    ///
    /// 責務: 離散ピーク周辺の集中サンプル数を算出します。
    private static func nearBinCount(in histogram: [HistogramBin], position: Int) -> Int {
        let low = max(0, position - 1)
        let high = min(histogram.count - 1, position + 1)
        return (low...high).reduce(0) { $0 + histogram[$1].count }
    }

    /// `.auto` モード時に有段・CVT の自動判定を実行します。
    ///
    /// 責務: サンプル数・離散ピーク数・集中率・ピーク間の谷深さ・対数分布幅から種別を決定します。
    private static func evaluateAutoClassification(
        windows: [RatioWindow],
        histogram: [HistogramBin],
        peaks: [HistogramBin],
        peakLogs: [Double],
        profile: TransmissionAnalysisProfile?
    ) -> ClassificationOutcome {
        let hasConfiguredGears = !(profile?.gearRatios.filter { $0.isFinite && $0 > 0 }.isEmpty ?? true)
        if windows.count < minimumClassificationWindows {
            return ClassificationOutcome(
                effectiveKind: .stepped,
                isConfident: false,
                peakCentersLog: peakLogs,
                limitations: ["有効走行ウィンドウ数が \(windows.count) 件（10秒未満）のため、有段/CVTの自動判別は暫定扱いです。"]
            )
        }
        if peaks.count >= 2 {
            let concentration = peakConcentrationRatio(windows: windows, peaks: peaks)
            let hasValley = hasDistinctValleyBetweenPeaks(histogram: histogram, peaks: peaks)
            if concentration >= 0.55 && hasValley {
                return ClassificationOutcome(
                    effectiveKind: .stepped,
                    isConfident: true,
                    peakCentersLog: peakLogs,
                    limitations: []
                )
            }
            return ClassificationOutcome(
                effectiveKind: .cvt,
                isConfident: true,
                peakCentersLog: peakLogs,
                limitations: []
            )
        }
        let logSpread = computeLogIQR(windows: windows)
        if logSpread <= 0.12 {
            let fallback: TransmissionKindSelection = hasConfiguredGears ? .stepped : .cvt
            return ClassificationOutcome(
                effectiveKind: fallback,
                isConfident: false,
                peakCentersLog: peakLogs,
                limitations: ["単一速度帯中心の走行データのため、有段/CVTの自動判別根拠が限定的です。"]
            )
        }
        return ClassificationOutcome(
            effectiveKind: .cvt,
            isConfident: true,
            peakCentersLog: peakLogs,
            limitations: []
        )
    }

    /// 検出された全ピーク近傍（±1.5 ビン ≒ ±6%）へ集中しているウィンドウ割合を計算します。
    ///
    /// 責務: 離散ギア比にサンプルがシャープに集まっている度合いを評価します。
    private static func peakConcentrationRatio(
        windows: [RatioWindow],
        peaks: [HistogramBin]
    ) -> Double {
        guard !windows.isEmpty, !peaks.isEmpty else { return 0 }
        let matchedCount = windows.filter { window in
            let x = log(window.speedPer1000RPM)
            return peaks.contains { abs(x - $0.centerLog) <= (logBinWidth * 1.5) }
        }.count
        return Double(matchedCount) / Double(windows.count)
    }

    /// 隣接するピーク間に明確な頻度の谷が過半数存在するかを判定します。
    ///
    /// 責務: 連続分布（CVT）の疎な欠けによる単発の谷ではなく、複数段間に明瞭な分離があるかを検証します。
    private static func hasDistinctValleyBetweenPeaks(
        histogram: [HistogramBin],
        peaks: [HistogramBin]
    ) -> Bool {
        guard peaks.count >= 2, let baseIndex = histogram.first?.index else { return false }
        var valleyCount = 0
        let pairCount = peaks.count - 1
        for idx in 0..<pairCount {
            let startPos = max(0, peaks[idx].index - baseIndex)
            let endPos = min(histogram.count - 1, peaks[idx + 1].index - baseIndex)
            guard endPos - startPos >= 2 else { continue }
            let valley = histogram[(startPos + 1)..<endPos].map(\.smoothedCount).min() ?? Double.infinity
            let lowerPeak = min(peaks[idx].smoothedCount, peaks[idx + 1].smoothedCount)
            if lowerPeak > 0, valley / lowerPeak < 0.55 {
                valleyCount += 1
            }
        }
        return valleyCount * 2 >= pairCount
    }

    /// 対数比 `log(speedPer1000RPM)` の四分位範囲（IQR）を計算します。
    ///
    /// 責務: 単一ピーク時の連続分布の広がり幅を評価します。
    private static func computeLogIQR(windows: [RatioWindow]) -> Double {
        let sortedLogs = windows.map { log($0.speedPer1000RPM) }.sorted()
        guard !sortedLogs.isEmpty else { return 0 }
        let q1 = TelemetryMetricStatistics.quantile(sortedLogs, ratio: 0.25)
        let q3 = TelemetryMetricStatistics.quantile(sortedLogs, ratio: 0.75)
        return max(0, q3 - q1)
    }
}
