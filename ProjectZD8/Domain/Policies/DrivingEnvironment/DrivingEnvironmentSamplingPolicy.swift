import Foundation

/// 走行軌跡から距離ベースの均等上限ルールに従って気象サンプリング地点列を生成するポリシーです。
///
/// - 総距離 50,000 m 以下: 開始地点（0 m）および 5,000 m 移動ごとに最大 10 点（`.everyFiveKilometers`）。
/// - 総距離 50,000 m 超: 出発地点（0 m）から到着地点（総距離）まで均等 10 分割（`.tenEqualDivisions`）。
/// - 時間トリガーは一切使用せず、1 セッションあたり最大 10 点を厳守します。
nonisolated public struct DrivingEnvironmentSamplingPolicy: Sendable {
    /// サンプリング計画の出力結果です。
    nonisolated public struct Plan: Equatable, Sendable {
        /// 適用されたサンプリング戦略。
        public let strategy: DrivingEnvironmentSamplingStrategy
        /// 有効な位置サンプル列から計算した総移動距離（m）。
        public let totalDistanceMeters: Double
        /// 生成されたサンプリング地点列（1〜10 点、sequence 昇順）。
        public let points: [DrivingEnvironmentSamplePoint]

        /// 各項目を指定して `Plan` を生成します。
        ///
        /// 責務: 全保持項目を指定値で初期化します。
        public init(
            strategy: DrivingEnvironmentSamplingStrategy,
            totalDistanceMeters: Double,
            points: [DrivingEnvironmentSamplePoint]
        ) {
            self.strategy = strategy
            self.totalDistanceMeters = totalDistanceMeters
            self.points = points
        }
    }

    /// 内部計算用の軌跡ノードです。
    private struct TrackNode {
        /// 地理座標。
        let coordinate: GeoCoordinate
        /// 観測時刻。
        let observedAt: Date
        /// 進行方向（度、0..<360）。
        let courseDegrees: Double?
        /// 開始地点からの累積移動距離（m）。
        let cumulativeDistanceMeters: Double
    }

    /// 5 km 刻みと均等 10 分割を切り替える総距離しきい値（m）。
    public static let distanceThresholdMeters = 50_000.0
    /// 50 km 以下時のサンプリング間隔（m）。
    public static let stepIntervalMeters = 5_000.0
    /// 1 セッションあたりの最大サンプリング地点数。
    public static let maximumSampleCount = 10
    /// 有効な位置として採用する水平精度の既定上限（m）。
    public static let defaultMaximumHorizontalAccuracyMeters = 100.0
    /// 座標差分から進行方位を算出するための既定の最小移動距離（m）。
    public static let defaultMinimumHeadingDisplacementMeters = 1.0

    /// 採用する水平精度の上限（m）。
    private let maximumHorizontalAccuracyMeters: Double
    /// 進行方位算出に必要な最小移動距離（m）。
    private let minimumHeadingDisplacementMeters: Double
    /// 距離・方位計算器。
    private let distanceCalculator: GeoDistanceCalculator

    /// サンプリングポリシーを生成します。
    ///
    /// 責務: 水平精度フィルタ上限・方位算出最小移動距離・距離計算器を保持します。
    /// - Parameters:
    ///   - maximumHorizontalAccuracyMeters: 有効点として採用する水平精度上限（m）。
    ///   - minimumHeadingDisplacementMeters: 座標差分から方位を算出するための最小距離（m）。
    ///   - distanceCalculator: 距離・方位計算器。
    public init(
        maximumHorizontalAccuracyMeters: Double = defaultMaximumHorizontalAccuracyMeters,
        minimumHeadingDisplacementMeters: Double = defaultMinimumHeadingDisplacementMeters,
        distanceCalculator: GeoDistanceCalculator = .init()
    ) {
        self.maximumHorizontalAccuracyMeters = maximumHorizontalAccuracyMeters
        self.minimumHeadingDisplacementMeters = minimumHeadingDisplacementMeters
        self.distanceCalculator = distanceCalculator
    }

    /// 位置固定サンプル配列から気象サンプリング計画を生成します。
    ///
    /// 責務: 水平精度フィルタと時刻順ソートを行った上で、距離ベースの最大 10 点サンプリングを実行します。
    /// 有効な位置が 1 点も無い場合はフォールバックせず `nil` を返します。
    /// - Parameter fixes: セッションの位置観測列。
    /// - Returns: 生成されたサンプリング計画。有効点 0 件時は `nil`。
    public func makePlan(from fixes: [LocationFix]) -> Plan? {
        let nodes = buildTrackNodes(from: fixes)
        guard let lastNode = nodes.last else { return nil }

        let totalDistance = lastNode.cumulativeDistanceMeters
        let targetSpec = Self.samplingTargets(totalDistanceMeters: totalDistance)
        let points = targetSpec.distances.enumerated().map { index, targetDistance in
            samplePoint(sequence: index, targetDistance: targetDistance, in: nodes)
        }
        return Plan(
            strategy: targetSpec.strategy,
            totalDistanceMeters: totalDistance,
            points: points
        )
    }

    /// 接続セッションの位置サンプル配列から気象サンプリング計画を生成します。
    ///
    /// 責務: セッション保存サンプル列を単調時刻・連番順に整列してサンプリング計画を生成します。
    /// - Parameter samples: 接続セッションの位置サンプル列。
    /// - Returns: 生成されたサンプリング計画。有効点 0 件時は `nil`。
    public func makePlan(from samples: [ConnectionSessionLocationSample]) -> Plan? {
        let orderedFixes = samples
            .sorted { lhs, rhs in
                if lhs.fix.monotonicNanoseconds != rhs.fix.monotonicNanoseconds {
                    return lhs.fix.monotonicNanoseconds < rhs.fix.monotonicNanoseconds
                }
                return lhs.sequence < rhs.sequence
            }
            .map(\.fix)
        return makePlan(from: orderedFixes)
    }

    /// 位置観測列を精度フィルタ・時系列ソート・累積距離付きのノード列へ変換します。
    ///
    /// 責務: 水平精度上限を超える点と不正座標を除外し、単調時刻・観測時刻順で累積距離を計算します。
    /// - Parameter fixes: 元の位置観測列。
    /// - Returns: 累積距離付きの有効軌跡ノード列。
    private func buildTrackNodes(from fixes: [LocationFix]) -> [TrackNode] {
        let sortedValidFixes = fixes
            .filter { $0.horizontalAccuracyMeters <= maximumHorizontalAccuracyMeters }
            .sorted { lhs, rhs in
                if lhs.monotonicNanoseconds != rhs.monotonicNanoseconds {
                    return lhs.monotonicNanoseconds < rhs.monotonicNanoseconds
                }
                return lhs.observedAt < rhs.observedAt
            }

        var nodes: [TrackNode] = []
        nodes.reserveCapacity(sortedValidFixes.count)
        var cumulativeDistance = 0.0
        for fix in sortedValidFixes {
            guard let coordinate = GeoCoordinate(latitude: fix.latitude, longitude: fix.longitude) else {
                continue
            }
            if let previous = nodes.last {
                cumulativeDistance += distanceCalculator.distanceMeters(previous.coordinate, coordinate)
            }
            nodes.append(
                TrackNode(
                    coordinate: coordinate,
                    observedAt: fix.observedAt,
                    courseDegrees: Self.validCourse(fix.courseDegrees),
                    cumulativeDistanceMeters: cumulativeDistance
                )
            )
        }
        return nodes
    }

    /// 総距離に応じたサンプリング戦略と目標距離列を決定します。
    ///
    /// 責務: 50 km 以下では 5 km 刻み最大 10 点、50 km 超では全区間均等 10 分割の目標距離を算出します。
    /// - Parameter totalDistanceMeters: 総移動距離（m）。
    /// - Returns: 戦略と目標距離列の組。
    private static func samplingTargets(
        totalDistanceMeters: Double
    ) -> (strategy: DrivingEnvironmentSamplingStrategy, distances: [Double]) {
        if totalDistanceMeters <= distanceThresholdMeters {
            var distances: [Double] = []
            distances.reserveCapacity(maximumSampleCount)
            for index in 0..<maximumSampleCount {
                let target = Double(index) * stepIntervalMeters
                if target <= totalDistanceMeters {
                    distances.append(target)
                }
            }
            if distances.isEmpty {
                distances.append(0.0)
            }
            return (.everyFiveKilometers, distances)
        }

        let divisions = Double(maximumSampleCount - 1)
        let distances = (0..<maximumSampleCount).map { index in
            if index == maximumSampleCount - 1 {
                return totalDistanceMeters
            }
            return totalDistanceMeters * Double(index) / divisions
        }
        return (.tenEqualDivisions, distances)
    }

    /// 目標累積距離に対応する 1 点のサンプリング地点を生成します。
    ///
    /// 責務: 目標距離を含む軌跡区間から線形補間座標・時刻および進行方位を求めます。
    /// - Parameters:
    ///   - sequence: 0 始まりのサンプリング連番。
    ///   - targetDistance: 目標累積距離（m）。
    ///   - nodes: 累積距離付きの軌跡ノード列。
    /// - Returns: 生成されたサンプリング地点。
    private func samplePoint(
        sequence: Int,
        targetDistance: Double,
        in nodes: [TrackNode]
    ) -> DrivingEnvironmentSamplePoint {
        let indices = segmentIndices(for: targetDistance, in: nodes)
        let startNode = nodes[indices.lower]
        let endNode = nodes[indices.upper]
        let location = interpolatedLocation(at: targetDistance, from: startNode, to: endNode)
        let heading = resolveHeading(
            at: targetDistance,
            lowerIndex: indices.lower,
            upperIndex: indices.upper,
            in: nodes
        )
        return DrivingEnvironmentSamplePoint(
            sequence: sequence,
            coordinate: location.coordinate,
            observedAt: location.observedAt,
            distanceFromStartMeters: targetDistance,
            headingDegrees: heading
        )
    }

    /// 目標累積距離を挟むノードインデックスの組を二分探索で特定します。
    ///
    /// 責務: `nodes[lower].cumulativeDistanceMeters <= targetDistance <= nodes[upper].cumulativeDistanceMeters` を満たす組を返します。
    /// - Parameters:
    ///   - targetDistance: 目標累積距離（m）。
    ///   - nodes: 累積距離昇順の軌跡ノード列。
    /// - Returns: 下限と上限のインデックス組。
    private func segmentIndices(for targetDistance: Double, in nodes: [TrackNode]) -> (lower: Int, upper: Int) {
        let lastIndex = nodes.count - 1
        guard lastIndex > 0 else { return (0, 0) }
        if targetDistance <= 0.0 {
            return (0, 0)
        }
        if targetDistance >= nodes[lastIndex].cumulativeDistanceMeters {
            return (lastIndex, lastIndex)
        }

        var low = 0
        var high = lastIndex
        while low + 1 < high {
            let mid = (low + high) / 2
            if nodes[mid].cumulativeDistanceMeters <= targetDistance {
                low = mid
            } else {
                high = mid
            }
        }
        return (low, high)
    }

    /// 2 ノード間の目標距離における座標と時刻を線形補間します。
    ///
    /// 責務: 目標累積距離の区間内比率に応じて地理座標と実時刻を補間します。
    /// - Parameters:
    ///   - targetDistance: 目標累積距離（m）。
    ///   - start: 区間開始ノード。
    ///   - end: 区間終了ノード。
    /// - Returns: 補間後の座標と観測時刻。
    private func interpolatedLocation(
        at targetDistance: Double,
        from start: TrackNode,
        to end: TrackNode
    ) -> (coordinate: GeoCoordinate, observedAt: Date) {
        let segmentLength = end.cumulativeDistanceMeters - start.cumulativeDistanceMeters
        guard segmentLength > 0.0, targetDistance > start.cumulativeDistanceMeters else {
            return (start.coordinate, start.observedAt)
        }
        if targetDistance >= end.cumulativeDistanceMeters {
            return (end.coordinate, end.observedAt)
        }

        let ratio = (targetDistance - start.cumulativeDistanceMeters) / segmentLength
        let latitude = start.coordinate.latitude + (end.coordinate.latitude - start.coordinate.latitude) * ratio
        let longitude = start.coordinate.longitude + (end.coordinate.longitude - start.coordinate.longitude) * ratio
        let coordinate = GeoCoordinate(latitude: latitude, longitude: longitude) ?? start.coordinate

        let startSeconds = start.observedAt.timeIntervalSince1970
        let endSeconds = end.observedAt.timeIntervalSince1970
        let observedAt = Date(timeIntervalSince1970: startSeconds + (endSeconds - startSeconds) * ratio)
        return (coordinate, observedAt)
    }

    /// サンプリング地点の進行方位を決定します。
    ///
    /// 責務: 端点一致時は有効な `courseDegrees` を優先し、補間点や未設定時は前後有意距離座標から方位を算出します。
    /// - Parameters:
    ///   - targetDistance: 目標累積距離（m）。
    ///   - lowerIndex: 区間開始インデックス。
    ///   - upperIndex: 区間終了インデックス。
    ///   - nodes: 軌跡ノード列。
    /// - Returns: 進行方位（度、0..<360）。算出不可時は `nil`。
    private func resolveHeading(
        at targetDistance: Double,
        lowerIndex: Int,
        upperIndex: Int,
        in nodes: [TrackNode]
    ) -> Double? {
        if lowerIndex == upperIndex || targetDistance <= nodes[lowerIndex].cumulativeDistanceMeters {
            if let course = nodes[lowerIndex].courseDegrees {
                return course
            }
            return neighborHeading(around: lowerIndex, in: nodes)
        }
        if targetDistance >= nodes[upperIndex].cumulativeDistanceMeters {
            if let course = nodes[upperIndex].courseDegrees {
                return course
            }
            return neighborHeading(around: upperIndex, in: nodes)
        }
        if let direct = significantBearing(from: nodes[lowerIndex].coordinate, to: nodes[upperIndex].coordinate) {
            return direct
        }
        return neighborHeading(around: lowerIndex, in: nodes)
    }

    /// 指定ノードの前後から有意距離離れた座標を探し、進行方位を算出します。
    ///
    /// 責務: 静止点や微小揺らぎ点を跨いで前方または後方の有意座標ペアから方位を求めます。
    /// - Parameters:
    ///   - index: 基準ノードのインデックス。
    ///   - nodes: 軌跡ノード列。
    /// - Returns: 算出した方位（度、0..<360）。移動が無い場合は `nil`。
    private func neighborHeading(around index: Int, in nodes: [TrackNode]) -> Double? {
        let anchor = nodes[index].coordinate
        for forward in (index + 1)..<nodes.count {
            if let bearing = significantBearing(from: anchor, to: nodes[forward].coordinate) {
                return bearing
            }
        }
        for backward in stride(from: index - 1, through: 0, by: -1) {
            if let bearing = significantBearing(from: nodes[backward].coordinate, to: anchor) {
                return bearing
            }
        }
        return nil
    }

    /// 2 座標が有意距離以上離れている場合のみ方位を返します。
    ///
    /// 責務: 静止時の微小な座標揺らぎによる不定方位を排除して方位を算出します。
    /// - Parameters:
    ///   - start: 始点座標。
    ///   - end: 終点座標。
    /// - Returns: 有意距離以上離れていれば方位（0..<360）、未満または同一点なら `nil`。
    private func significantBearing(from start: GeoCoordinate, to end: GeoCoordinate) -> Double? {
        guard distanceCalculator.distanceMeters(start, end) >= minimumHeadingDisplacementMeters else {
            return nil
        }
        return distanceCalculator.bearingDegrees(from: start, to: end)
    }

    /// 進行方向値が有効（有限かつ `0..<360`）かを検証します。
    ///
    /// 責務: 無効なコース値を除外し、有効範囲内の進行方位のみ返します。
    /// - Parameter value: 進行方向（度）。
    /// - Returns: 有効ならその値、無効なら `nil`。
    private static func validCourse(_ value: Double?) -> Double? {
        guard let value, value.isFinite, (0.0..<360.0).contains(value) else {
            return nil
        }
        return value
    }
}
