import Foundation

/// 有効かつ時刻整列された単一セッションの OBD-II テレメトリ時系列索引です。
nonisolated public struct AnalysisTelemetrySeries: Equatable, Sendable {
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
        let idx = nearestIndex(in: list, around: targetDate)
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
    private func nearestIndex(in list: [SessionTelemetrySampleInput], around targetDate: Date) -> Int {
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
