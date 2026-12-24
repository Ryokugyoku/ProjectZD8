import Foundation
import ZD8Domain

/// `SessionLogVisualizationBuilder` の走行サマリー・部品観察・相関散布図構築を分離した拡張です。
extension SessionLogVisualizationBuilder {
    /// 速度帯、回転域、車速積算距離をタイムラインから集計します。
    ///
    /// 責務: 1件の解析済みタイムラインを走行サマリー表示状態へ変換します。
    static func performanceSummary(from timeline: [SessionLogAnalysisState.TimelineSample]) -> SessionPerformanceSummary {
        let speed = decodedPoints(for: .init(service: 0x01, pid: 0x0D), from: timeline)
        let rpm = decodedPoints(for: .init(service: 0x01, pid: 0x0C), from: timeline)
        return SessionPerformanceSummary(
            speedBands: durationBands(points: speed, width: 10),
            rpmBands: durationBands(points: rpm, width: 500),
            estimatedMovingDuration: estimatedMovingDuration(from: speed),
            estimatedDistanceKilometers: estimatedDistance(from: speed)
        )
    }

    /// 指定PIDの数値化済み観測を時刻順で返します。
    ///
    /// 責務: 全タイムラインから1件のPIDに属する有限数値観測だけを抽出します。
    static func decodedPoints(
        for request: OBDPIDRequest,
        from timeline: [SessionLogAnalysisState.TimelineSample]
    ) -> [SessionPIDSeries.Point] {
        timeline.compactMap { sample in
            guard sample.request == request,
                  let value = sample.value, value.isFinite else { return nil }
            return SessionPIDSeries.Point(id: sample.sequence, observedAt: sample.observedAt, value: value)
        }
        .sorted { $0.observedAt < $1.observedAt }
    }

    /// 一定幅の数値帯ごとに信頼できる観測間隔を合計します。
    ///
    /// 責務: 1件の時系列を長い欠測を含めない推定滞在時間ランキングへ変換します。
    static func durationBands(points: [SessionPIDSeries.Point], width: Double) -> [SessionDurationBand] {
        let intervals = reliableIntervals(points)
        var durations: [Double: TimeInterval] = [:]
        for (point, duration) in intervals {
            let lowerBound = floor(max(point.value, 0) / width) * width
            durations[lowerBound, default: 0] += duration
        }
        let total = durations.values.reduce(0, +)
        guard total > 0 else { return [] }
        var bands: [SessionDurationBand] = []
        bands.reserveCapacity(durations.count)
        for (lowerBound, duration) in durations {
            bands.append(SessionDurationBand(
                lowerBound: lowerBound,
                upperBound: lowerBound + width,
                duration: duration,
                proportion: duration / total
            ))
        }
        bands.sort { lhs, rhs in
            lhs.duration == rhs.duration ? lhs.lowerBound < rhs.lowerBound : lhs.duration > rhs.duration
        }
        return Array(bands.prefix(5))
    }

    /// 代表的な観測周期から外れる長い空白を除いた隣接間隔を返します。
    ///
    /// 責務: 1件の時系列を継続観測とみなせる点と秒数の組へ変換します。
    static func reliableIntervals(_ points: [SessionPIDSeries.Point]) -> [(SessionPIDSeries.Point, TimeInterval)] {
        guard points.count >= 2 else { return [] }
        let gaps = zip(points, points.dropFirst()).map { $1.observedAt.timeIntervalSince($0.observedAt) }.filter { $0 > 0 }
        guard !gaps.isEmpty else { return [] }
        let sortedGaps = gaps.sorted()
        let median = sortedGaps[sortedGaps.count / 2]
        let maximumGap = min(max(median * 3, 1), 10)
        return zip(points, points.dropFirst()).compactMap { current, next in
            let gap = next.observedAt.timeIntervalSince(current.observedAt)
            return gap > 0 && gap <= maximumGap ? (current, gap) : nil
        }
    }

    /// 車速と信頼できる観測間隔から走行距離を台形積分します。
    ///
    /// 責務: 1件の車速時系列を欠測区間を含まない参考走行距離へ変換します。
    static func estimatedDistance(from points: [SessionPIDSeries.Point]) -> Double? {
        let intervals = reliableIntervals(points)
        guard !intervals.isEmpty else { return nil }
        let indexed = Dictionary(uniqueKeysWithValues: points.map { ($0.id, $0) })
        let ordered = points.enumerated().reduce(into: [Int64: SessionPIDSeries.Point]()) { result, pair in
            guard pair.offset + 1 < points.count else { return }
            result[pair.element.id] = points[pair.offset + 1]
        }
        let kilometers = intervals.reduce(0.0) { result, interval in
            guard indexed[interval.0.id] != nil, let next = ordered[interval.0.id] else { return result }
            return result + max(interval.0.value + next.value, 0) / 2 * interval.1 / 3_600
        }
        return kilometers
    }

    /// 走行状態だった信頼できる車速観測間隔を合計します。
    ///
    /// 責務: 1件の車速時系列を1 km/h以上だった参考走行時間へ変換します。
    static func estimatedMovingDuration(from points: [SessionPIDSeries.Point]) -> TimeInterval? {
        let intervals = reliableIntervals(points)
        guard !intervals.isEmpty else { return nil }
        return intervals.reduce(0) { result, interval in
            result + (interval.0.value >= 1 ? interval.1 : 0)
        }
    }

