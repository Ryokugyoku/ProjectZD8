import Foundation

/// 有効かつ時刻整列された単一セッションの OBD-II テレメトリ時系列索引です。
nonisolated public struct AnalysisTelemetrySeries: Equatable, Sendable {
    /// 疎サンプルを起点として密サンプルと結合した 1 組の観測ペアです。
    nonisolated public struct JoinedSamplePair: Equatable, Sendable {
        /// 起点となった疎サンプルの観測時刻です。
        public let observedAt: Date
        /// 疎サンプル側の有効数値です。
        public let sparseValue: Double
        /// 許容窓内で最近傍結合された密サンプル側の有効数値です。
        public let denseValue: Double

        /// 結合サンプルペアを生成します。
        ///
        /// 責務: 疎側観測時刻・疎側数値・密側最近傍数値を組として保持します。
        public init(
            observedAt: Date,
            sparseValue: Double,
            denseValue: Double
        ) {
            self.observedAt = observedAt
            self.sparseValue = sparseValue
            self.denseValue = denseValue
        }
    }

    /// 疎サンプル起点の異密度結合結果と実採用許容窓です。
    nonisolated public struct JoinResult: Equatable, Sendable {
        /// 結合に成功した観測ペア配列です。
        public let pairs: [JoinedSamplePair]
        /// 結合時に実際に採用した許容窓（秒）です。
        public let toleranceSeconds: TimeInterval

        /// 結合結果を生成します。
        ///
        /// 責務: 結合済みペア一覧と算出根拠へ記録可能な実採用許容窓を保持します。
        public init(
            pairs: [JoinedSamplePair],
            toleranceSeconds: TimeInterval
        ) {
            self.pairs = pairs
            self.toleranceSeconds = toleranceSeconds
        }
    }

    /// 近接時刻照合の既定許容ウィンドウ（秒）です。
    public static let defaultAlignmentWindowSeconds: TimeInterval = 3.0

    /// PID ごとに時刻・連番昇順で保持された有効サンプル辞書です。
    private let samplesByRequest: [OBDPIDRequest: [SessionTelemetrySampleInput]]

    /// 生の入力サンプル列から有効値域内のみの整列済み時系列索引を構築します。
    ///
    /// 責務: 未デコード・非有限値・定義値域外を除外し、二分探索可能な時系列索引を生成します。
    /// - Parameter samples: 入力 PID サンプル配列。
    public init(samples: [SessionTelemetrySampleInput]) {
        var grouped: [OBDPIDRequest: [SessionTelemetrySampleInput]] = [:]
        for sample in samples where Self.isValidSample(sample) {
            grouped[sample.request, default: []].append(sample)
        }
        for key in grouped.keys {
            grouped[key]?.sort(by: Self.isEarlierSample)
        }
        self.samplesByRequest = grouped
    }

    /// 指定 PID の整列済み有効サンプル列を返します。
    ///
    /// 責務: 指定 PID の時刻昇順サンプル配列（不在時は空配列）を取得します。
    public func samples(for request: OBDPIDRequest) -> [SessionTelemetrySampleInput] {
        samplesByRequest[request] ?? []
    }

    /// 指定 PID の有効数値列を時刻昇順で返します。
    ///
    /// 責務: 集計対象 PID の有限数値のみを順序を保って取り出します。
    public func values(for request: OBDPIDRequest) -> [Double] {
        samples(for: request).compactMap(\.value)
    }

    /// 指定時刻の前後許容ウィンドウ内で最も時刻が近い有効値を二分探索で返します。
    ///
    /// 責務: 整列済みサンプル列から O(log N) で最寄り観測値を解決します。
    /// - Parameters:
    ///   - request: 検索対象の OBD-II PID。
    ///   - targetDate: 基準時刻。
    ///   - maxGap: 許容最大時刻差（秒）。
    /// - Returns: 許容範囲内の最寄り数値。該当なし時は `nil`。
    public func nearestValue(
        for request: OBDPIDRequest,
        around targetDate: Date,
        maxGap: TimeInterval = defaultAlignmentWindowSeconds
    ) -> Double? {
        let list = samples(for: request)
        guard !list.isEmpty else { return nil }
        let idx = Self.nearestIndex(in: list, around: targetDate)
        let delta = abs(list[idx].observedAt.timeIntervalSince(targetDate))
        return delta <= maxGap ? list[idx].value : nil
    }

    /// 複数 PID 候補の近接時刻値の算術平均を返します。
    ///
    /// 責務: バンク別トリムなど複数 PID の同時刻代表値を統合算出します。
    public func nearestAverageValue(
        for requests: [OBDPIDRequest],
        around targetDate: Date,
        maxGap: TimeInterval = defaultAlignmentWindowSeconds
    ) -> Double? {
        let vals = requests.compactMap { nearestValue(for: $0, around: targetDate, maxGap: maxGap) }
        return Self.mean(of: vals)
    }

    /// 指定 PID の整列済みサンプル列に対するギャップ評価結果を返します。
    ///
    /// 責務: 時系列索引に保持された特定 PID 列のサンプリング間隔と補間限界を評価します。
    public func gapEvaluation(
        for request: OBDPIDRequest,
        profile: AdaptiveTelemetryGapPolicy.Profile
    ) -> AdaptiveTelemetryGapPolicy.Evaluation {
        Self.gapEvaluation(for: samples(for: request), profile: profile)
    }

    /// 疎側 PID の各観測時刻を起点に密側 PID から二分探索で最近傍点を結合します。
    ///
    /// 責務: 密側 p95 に基づく許容窓と既存の二分探索 `nearestValue` を用い、異密度シグナルの結合ペアと実採用許容窓を返します。
    /// - Parameters:
    ///   - sparseMetric: 起点となる疎側（低頻度）PID 要求。
    ///   - denseMetric: 照合先となる密側（高頻度）PID 要求。
    ///   - defaultWindowSeconds: 通常時の既定許容窓（秒）。既定は `2.5` 秒。
    /// - Returns: 結合済みペアと実採用許容窓を含む結果。いずれかが 0 件時は空配列を返します。
    public func joinPairs(
        sparseMetric: OBDPIDRequest,
        denseMetric: OBDPIDRequest,
        defaultWindowSeconds: TimeInterval = 2.5
    ) -> JoinResult {
        let sparseSamples = samples(for: sparseMetric)
        let denseSamples = samples(for: denseMetric)
        let denseEval = Self.gapEvaluation(for: denseSamples, profile: .highFrequencyControl)
        let tolerance = AdaptiveTelemetryGapPolicy.resolveJoinToleranceSeconds(
            denseP95GapSeconds: denseEval.p95GapSeconds,
            defaultWindowSeconds: defaultWindowSeconds
        )
        guard !sparseSamples.isEmpty, !denseSamples.isEmpty else {
            return JoinResult(pairs: [], toleranceSeconds: tolerance)
        }
        let pairs = sparseSamples.compactMap { sparse -> JoinedSamplePair? in
            guard let sparseValue = sparse.value,
                  let denseValue = nearestValue(for: denseMetric, around: sparse.observedAt, maxGap: tolerance) else {
                return nil
            }
            return JoinedSamplePair(
                observedAt: sparse.observedAt,
                sparseValue: sparseValue,
                denseValue: denseValue
            )
        }
        return JoinResult(pairs: pairs, toleranceSeconds: tolerance)
    }

    /// 隣接サンプルから通信途絶区間を除いた代表滞在秒数列を返します。
    ///
    /// 責務: 中央観測周期の 3 倍（下限 1 秒・上限 10 秒）を超える空白を 0 秒として扱います。
    public static func reliableDurations(for points: [SessionTelemetrySampleInput]) -> [TimeInterval] {
        guard points.count >= 2 else { return Array(repeating: 0.0, count: points.count) }
        let gaps = zip(points, points.dropFirst())
            .map { $1.observedAt.timeIntervalSince($0.observedAt) }
            .filter { $0 > 0 }
        guard !gaps.isEmpty else { return Array(repeating: 0.0, count: points.count) }
        let medianGap = gaps.sorted()[gaps.count / 2]
        let maxGap = min(max(medianGap * 3.0, 1.0), 10.0)
        return (0..<points.count).map { index in
            guard index + 1 < points.count else { return 0.0 }
            let dt = points[index + 1].observedAt.timeIntervalSince(points[index].observedAt)
            return (dt > 0 && dt <= maxGap) ? dt : 0.0
        }
    }

    /// 指定プロファイルで通信途絶区間を除外した代表滞在秒数列を返します。
    ///
    /// 責務: 有効サンプルのみを抽出して `AdaptiveTelemetryGapPolicy` で適応滞在秒数を算出し、無効サンプル位置は `0.0` 秒として元配列長で返します。
    public static func reliableDurations(
        for points: [SessionTelemetrySampleInput],
        profile: AdaptiveTelemetryGapPolicy.Profile
    ) -> [TimeInterval] {
        let validIndices = points.indices.filter { isValidSample(points[$0]) }
        guard validIndices.count >= 2 else {
            return Array(repeating: 0.0, count: points.count)
        }
        let validTimestamps = validIndices.map { points[$0].observedAt }
        let (validDurations, _) = AdaptiveTelemetryGapPolicy.reliableDurations(
            timestamps: validTimestamps,
            profile: profile
        )
        var durations = Array(repeating: 0.0, count: points.count)
        for (offset, originalIndex) in validIndices.enumerated() {
            durations[originalIndex] = validDurations[offset]
        }
        return durations
    }

    /// サンプル列に対するギャップ統計と適応途絶上限を評価します。
    ///
    /// 責務: 単一セッションのサンプル列を `gapEvaluation(forSessions:profile:)` へ委譲してギャップ評価結果を返します。
    public static func gapEvaluation(
        for points: [SessionTelemetrySampleInput],
        profile: AdaptiveTelemetryGapPolicy.Profile
    ) -> AdaptiveTelemetryGapPolicy.Evaluation {
        gapEvaluation(forSessions: [points], profile: profile)
    }

    /// セッション単位のサンプル列群に対するギャップ統計と適応途絶上限を評価します。
    ///
    /// 責務: 各セッションで未デコード・非有限値・定義値域外を除外し、セッション間空白を混入させずにギャップ統計を返します。
    public static func gapEvaluation(
        forSessions sessions: [[SessionTelemetrySampleInput]],
        profile: AdaptiveTelemetryGapPolicy.Profile
    ) -> AdaptiveTelemetryGapPolicy.Evaluation {
        let validTimestampsBySession = sessions.map { points in
            points.filter(isValidSample).map(\.observedAt)
        }
        return AdaptiveTelemetryGapPolicy.evaluateSessions(
            sessionTimestamps: validTimestampsBySession,
            profile: profile
        )
    }

    /// 疎サンプル列の各観測時刻を起点に密サンプル列から二分探索で最近傍点を結合します。
    ///
    /// 責務: 単一セッションの疎・密サンプル配列を `joinPairs(sparseSessions:denseSessions:defaultWindowSeconds:)` へ委譲します。
    public static func joinPairs(
        sparseSamples: [SessionTelemetrySampleInput],
        denseSamples: [SessionTelemetrySampleInput],
        defaultWindowSeconds: TimeInterval = 2.5
    ) -> JoinResult {
        joinPairs(
            sparseSessions: [sparseSamples],
            denseSessions: [denseSamples],
            defaultWindowSeconds: defaultWindowSeconds
        )
    }

    /// セッション単位の疎・密サンプル列群を各セッション内部のみで二分探索結合します。
    ///
    /// 責務: 全密セッションの正間隔プールから算出した許容窓を用い、セッション跨ぎ誤結合を防ぎつつ結合ペアを連結します。
    public static func joinPairs(
        sparseSessions: [[SessionTelemetrySampleInput]],
        denseSessions: [[SessionTelemetrySampleInput]],
        defaultWindowSeconds: TimeInterval = 2.5
    ) -> JoinResult {
        let validSparseBySession = sparseSessions.map { $0.filter(isValidSample).sorted(by: isEarlierSample) }
        let validDenseBySession = denseSessions.map { $0.filter(isValidSample).sorted(by: isEarlierSample) }
        let denseEval = AdaptiveTelemetryGapPolicy.evaluateSessions(
            sessionTimestamps: validDenseBySession.map { $0.map(\.observedAt) },
            profile: .highFrequencyControl
        )
        let tolerance = AdaptiveTelemetryGapPolicy.resolveJoinToleranceSeconds(
            denseP95GapSeconds: denseEval.p95GapSeconds,
            defaultWindowSeconds: defaultWindowSeconds
        )
        var pairs: [JoinedSamplePair] = []
        for (validSparse, validDense) in zip(validSparseBySession, validDenseBySession) {
            guard !validSparse.isEmpty, !validDense.isEmpty else { continue }
            for sparse in validSparse {
                guard let sparseValue = sparse.value else { continue }
                let idx = nearestIndex(in: validDense, around: sparse.observedAt)
                let delta = abs(validDense[idx].observedAt.timeIntervalSince(sparse.observedAt))
                guard delta <= tolerance, let denseValue = validDense[idx].value else { continue }
                pairs.append(JoinedSamplePair(
                    observedAt: sparse.observedAt,
                    sparseValue: sparseValue,
                    denseValue: denseValue
                ))
            }
        }
        return JoinResult(pairs: pairs, toleranceSeconds: tolerance)
    }

    /// 有限数値配列の算術平均を返します。
    ///
    /// 責務: 空配列時は `nil`、非空時は有限値の平均を返します。
    public static func mean(of values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let avg = values.reduce(0.0, +) / Double(values.count)
        return avg.isFinite ? avg : nil
    }

    /// 2 件以上の有限数値配列から標本標準偏差（n - 1 除算）を返します。
    ///
    /// 責務: サンプル数 2 未満または非有限時は `nil` を返します。
    public static func sampleStandardDeviation(of values: [Double]) -> Double? {
        guard values.count >= 2, let avg = mean(of: values) else { return nil }
        let variance = values.reduce(0.0) { $0 + ($1 - avg) * ($1 - avg) } / Double(values.count - 1)
        let stdDev = sqrt(max(0.0, variance))
        return stdDev.isFinite ? stdDev : nil
    }

    /// サンプルがデコード済み・有限値・定義値域内かを判定します。
    ///
    /// 責務: 不正値を 0 埋めせず除外対象として識別します。
    private static func isValidSample(_ sample: SessionTelemetrySampleInput) -> Bool {
        guard sample.isDecodable, let value = sample.value, value.isFinite else { return false }
        if let minVal = sample.minimumValue, minVal.isFinite, value < minVal { return false }
        if let maxVal = sample.maximumValue, maxVal.isFinite, value > maxVal { return false }
        return true
    }

    /// 2 件のサンプルの時系列比較を行います。
    ///
    /// 責務: 観測時刻昇順・同一時刻時は連番昇順で決定論的順序を定義します。
    private static func isEarlierSample(_ lhs: SessionTelemetrySampleInput, _ rhs: SessionTelemetrySampleInput) -> Bool {
        lhs.observedAt != rhs.observedAt ? lhs.observedAt < rhs.observedAt : lhs.sequence < rhs.sequence
    }

    /// 昇順配列から指定時刻に最も近い要素インデックスを二分探索で返します。
    ///
    /// 責務: 非空の整列配列に対し最寄りインデックスを特定します。
    private static func nearestIndex(in list: [SessionTelemetrySampleInput], around targetDate: Date) -> Int {
        var low = 0
        var high = list.count - 1
        while low < high {
            let mid = low + (high - low) / 2
            if list[mid].observedAt < targetDate {
                low = mid + 1
            } else {
                high = mid
            }
        }
        guard low > 0 else { return low }
        let prevDiff = abs(list[low - 1].observedAt.timeIntervalSince(targetDate))
        let currDiff = abs(list[low].observedAt.timeIntervalSince(targetDate))
        return prevDiff <= currDiff ? (low - 1) : low
    }
}
