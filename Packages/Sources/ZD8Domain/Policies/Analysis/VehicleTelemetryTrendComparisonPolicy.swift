import Foundation

/// 同一車両の過去セッション群へロバスト統計を適用し、傾向比較を構築する決定論的ポリシーです。
nonisolated public struct VehicleTelemetryTrendComparisonPolicy: Sendable {
    /// セッション資格選別の集計中間結果です。
    private struct PartitionedSessions {
        var eligible: [VehicleTelemetrySessionEntry] = []
        var incompleteCount = 0
        var removedRawCount = 0
        var noValidSampleCount = 0
        var environmentFilteredCount = 0
        var interruptedCount = 0
    }

    /// 比較に必要な最小参照セッション数です。
    public let minimumReferenceSessionCount: Int
    /// 指標単位で比較を許可する最小参照セッション数です。
    public let minimumMetricReferenceSessionCount: Int
    /// 参照中央値に対する相対尺度フロア比率です。
    public let relativeScaleFloorRatio: Double
    /// ゼロ除算防止用の最小絶対尺度フロアです。
    public let minimumScaleFloor: Double
    /// 有意な乖離および継続判定に使用するロバスト乖離閾値です。
    public let persistentDeviationThreshold: Double

    /// 閾値と尺度フロアを指定してポリシーを初期化します。
    ///
    /// 責務: 比較最小件数・尺度フロア・継続乖離閾値を決定論的パラメータとして固定します。
    /// - Parameters:
    ///   - minimumReferenceSessionCount: 参照側の最小セッション数（既定は3）。
    ///   - minimumMetricReferenceSessionCount: 指標ごとの最小参照セッション数（既定は3）。
    ///   - relativeScaleFloorRatio: 中央値に対する尺度フロア比率（既定は0.01）。
    ///   - minimumScaleFloor: 最小絶対尺度フロア（既定は0.1）。
    ///   - persistentDeviationThreshold: 継続判定の乖離閾値（既定は1.5）。
    public init(
        minimumReferenceSessionCount: Int = 3,
        minimumMetricReferenceSessionCount: Int = 3,
        relativeScaleFloorRatio: Double = 0.01,
        minimumScaleFloor: Double = 0.1,
        persistentDeviationThreshold: Double = 1.5
    ) {
        self.minimumReferenceSessionCount = max(1, minimumReferenceSessionCount)
        self.minimumMetricReferenceSessionCount = max(1, minimumMetricReferenceSessionCount)
        self.relativeScaleFloorRatio = max(0, relativeScaleFloorRatio)
        self.minimumScaleFloor = max(1e-6, minimumScaleFloor)
        self.persistentDeviationThreshold = max(0.5, persistentDeviationThreshold)
    }

    /// 同一車両のセッション群と環境フィルタから過去傾向比較を実行します。
    ///
    /// 責務: 未終了・ローカル未保持・他車両セッションを除外し、最小参照数確認後にロバスト比較を算出します。
    /// - Parameters:
    ///   - vehicleID: 対象車両の安定識別子。
    ///   - entries: セッションと観察結果の組一覧。
    ///   - environmentFilter: 適用する走行環境フィルタ。
    /// - Returns: 傾向比較結果。参照不足時は `.insufficientData` かつ `overallChangeScore == nil`。
    public func compare(
        vehicleID: VehicleID,
        entries: [VehicleTelemetrySessionEntry],
        environmentFilter: EnvironmentConditionFilter = .all
    ) -> VehicleTelemetryTrendComparison {
        let partitioned = partitionSessions(
            vehicleID: vehicleID,
            entries: entries,
            environmentFilter: environmentFilter
        )
        let sorted = partitioned.eligible.sorted { lhs, rhs in
            if lhs.session.startedAt != rhs.session.startedAt {
                return lhs.session.startedAt < rhs.session.startedAt
            }
            return lhs.session.id.rawValue.uuidString < rhs.session.id.rawValue.uuidString
        }

        let targetEntry = sorted.last
        let referenceEntries = sorted.count > 1 ? Array(sorted.dropLast()) : []
        let hasSufficientReferences = targetEntry != nil && referenceEntries.count >= minimumReferenceSessionCount

        let systemComparisons = buildSystemComparisons(
            target: targetEntry,
            references: referenceEntries,
            allowComparison: hasSufficientReferences
        )
        let comparedSystems = systemComparisons.filter { $0.status == .compared }
        let overallStatus: VehicleTelemetryTrendComparison.Status =
            (hasSufficientReferences && !comparedSystems.isEmpty) ? .compared : .insufficientData
        let overallScore = overallStatus == .compared ? aggregateScore(from: comparedSystems) : nil
        let persistence = resolveOverallPersistence(status: overallStatus, comparedSystems: comparedSystems)
        let confidence = computeDataConfidence(
            target: targetEntry,
            referenceCount: referenceEntries.count,
            comparedSystemCount: comparedSystems.count,
            interruptedIncludedCount: partitioned.interruptedCount
        )
        let sessionPoints = buildSessionPoints(from: sorted)

        return VehicleTelemetryTrendComparison(
            vehicleID: vehicleID,
            appliedFilter: environmentFilter,
            status: overallStatus,
            minimumReferenceSessionCount: minimumReferenceSessionCount,
            totalInputSessionCount: entries.count,
            eligibleSessionCount: sorted.count,
            referenceSessionCount: referenceEntries.count,
            excludedIncompleteSessionCount: partitioned.incompleteCount,
            excludedRemovedRawSessionCount: partitioned.removedRawCount,
            excludedNoValidSampleSessionCount: partitioned.noValidSampleCount,
            excludedByEnvironmentFilterCount: partitioned.environmentFilteredCount,
            interruptedIncludedSessionCount: partitioned.interruptedCount,
            targetSessionID: targetEntry?.session.id,
            targetSessionDate: targetEntry?.session.startedAt,
            overallChangeScore: overallScore,
            persistence: persistence,
            dataConfidence: confidence,
            systemComparisons: systemComparisons,
            sessionPoints: sessionPoints
        )
    }

    /// セッションの資格・保管状態・環境条件を検査して有効リストと除外件数へ振り分けます。
    ///
    /// 責務: 他車両・未終了・Raw未保持・環境不一致セッションを透明に除外計上します。
    private func partitionSessions(
        vehicleID: VehicleID,
        entries: [VehicleTelemetrySessionEntry],
        environmentFilter: EnvironmentConditionFilter
    ) -> PartitionedSessions {
        var result = PartitionedSessions()
        for entry in entries {
            guard entry.session.vehicle?.id == vehicleID else {
                continue
            }
            if entry.session.endedAt == nil {
                result.incompleteCount += 1
                continue
            }
            let localState = entry.session.rawLogSummary.localState
            if localState == .removed || localState == .empty {
                result.removedRawCount += 1
                continue
            }
            if entry.observation.validNumericSampleCount <= 0 {
                result.noValidSampleCount += 1
                continue
            }
            guard matchesEnvironmentFilter(entry.observation.environmentSummary, filter: environmentFilter) else {
                result.environmentFilteredCount += 1
                continue
            }
            if entry.session.status == .interrupted {
                result.interruptedCount += 1
            }
            result.eligible.append(entry)
        }
        return result
    }

    /// 走行環境フィルタにセッションの環境要約が一致するかを判定します。
    ///
    /// 責務: 条件指定時は該当環境要約を持つセッションのみを通過させ、環境未取得は対象外とします。
    private func matchesEnvironmentFilter(
        _ summary: SessionTelemetryEnvironmentSummary?,
        filter: EnvironmentConditionFilter
    ) -> Bool {
        switch filter {
        case .all:
            return true
        case .dryAndCalm:
            guard let summary else { return false }
            return !summary.isRainOrStrongWind
        case .rainOrStrongWind:
            guard let summary else { return false }
            return summary.isRainOrStrongWind
        }
    }

    /// 5系統すべての傾向比較結果を構築します。
    ///
    /// 責務: 各系統の取得指標について参照群とのロバスト乖離と継続性を計算します。
    private func buildSystemComparisons(
        target: VehicleTelemetrySessionEntry?,
        references: [VehicleTelemetrySessionEntry],
        allowComparison: Bool
    ) -> [VehicleTelemetryTrendComparison.SystemComparison] {
        TelemetryObservationSystem.allCases
            .sorted { $0.displayOrder < $1.displayOrder }
            .map { system in
                buildSingleSystemComparison(
                    system: system,
                    target: target,
                    references: references,
                    allowComparison: allowComparison
                )
            }
    }

    /// 1系統分の比較結果を構築します。
    ///
    /// 責務: 対象セッションの系統指標群を比較し、系統内の最大絶対乖離・主方向・継続性を集約します。
    private func buildSingleSystemComparison(
        system: TelemetryObservationSystem,
        target: VehicleTelemetrySessionEntry?,
        references: [VehicleTelemetrySessionEntry],
        allowComparison: Bool
    ) -> VehicleTelemetryTrendComparison.SystemComparison {
        let targetMetrics = target?.observation.systemObservation(for: system)?.allMetrics ?? []
        let metricComparisons = targetMetrics.map { metric in
            compareMetric(
                metric: metric,
                references: references,
                allowComparison: allowComparison
            )
        }
        let comparedMetrics = metricComparisons.filter { $0.status == .compared }
        guard allowComparison, !comparedMetrics.isEmpty else {
            return VehicleTelemetryTrendComparison.SystemComparison(
                system: system,
                status: .insufficientData,
                comparedMetricCount: 0,
                maxAbsoluteDeviation: nil,
                dominantDirection: .insufficientData,
                persistence: .insufficientData,
                metricComparisons: metricComparisons
            )
        }
        let maxAbs = comparedMetrics.compactMap(\.absoluteDeviation).max()
        let persistence: VehicleTelemetryTrendComparison.Persistence =
            comparedMetrics.contains { $0.persistence == .persistent } ? .persistent : .singleSession
        let direction = resolveSystemDirection(from: comparedMetrics)
        return VehicleTelemetryTrendComparison.SystemComparison(
            system: system,
            status: .compared,
            comparedMetricCount: comparedMetrics.count,
            maxAbsoluteDeviation: maxAbs,
            dominantDirection: direction,
            persistence: persistence,
            metricComparisons: metricComparisons
        )
    }

    /// 単一PID指標の参照群に対するロバスト乖離と継続性を計算します。
    ///
    /// 責務: 参照中央値・IQR/MAD・フロア適用後乖離度および連続セッション反復を算出します。
    private func compareMetric(
        metric: SessionTelemetryObservation.MetricObservation,
        references: [VehicleTelemetrySessionEntry],
        allowComparison: Bool
    ) -> VehicleTelemetryTrendComparison.MetricComparison {
        let referenceMedians = references.compactMap { entry in
            entry.observation.metricObservation(for: metric.request)?.statistics.median
        }
        guard allowComparison,
              referenceMedians.count >= minimumMetricReferenceSessionCount,
              let refStats = TelemetryMetricStatistics.compute(from: referenceMedians) else {
            return VehicleTelemetryTrendComparison.MetricComparison(
                request: metric.request,
                system: metric.system,
                nameKey: metric.nameKey,
                unit: metric.unit,
                referenceSessionCount: referenceMedians.count,
                referenceMedian: nil,
                referenceIQR: nil,
                referenceMAD: nil,
                targetMedian: metric.statistics.median,
                robustDeviation: nil,
                persistence: .insufficientData,
                status: .insufficientData
            )
        }

        let effectiveScale = resolveEffectiveScale(stats: refStats)
        let deviation = (metric.statistics.median - refStats.median) / effectiveScale
        let persistence = resolveMetricPersistence(
            request: metric.request,
            currentDeviation: deviation,
            referenceMedian: refStats.median,
            effectiveScale: effectiveScale,
            references: references
        )
        return VehicleTelemetryTrendComparison.MetricComparison(
            request: metric.request,
            system: metric.system,
            nameKey: metric.nameKey,
            unit: metric.unit,
            referenceSessionCount: referenceMedians.count,
            referenceMedian: refStats.median,
            referenceIQR: refStats.iqr,
            referenceMAD: refStats.mad,
            targetMedian: metric.statistics.median,
            robustDeviation: deviation,
            persistence: persistence,
            status: .compared
        )
    }

    /// ゼロ除算防止フロアを含む有効尺度を算出します。
    ///
    /// 責務: IQRを基準尺度とし、ゼロまたは極小時は相対・絶対の最小フロア値を保証します。
    private func resolveEffectiveScale(stats: TelemetryMetricStatistics) -> Double {
        let floor = max(abs(stats.median) * relativeScaleFloorRatio, minimumScaleFloor)
        return max(stats.iqr, floor)
    }

    /// 直近参照セッションと今回セッションの連続性を判定します。
    ///
    /// 責務: 連続2セッション以上で閾値超の同方向乖離が起きた場合に `.persistent` を返します。
    private func resolveMetricPersistence(
        request: OBDPIDRequest,
        currentDeviation: Double,
        referenceMedian: Double,
        effectiveScale: Double,
        references: [VehicleTelemetrySessionEntry]
    ) -> VehicleTelemetryTrendComparison.Persistence {
        guard abs(currentDeviation) >= persistentDeviationThreshold,
              let previousEntry = references.last,
              let previousValue = previousEntry.observation.metricObservation(for: request)?.statistics.median else {
            return .singleSession
        }
        let baselineStats = priorBaselineStats(for: request, priorReferences: Array(references.dropLast()))
        let prevBaselineMedian = baselineStats?.median ?? referenceMedian
        let prevScale = baselineStats.map(resolveEffectiveScale(stats:)) ?? effectiveScale
        let previousDeviation = (previousValue - prevBaselineMedian) / prevScale
        let sameDirection = (previousDeviation > 0 && currentDeviation > 0)
            || (previousDeviation < 0 && currentDeviation < 0)
        if sameDirection && abs(previousDeviation) >= persistentDeviationThreshold {
            return .persistent
        }
        return .singleSession
    }

    /// 直前セッションを除いた参照群の統計値を算出します。
    ///
    /// 責務: 連続乖離判定時に直前セッション自身の影響を除いた基準統計を計算します。
    private func priorBaselineStats(
        for request: OBDPIDRequest,
        priorReferences: [VehicleTelemetrySessionEntry]
    ) -> TelemetryMetricStatistics? {
        let values = priorReferences.compactMap { entry in
            entry.observation.metricObservation(for: request)?.statistics.median
        }
        guard values.count >= minimumMetricReferenceSessionCount else { return nil }
        return TelemetryMetricStatistics.compute(from: values)
    }

    /// 系統内の比較済み指標群から主な乖離方向を決定します。
    ///
    /// 責務: 系統内で最も大きく乖離した指標の符号から系統の方向性を要約します。
    private func resolveSystemDirection(
        from metrics: [VehicleTelemetryTrendComparison.MetricComparison]
    ) -> VehicleTelemetryTrendComparison.DeviationDirection {
        guard let dominant = metrics.max(by: { ($0.absoluteDeviation ?? 0) < ($1.absoluteDeviation ?? 0) }),
              let deviation = dominant.robustDeviation else {
            return .insufficientData
        }
        if abs(deviation) < persistentDeviationThreshold {
            return .neutral
        }
        return deviation > 0 ? .higher : .lower
    }

    /// 単純算術平均を排した非隠蔽総合変化スコアを計算します。
    ///
    /// 責務: 系統最大乖離を主軸に据え、RMSと継続反復重みを合成して1系統の大乖離を隠さないスコアを算出します。
    private func aggregateScore(from comparedSystems: [VehicleTelemetryTrendComparison.SystemComparison]) -> Double {
        let maxDeviations = comparedSystems.compactMap(\.maxAbsoluteDeviation)
        guard let peakDeviation = maxDeviations.max(), !maxDeviations.isEmpty else {
            return 0
        }
        let meanSquare = maxDeviations.reduce(0.0) { $0 + $1 * $1 } / Double(maxDeviations.count)
        let rmsDeviation = sqrt(meanSquare)
        let persistentCount = comparedSystems.filter { $0.persistence == .persistent }.count
        let persistenceMultiplier = 1.0 + 0.15 * Double(persistentCount)
        return (0.70 * peakDeviation + 0.30 * rmsDeviation) * persistenceMultiplier
    }

    /// 全体の継続性を集約します。
    ///
    /// 責務: 比較不能時は `.insufficientData`、いずれかの系統が継続乖離なら `.persistent` を返します。
    private func resolveOverallPersistence(
        status: VehicleTelemetryTrendComparison.Status,
        comparedSystems: [VehicleTelemetryTrendComparison.SystemComparison]
    ) -> VehicleTelemetryTrendComparison.Persistence {
        guard status == .compared else { return .insufficientData }
        return comparedSystems.contains { $0.persistence == .persistent } ? .persistent : .singleSession
    }

    /// 変化スコアと独立したデータ信頼度（0.0〜1.0）を計算します。
    ///
    /// 責務: 参照件数・比較可能系統数・カバレッジ・中断セッション割合から信頼度を算出します。
    private func computeDataConfidence(
        target: VehicleTelemetrySessionEntry?,
        referenceCount: Int,
        comparedSystemCount: Int,
        interruptedIncludedCount: Int
    ) -> Double {
        guard let target else { return 0 }
        let expectedBaseline = max(target.observation.coverage.baselineExpectedPIDCount, 1)
        let coverageRatio = min(1.0, Double(target.observation.coverage.observedPIDCount) / Double(expectedBaseline))
        if referenceCount < minimumReferenceSessionCount || comparedSystemCount == 0 {
            let partialReferenceFactor = Double(referenceCount) / Double(minimumReferenceSessionCount)
            return min(0.3, 0.3 * coverageRatio * partialReferenceFactor)
        }
        let referenceFactor = min(1.0, Double(referenceCount) / Double(minimumReferenceSessionCount * 2))
        let systemFactor = Double(comparedSystemCount) / Double(TelemetryObservationSystem.allCases.count)
        let interruptionPenalty = 1.0 - min(0.3, 0.08 * Double(interruptedIncludedCount))
        let raw = (0.4 * referenceFactor + 0.35 * systemFactor + 0.25 * coverageRatio) * interruptionPenalty
        return min(1.0, max(0.0, raw))
    }

    /// 時系列トレンドグラフ用の推移点一覧を構築します。
    ///
    /// 責務: 過去の各有効セッション時点において、それ以前を参照群とした際の系統乖離推移を算出します。
    private func buildSessionPoints(
        from sortedEntries: [VehicleTelemetrySessionEntry]
    ) -> [VehicleTelemetryTrendComparison.SessionPoint] {
        var points: [VehicleTelemetryTrendComparison.SessionPoint] = []
        points.reserveCapacity(sortedEntries.count)
        for index in sortedEntries.indices {
            let entry = sortedEntries[index]
            let prior = Array(sortedEntries.prefix(index))
            let pointScores = computePointScores(target: entry, references: prior)
            points.append(
                VehicleTelemetryTrendComparison.SessionPoint(
                    sessionID: entry.session.id,
                    startedAt: entry.session.startedAt,
                    isInterrupted: entry.session.status == .interrupted,
                    systemMaxDeviations: pointScores.systemMaxDeviations,
                    overallChangeScore: pointScores.overallScore
                )
            )
        }
        return points
    }

    /// 時系列1点分の系統乖離マップと総合スコアを計算します。
    ///
    /// 責務: 最小参照数以上が揃っている点について系統最大乖離と非隠蔽総合スコアを算出します。
    private func computePointScores(
        target: VehicleTelemetrySessionEntry,
        references: [VehicleTelemetrySessionEntry]
    ) -> (systemMaxDeviations: [TelemetryObservationSystem: Double], overallScore: Double?) {
        guard references.count >= minimumReferenceSessionCount else {
            return ([:], nil)
        }
        let systemComparisons = buildSystemComparisons(
            target: target,
            references: references,
            allowComparison: true
        )
        let compared = systemComparisons.filter { $0.status == .compared }
        guard !compared.isEmpty else {
            return ([:], nil)
        }
        var map: [TelemetryObservationSystem: Double] = [:]
        for item in compared {
            if let maxDev = item.maxAbsoluteDeviation {
                map[item.system] = maxDev
            }
        }
        return (map, aggregateScore(from: compared))
    }
}