    /// 取得済み系列から部品・系統単位で説明できるPIDを抽出します。
    ///
    /// 責務: 1件のPID系列一覧を根拠PID付きの部品・系統観察候補へ変換します。
    static func componentInsights(from series: [SessionPIDSeries]) -> [SessionComponentInsight] {
        series.compactMap { item in
            let component: SessionComponentInsight.Component?
            if item.canonicalMetricKey == CanonicalMetricKey.atFluidTemperature.rawValue {
                component = .thermal
            } else if item.canonicalMetricKey == CanonicalMetricKey.odometer.rawValue {
                component = .diagnostics
            } else {
                switch (item.id.service, item.id.pid) {
                case (0x01, 0x42): component = .electrical
                case (0x01, 0x05), (0x01, 0x5C), (0x21, 0x17): component = .thermal
                case (0x01, 0x06...0x09), (0x01, 0x10): component = .fuelAndIntake
                case (0x01, 0x3C...0x3F), (0x01, 0x7C): component = .exhaust
                case (0x01, 0x21), (0x01, 0x31), (0x21, 0x02): component = .diagnostics
                default: component = nil
                }
            }
            return component.map { SessionComponentInsight(component: $0, series: item) }
        }
        .sorted { lhs, rhs in
            lhs.component.rawValue == rhs.component.rawValue
                ? lhs.series.id.pid < rhs.series.id.pid
                : lhs.component.rawValue < rhs.component.rawValue
        }
    }

    /// 先頭と末尾を含む等間隔の代表点へ表示用系列を縮約します。
    ///
    /// 責務: 1件の数値時系列をRaw件数を変えずグラフ描画上限内の代表点へ変換します。
    static func sampledPoints(_ points: [SessionPIDSeries.Point], maxCount: Int) -> [SessionPIDSeries.Point] {
        guard points.count > maxCount else { return points }
        let stride = Double(points.count - 1) / Double(maxCount - 1)
        return (0..<maxCount).map { index in
            points[Int((Double(index) * stride).rounded())]
        }
    }

    /// 代表的なPID組を近接観測時刻で対応付けます。
    ///
    /// 責務: 1件のPID系列一覧を3秒以内の近接点を持つ代表散布図の一覧へ変換します。
    static func relationships(
        from series: [SessionPIDSeries],
        standardPairs: [(OBDPIDRequest, OBDPIDRequest)]
    ) -> [SessionPIDRelationship] {
        let indexed = Dictionary(uniqueKeysWithValues: series.map { ($0.id, $0) })
        var pairs = standardPairs.compactMap { xID, yID -> SessionPIDRelationship? in
            guard let xSeries = indexed[xID], let ySeries = indexed[yID] else { return nil }
            let points = nearestPoints(xSeries: xSeries, ySeries: ySeries)
            guard points.count >= 2 else { return nil }
            return SessionPIDRelationship(
                id: "\(xID.service)-\(xID.pid)-\(yID.service)-\(yID.pid)",
                xSeries: xSeries,
                ySeries: ySeries,
                points: points
            )
        }
        if let speedSeries = indexed[OBDPIDRequest(service: 0x01, pid: 0x0D)],
           let atfSeries = resolveATFSeries(from: series) {
            let points = nearestPoints(xSeries: speedSeries, ySeries: atfSeries)
            if points.count >= 2 {
                pairs.append(
                    SessionPIDRelationship(
                        id: "\(speedSeries.id.service)-\(speedSeries.id.pid)-\(atfSeries.id.service)-\(atfSeries.id.pid)",
                        xSeries: speedSeries,
                        ySeries: atfSeries,
                        points: points
                    )
                )
            }
        }
        return pairs
    }

    /// 数値系列一覧から `at_fluid_temperature` または旧互換 `0x21 0x17` の AT 油温系列を 1 件解決します。
    ///
    /// 責務: 16bit 拡張 DID と旧 `0x21 0x17` のいずれにも対応した AT 油温相関ペア構築を可能にします。
    static func resolveATFSeries(from series: [SessionPIDSeries]) -> SessionPIDSeries? {
        series.first(where: { $0.canonicalMetricKey == CanonicalMetricKey.atFluidTemperature.rawValue })
            ?? series.first(where: { $0.id == OBDPIDRequest(service: 0x21, pid: 0x17) })
    }

    /// 横軸の各点へ3秒以内で最も近い縦軸点を対応付けます。
    ///
    /// 責務: 2件の時系列を順序を保った近接時刻の散布点へ変換します。
    static func nearestPoints(
        xSeries: SessionPIDSeries,
        ySeries: SessionPIDSeries
    ) -> [SessionPIDRelationship.Point] {
        var yIndex = 0
        return xSeries.points.compactMap { xPoint in
            while yIndex + 1 < ySeries.points.count,
                  abs(ySeries.points[yIndex + 1].observedAt.timeIntervalSince(xPoint.observedAt))
                    <= abs(ySeries.points[yIndex].observedAt.timeIntervalSince(xPoint.observedAt)) {
                yIndex += 1
            }
            let yPoint = ySeries.points[yIndex]
            guard abs(yPoint.observedAt.timeIntervalSince(xPoint.observedAt)) <= 3 else { return nil }
            return SessionPIDRelationship.Point(id: xPoint.id, x: xPoint.value, y: yPoint.value)
        }
    }
}
