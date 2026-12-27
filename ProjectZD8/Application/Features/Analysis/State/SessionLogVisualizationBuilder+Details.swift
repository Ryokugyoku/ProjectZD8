import Foundation
import ZD8Domain

/// `SessionLogVisualizationBuilder` の走行サマリー・部品観察・相関散布図構築を分離した拡張です。
nonisolated extension SessionLogVisualizationBuilder {
    /// 共通指標キーから部品・系統分類への対応表です。
    private static let canonicalComponentMap: [CanonicalMetricKey: SessionComponentInsight.Component] = [
        .batteryVoltage: .electrical,
        .batteryCurrent: .electrical,
        .batteryTemperature: .electrical,
        .batterySOC: .electrical,
        .alternatorDuty: .electrical,
        .engineCoolantTemperature: .thermal,
        .engineOilTemperature: .thermal,
        .atFluidTemperature: .thermal,
        .mtDifferentialOilTemperature: .thermal,
        .intercoolerOutletTemperature: .thermal,
        .intakeAirTemperature: .thermal,
        .coolingFanDuty: .thermal,
        .shortTermFuelTrimBank1: .fuelAndIntake,
        .longTermFuelTrimBank1: .fuelAndIntake,
        .shortTermFuelTrimBank2: .fuelAndIntake,
        .longTermFuelTrimBank2: .fuelAndIntake,
        .massAirFlowRate: .fuelAndIntake,
        .intakeManifoldPressure: .fuelAndIntake,
        .fuelRailPressureRelative: .fuelAndIntake,
        .fuelRailGaugePressure: .fuelAndIntake,
        .fuelRailAbsolutePressure: .fuelAndIntake,
        .commandedEGR: .fuelAndIntake,
        .engineFuelRate: .fuelAndIntake,
        .catalystTemperatureB1S1: .exhaust,
        .dieselParticulateFilterTemperature: .exhaust,
        .odometer: .diagnostics,
        .distanceWithMILOn: .diagnostics,
        .distanceSinceCodesCleared: .diagnostics,
        .runTimeSinceEngineStart: .diagnostics,
        .tripDistance: .diagnostics,
        .tripCount: .diagnostics
    ]

    /// 旧標準・ZD8 PID の `(service, pid)` から部品・系統分類へのフォールバック対応表です。
    private static let legacyRequestComponentMap: [OBDPIDRequest: SessionComponentInsight.Component] = [
        .init(service: 0x01, pid: 0x42): .electrical,
        .init(service: 0x01, pid: 0x05): .thermal,
        .init(service: 0x01, pid: 0x5C): .thermal,
        .init(service: 0x21, pid: 0x17): .thermal,
        .init(service: 0x01, pid: 0x06): .fuelAndIntake,
        .init(service: 0x01, pid: 0x07): .fuelAndIntake,
        .init(service: 0x01, pid: 0x08): .fuelAndIntake,
        .init(service: 0x01, pid: 0x09): .fuelAndIntake,
        .init(service: 0x01, pid: 0x10): .fuelAndIntake,
        .init(service: 0x01, pid: 0x3C): .exhaust,
        .init(service: 0x01, pid: 0x3D): .exhaust,
        .init(service: 0x01, pid: 0x3E): .exhaust,
        .init(service: 0x01, pid: 0x3F): .exhaust,
        .init(service: 0x01, pid: 0x7C): .exhaust,
        .init(service: 0x01, pid: 0x21): .diagnostics,
        .init(service: 0x01, pid: 0x31): .diagnostics,
        .init(service: 0x21, pid: 0x02): .diagnostics
    ]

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
            let sampleRequest = OBDPIDRequest(service: sample.service, pid: sample.pid, header: sample.header)
            guard sampleRequest == request,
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

    /// `AdaptiveTelemetryGapPolicy` に基づき通信途絶を除いた隣接信頼間隔を返します。
    ///
    /// 責務: 1件の時系列を適応途絶上限以内の点と滞在秒数の組へ変換します。
    static func reliableIntervals(_ points: [SessionPIDSeries.Point]) -> [(SessionPIDSeries.Point, TimeInterval)] {
        guard points.count >= 2 else { return [] }
        let (durations, _) = AdaptiveTelemetryGapPolicy.reliableDurations(
            timestamps: points.map(\.observedAt),
            profile: .highFrequencyControl
        )
        return zip(points, durations).compactMap { point, duration in
            duration > 0 ? (point, duration) : nil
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
    /// 責務: 1件のPID系列一覧を標準・拡張双方に対応した部品・系統観察候補へ変換します。
    static func componentInsights(from series: [SessionPIDSeries]) -> [SessionComponentInsight] {
        series.compactMap { item in
            let component: SessionComponentInsight.Component?
            if let key = item.canonicalMetricKey {
                component = CanonicalMetricKey(rawValue: key).flatMap { canonicalComponentMap[$0] }
            } else {
                let requestKey = OBDPIDRequest(service: item.id.service, pid: item.id.pid)
                component = legacyRequestComponentMap[requestKey]
            }
            return component.map { SessionComponentInsight(component: $0, series: item) }
        }
        .sorted { lhs, rhs in
            lhs.component.rawValue == rhs.component.rawValue
                ? lhs.series.id.pid < rhs.series.id.pid
                : lhs.component.rawValue < rhs.component.rawValue
        }
    }

    /// 代表的なPID組を近接観測時刻で対応付けます。
    ///
    /// 責務: 標準組は 3 秒以内、車速と AT 油温は疎側起点の適応許容窓で代表散布図一覧を構築します。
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
            let points = sparseAnchoredJoinPoints(xSeries: speedSeries, ySeries: atfSeries)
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

    /// 疎側系列を起点に密側系列から適応許容窓内の最近傍点を二分探索で結合します。
    ///
    /// 責務: 異密度結合で密側起点の重複・欠落を防ぎ、密側 p95 に応じた窓（既定 2.5s・最大 4.5s）で対応付けます。
    static func sparseAnchoredJoinPoints(
        xSeries: SessionPIDSeries,
        ySeries: SessionPIDSeries
    ) -> [SessionPIDRelationship.Point] {
        guard !xSeries.points.isEmpty, !ySeries.points.isEmpty else { return [] }
        let sparseIsY = ySeries.points.count <= xSeries.points.count
        let sparsePoints = sparseIsY ? ySeries.points : xSeries.points
        let densePoints = sparseIsY ? xSeries.points : ySeries.points
        let denseEval = AdaptiveTelemetryGapPolicy.evaluate(
            timestamps: densePoints.map(\.observedAt),
            profile: .highFrequencyControl
        )
        let tolerance = AdaptiveTelemetryGapPolicy.resolveJoinToleranceSeconds(
            denseP95GapSeconds: denseEval.p95GapSeconds,
            defaultWindowSeconds: 2.5
        )
        return sparsePoints.compactMap { sparsePoint in
            guard let densePoint = nearestPoint(to: sparsePoint.observedAt, in: densePoints),
                  abs(densePoint.observedAt.timeIntervalSince(sparsePoint.observedAt)) <= tolerance else {
                return nil
            }
            let xValue = sparseIsY ? densePoint.value : sparsePoint.value
            let yValue = sparseIsY ? sparsePoint.value : densePoint.value
            return SessionPIDRelationship.Point(id: sparsePoint.id, x: xValue, y: yValue)
        }
    }

    /// 横軸の各点へ許容窓以内で最も近い縦軸点を二分探索で対応付けます。
    ///
    /// 責務: 空配列を安全に除外し、2件の時系列を順序を保った近接時刻の散布点へ変換します。
    static func nearestPoints(
        xSeries: SessionPIDSeries,
        ySeries: SessionPIDSeries,
        maxGap: TimeInterval = 3.0
    ) -> [SessionPIDRelationship.Point] {
        guard !xSeries.points.isEmpty, !ySeries.points.isEmpty else { return [] }
        return xSeries.points.compactMap { xPoint in
            guard let yPoint = nearestPoint(to: xPoint.observedAt, in: ySeries.points),
                  abs(yPoint.observedAt.timeIntervalSince(xPoint.observedAt)) <= maxGap else {
                return nil
            }
            return SessionPIDRelationship.Point(id: xPoint.id, x: xPoint.value, y: yPoint.value)
        }
    }

    /// 観測時刻昇順配列から指定時刻に最も近い観測点を二分探索で返します。
    ///
    /// 責務: 空配列時は `nil` とし、対数時間で最近傍観測点を返します。
    private static func nearestPoint(
        to targetDate: Date,
        in sortedPoints: [SessionPIDSeries.Point]
    ) -> SessionPIDSeries.Point? {
        guard !sortedPoints.isEmpty else { return nil }
        var low = 0
        var high = sortedPoints.count - 1
        while low < high {
            let mid = (low + high) / 2
            if sortedPoints[mid].observedAt < targetDate {
                low = mid + 1
            } else {
                high = mid
            }
        }
        guard low > 0 else { return sortedPoints[0] }
        let prev = sortedPoints[low - 1]
        let curr = sortedPoints[low]
        let prevGap = abs(prev.observedAt.timeIntervalSince(targetDate))
        let currGap = abs(curr.observedAt.timeIntervalSince(targetDate))
        return prevGap <= currGap ? prev : curr
    }
}
