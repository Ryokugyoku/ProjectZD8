import Foundation
import ZD8Domain

/// 走行環境スナップショットから地図上の環境色分け分類・凡例・風向矢印を構築する純粋型です。
nonisolated struct RouteAnalysisEnvironmentLayerBuilder: Sendable {
    /// 地図上に配置する風向矢印の最大件数です。
    private static let maximumWindArrowCount = 10

    /// 累積距離フォールバックに使う距離計算器です。
    private let distanceCalculator: GeoDistanceCalculator
    /// 環境凡例を生成する部品です。
    private let legendBuilder: RouteAnalysisLegendBuilder

    /// 環境レイヤービルダーを生成します。
    ///
    /// 責務: 距離計算器と凡例ビルダーを保持します。
    /// - Parameters:
    ///   - distanceCalculator: 累積移動距離算出に使う距離計算器。
    ///   - legendBuilder: 環境凡例を生成するビルダー。
    init(
        distanceCalculator: GeoDistanceCalculator = .init(),
        legendBuilder: RouteAnalysisLegendBuilder = .init()
    ) {
        self.distanceCalculator = distanceCalculator
        self.legendBuilder = legendBuilder
    }

    /// タイムラインの各点に対応する環境色分け分類の配列を返します。
    ///
    /// 責務: 各ルート点に最も近い環境サンプル（時刻優先、全サンプル同時刻時は累積距離）を選び分類します。
    /// - Parameters:
    ///   - timeline: 時刻の昇順の点列。
    ///   - snapshot: 取得済みの環境スナップショット。
    /// - Returns: `timeline.points` と同じ順・同じ長さの分類配列。
    func categories(
        timeline: RouteAnalysisTimeline,
        snapshot: DrivingEnvironmentSnapshot
    ) -> [RouteAnalysisColorCategory] {
        let points = timeline.points
        let samples = snapshot.samples
        guard !points.isEmpty else { return [] }
        guard !samples.isEmpty else {
            return [RouteAnalysisColorCategory](repeating: .base, count: points.count)
        }
        let prefersDistance = hasIdenticalTimestamps(in: samples)
        let cumulativeDistances = prefersDistance ? cumulativeDistances(of: points) : []
        return points.indices.map { index in
            let sample = nearestSample(
                for: points[index],
                cumulativeDistanceMeters: prefersDistance ? cumulativeDistances[index] : 0,
                in: samples,
                prefersDistance: prefersDistance
            )
            return .environment(RouteAnalysisEnvironmentCategory.classify(sample))
        }
    }

    /// 環境スナップショットから地図に重ねる風向矢印（最大 10 点）を生成します。
    ///
    /// 責務: 有効な風向・風速を持つサンプルから最大 10 点の風向矢印を生成します。
    /// - Parameter snapshot: 取得済みの環境スナップショット。
    /// - Returns: 表示順 ID 付き風向矢印配列。
    func windArrows(from snapshot: DrivingEnvironmentSnapshot) -> [RouteAnalysisWindArrow] {
        let windSamples = snapshot.samples.filter { sample in
            guard let speed = sample.windSpeedMetersPerSecond, speed.isFinite, speed >= 0,
                  let direction = sample.windDirectionDegrees, direction.isFinite
            else {
                return false
            }
            return true
        }
        return windSamples.prefix(Self.maximumWindArrowCount).enumerated().map { index, sample in
            RouteAnalysisWindArrow(
                id: index,
                coordinate: sample.coordinate,
                windFromDirectionDegrees: sample.windDirectionDegrees ?? 0,
                windSpeedMetersPerSecond: sample.windSpeedMetersPerSecond ?? 0,
                headwindMetersPerSecond: sample.windProjection?.headwindMetersPerSecond,
                crosswindMetersPerSecond: sample.windProjection?.crosswindMetersPerSecond
            )
        }
    }

    /// 環境レイヤーの凡例項目一覧を返します。
    ///
    /// 責務: 環境分類の凡例構築を `RouteAnalysisLegendBuilder` へ委譲します。
    /// - Returns: 環境色分け分類の凡例一覧。
    func legend() -> [RouteAnalysisLegendEntry] {
        legendBuilder.environmentLegend()
    }

    /// サンプル列がすべて同一時刻を持つか（時刻による識別ができないか）を判定します。
    ///
    /// 責務: 複数時刻がある場合は時刻照合を使い、同一時刻の場合は距離照合へ切り替える判定を行います。
    /// - Parameter samples: 環境サンプル配列。
    /// - Returns: 異なる時刻が 1 種類以下なら `true`。
    private func hasIdenticalTimestamps(in samples: [DrivingEnvironmentSample]) -> Bool {
        Set(samples.map(\.observedAt)).count <= 1
    }

    /// タイムライン点列の各点における開始点からの累積距離（m）を算出します。
    ///
    /// 責務: 同一区間内の隣接点間距離を積算し、距離最近傍照合に用いる配列を返します。
    /// - Parameter points: 時刻昇順の点列。
    /// - Returns: `points` と同長の累積距離配列。
    private func cumulativeDistances(of points: [RouteAnalysisTimelinePoint]) -> [Double] {
        var distances = [Double](repeating: 0, count: points.count)
        guard points.count >= 2 else { return distances }
        for index in 1..<points.count {
            let previous = points[index - 1]
            let current = points[index]
            let step = previous.segmentIndex == current.segmentIndex
                ? distanceCalculator.distanceMeters(previous.coordinate, current.coordinate)
                : 0
            distances[index] = distances[index - 1] + (step.isFinite ? step : 0)
        }
        return distances
    }

    /// 対象ルート点に最も近い環境サンプルを返します。
    ///
    /// 責務: 時刻差または累積距離差が最小のサンプルを選出します（呼び出し元で空でないことを保証済み）。
    /// - Parameters:
    ///   - point: 対象のタイムライン点。
    ///   - cumulativeDistanceMeters: 開始点からの累積移動距離（m）。
    ///   - samples: 空でない環境サンプル配列。
    ///   - prefersDistance: 距離基準を優先する場合は `true`。
    /// - Returns: 最も近い環境サンプル。
    private func nearestSample(
        for point: RouteAnalysisTimelinePoint,
        cumulativeDistanceMeters: Double,
        in samples: [DrivingEnvironmentSample],
        prefersDistance: Bool
    ) -> DrivingEnvironmentSample {
        var bestSample = samples[0]
        var bestScore = matchDistance(
            point: point,
            cumulativeDistanceMeters: cumulativeDistanceMeters,
            sample: bestSample,
            prefersDistance: prefersDistance
        )
        for sample in samples.dropFirst() {
            let score = matchDistance(
                point: point,
                cumulativeDistanceMeters: cumulativeDistanceMeters,
                sample: sample,
                prefersDistance: prefersDistance
            )
            if score < bestScore {
                bestScore = score
                bestSample = sample
            }
        }
        return bestSample
    }

    /// 点と環境サンプルの近さ指標（小さいほど近い）を計算します。
    ///
    /// 責務: 距離基準または時刻基準の差分の絶対値を返します。
    /// - Parameters:
    ///   - point: タイムライン点。
    ///   - cumulativeDistanceMeters: タイムライン点の累積距離（m）。
    ///   - sample: 比較対象の環境サンプル。
    ///   - prefersDistance: 距離基準の場合は `true`。
    /// - Returns: 距離差（m）または時刻差（秒）。
    private func matchDistance(
        point: RouteAnalysisTimelinePoint,
        cumulativeDistanceMeters: Double,
        sample: DrivingEnvironmentSample,
        prefersDistance: Bool
    ) -> Double {
        if prefersDistance {
            return abs(cumulativeDistanceMeters - sample.distanceFromStartMeters)
        }
        return abs(point.date.timeIntervalSince(sample.observedAt))
    }
}
