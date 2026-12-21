import Foundation

/// 車両プロフィール・セッション観察群・環境要約・整備記録を統合して総括プロファイルを構築するポリシーです。
nonisolated public struct VehiclePerformanceProfilePolicy: Sendable {
    /// 蓄積対象1指標分の中間データです。
    private struct MetricAccumulator {
        var nameKey: String
        var unit: String
        var sessionMedians: [Double] = []
        var sessionP95s: [Double] = []
        var minValues: [Double] = []
        var maxValues: [Double] = []
        var totalSamples = 0
        var latestDate: Date?
        var latestMedian: Double?
    }

    /// 過去傾向比較を担当するポリシーです。
    private let trendPolicy: VehicleTelemetryTrendComparisonPolicy

    /// 傾向比較ポリシーを指定して初期化します。
    ///
    /// 責務: 車両総括の構築に使用する比較ポリシーを設定します。
    /// - Parameter trendPolicy: 使用する過去傾向比較ポリシー。
    public init(trendPolicy: VehicleTelemetryTrendComparisonPolicy = VehicleTelemetryTrendComparisonPolicy()) {
        self.trendPolicy = trendPolicy
    }

    /// 車両のセッション観察群・整備記録・環境フィルタから車両総括プロファイルを構築します。
    ///
    /// 責務: 個人識別情報を遮断しつつ、5系統蓄積統計・傾向比較・カバレッジ・環境集計・安全整備要約を統合します。
    /// - Parameters:
    ///   - vehicle: 登録車両プロフィール（動力分類・年式・IDのみ参照）。
    ///   - entries: 対象車両のセッションと単一観察結果一覧。
    ///   - maintenanceRecords: 登録済み整備記録一覧。
    ///   - environmentFilter: 適用する走行環境フィルタ。
    ///   - referenceDate: 経過日数算出の基準日時。
    /// - Returns: 統合された車両総括プロファイル。
    public func build(
        vehicle: VehicleProfile,
        entries: [VehicleTelemetrySessionEntry],
        maintenanceRecords: [MaintenanceRecord] = [],
        environmentFilter: EnvironmentConditionFilter = .all,
        referenceDate: Date = Date()
    ) -> VehiclePerformanceProfile {
        let vehicleEntries = entries.filter { $0.session.vehicle?.id == vehicle.id }
        let trendComparison = trendPolicy.compare(
            vehicleID: vehicle.id,
            entries: vehicleEntries,
            environmentFilter: environmentFilter
        )
        let eligibleEntries = filterEligibleEntries(
            entries: vehicleEntries,
            filter: environmentFilter
        )
        let systemProfiles = buildSystemProfiles(
            eligibleEntries: eligibleEntries,
            trendComparison: trendComparison
        )
        let overallCoverage = TelemetryObservationCoverage(
            systemCoverages: systemProfiles.map { $0.coverage }
        )
        let environmentAggregate = buildEnvironmentAggregate(from: vehicleEntries)
        let safeMaintenance = buildSafeMaintenanceSummaries(
            vehicleID: vehicle.id,
            records: maintenanceRecords,
            referenceDate: referenceDate
        )
        let referenceNotes = buildReferenceNotes(
            trendComparison: trendComparison,
            recentMaintenance: safeMaintenance
        )

        return VehiclePerformanceProfile(
            vehicleID: vehicle.id,
            powertrain: vehicle.powertrain,
            energySources: vehicle.energySources,
            modelYear: vehicle.modelYear,
            appliedFilter: environmentFilter,
            analyzedSessionCount: eligibleEntries.count,
            totalSessionCount: vehicleEntries.count,
            excludedIncompleteSessionCount: trendComparison.excludedIncompleteSessionCount,
            excludedRemovedRawSessionCount: trendComparison.excludedRemovedRawSessionCount,
            excludedNoValidSampleSessionCount: trendComparison.excludedNoValidSampleSessionCount,
            interruptedIncludedSessionCount: trendComparison.interruptedIncludedSessionCount,
            systemProfiles: systemProfiles,
            overallCoverage: overallCoverage,
            trendComparison: trendComparison,
            environmentAggregate: environmentAggregate,
            recentMaintenanceEvents: safeMaintenance,
            referenceNotes: referenceNotes
        )
    }

    /// 環境フィルタおよび有効資格を満たすセッション群を時系列昇順で抽出します。
    ///
    /// 責務: 蓄積統計計算の対象となる有効終了済み・Raw保持セッションのみを選別します。
    private func filterEligibleEntries(
        entries: [VehicleTelemetrySessionEntry],
        filter: EnvironmentConditionFilter
    ) -> [VehicleTelemetrySessionEntry] {
        entries.filter { entry in
            guard entry.session.endedAt != nil else { return false }
            let localState = entry.session.rawLogSummary.localState
            guard localState != .removed, localState != .empty else { return false }
            guard entry.observation.validNumericSampleCount > 0 else { return false }
            return matchesEnvironmentFilter(entry.observation.environmentSummary, filter: filter)
        }.sorted { lhs, rhs in
            if lhs.session.startedAt != rhs.session.startedAt {
                return lhs.session.startedAt < rhs.session.startedAt
            }
            return lhs.session.id.rawValue.uuidString < rhs.session.id.rawValue.uuidString
        }
    }

    /// 環境条件フィルタとの一致を判定します。
    ///
    /// 責務: 指定環境条件に応じたセッション選別ルールを適用します。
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

    /// 5系統すべての蓄積プロファイルを構築します。
    ///
    /// 責務: 各系統の指標蓄積統計・主要/その他分割・カバレッジ・傾向比較結果を統合します。
    private func buildSystemProfiles(
        eligibleEntries: [VehicleTelemetrySessionEntry],
        trendComparison: VehicleTelemetryTrendComparison
    ) -> [VehiclePerformanceProfile.SystemProfile] {
        let comparisonBySystem = Dictionary(
            uniqueKeysWithValues: trendComparison.systemComparisons.map { ($0.system, $0) }
        )
        return TelemetryObservationSystem.allCases
            .sorted { $0.displayOrder < $1.displayOrder }
            .map { system in
                let systemTrend = comparisonBySystem[system] ?? VehicleTelemetryTrendComparison.SystemComparison(
                    system: system,
                    status: .insufficientData,
                    comparedMetricCount: 0,
                    maxAbsoluteDeviation: nil,
                    dominantDirection: .insufficientData,
                    persistence: .insufficientData,
                    metricComparisons: []
                )
                return buildSingleSystemProfile(
                    system: system,
                    eligibleEntries: eligibleEntries,
                    systemTrend: systemTrend
                )
            }
    }

    /// 1系統分の蓄積プロファイルを構築します。
    ///
    /// 責務: 有効セッション群から系統内指標を集約し、優先順上位3件を主要指標へ割り当てます。
    private func buildSingleSystemProfile(
        system: TelemetryObservationSystem,
        eligibleEntries: [VehicleTelemetrySessionEntry],
        systemTrend: VehicleTelemetryTrendComparison.SystemComparison
    ) -> VehiclePerformanceProfile.SystemProfile {
        var accumulators: [OBDPIDRequest: MetricAccumulator] = [:]
        var excludedOutOfRangeCount = 0

        for entry in eligibleEntries {
            guard let sysObs = entry.observation.systemObservation(for: system) else { continue }
            excludedOutOfRangeCount += sysObs.coverage.excludedOutOfRangeCount
            for metric in sysObs.allMetrics {
                accumulate(metric: metric, sessionDate: entry.session.startedAt, into: &accumulators)
            }
        }

        let trendByRequest = Dictionary(
            uniqueKeysWithValues: systemTrend.metricComparisons.map { ($0.request, $0) }
        )
        let allSummaries = accumulators.compactMap { request, acc -> VehiclePerformanceProfile.AccumulatedMetricSummary? in
            makeAccumulatedSummary(
                request: request,
                system: system,
                accumulator: acc,
                trend: trendByRequest[request]
            )
        }

        let partitioned = system.partitionMetrics(allSummaries, requestOf: \.request)
        let primary = partitioned.primary.map { markPrimary($0, isPrimary: true) }
        let secondary = partitioned.secondary.map { markPrimary($0, isPrimary: false) }
        let observedRequests = Set(allSummaries.map(\.request))
        let missingBaseline = system.baselineExpectedRequests.filter { !observedRequests.contains($0) }
        let totalSamples = allSummaries.reduce(0) { $0 + $1.totalSampleCount }
        let coverage = SystemTelemetryCoverage(
            system: system,
            observedPIDCount: allSummaries.count,
            baselineExpectedPIDCount: system.baselineExpectedRequests.count,
            missingBaselinePIDs: missingBaseline,
            totalSampleCount: totalSamples,
            excludedOutOfRangeCount: excludedOutOfRangeCount
        )

        return VehiclePerformanceProfile.SystemProfile(
            system: system,
            primaryMetrics: primary,
            secondaryMetrics: secondary,
            coverage: coverage,
            trendComparison: systemTrend
        )
    }

    /// 1セッションの指標観察を蓄積バケットへ追加します。
    ///
    /// 責務: 中央値・p95・最小・最大・サンプル数・最新値を蓄積します。
    private func accumulate(
        metric: SessionTelemetryObservation.MetricObservation,
        sessionDate: Date,
        into accumulators: inout [OBDPIDRequest: MetricAccumulator]
    ) {
        var acc = accumulators[metric.request] ?? MetricAccumulator(
            nameKey: metric.nameKey,
            unit: metric.unit
        )
        acc.sessionMedians.append(metric.statistics.median)
        acc.sessionP95s.append(metric.statistics.p95)
        acc.minValues.append(metric.statistics.minimum)
        acc.maxValues.append(metric.statistics.maximum)
        acc.totalSamples += metric.statistics.sampleCount
        if acc.latestDate == nil || sessionDate >= (acc.latestDate ?? .distantPast) {
            acc.latestDate = sessionDate
            acc.latestMedian = metric.statistics.median
        }
        accumulators[metric.request] = acc
    }

    /// 蓄積バケットから1指標分の統合サマリーを生成します。
    ///
    /// 責務: 複数セッションの中央値群からロバスト代表値を算出し、比較結果を関連付けます。
    private func makeAccumulatedSummary(
        request: OBDPIDRequest,
        system: TelemetryObservationSystem,
        accumulator: MetricAccumulator,
        trend: VehicleTelemetryTrendComparison.MetricComparison?
    ) -> VehiclePerformanceProfile.AccumulatedMetricSummary? {
        guard let medianStats = TelemetryMetricStatistics.compute(from: accumulator.sessionMedians),
              let p95Stats = TelemetryMetricStatistics.compute(from: accumulator.sessionP95s),
              let minVal = accumulator.minValues.min(),
              let maxVal = accumulator.maxValues.max() else {
            return nil
        }
        return VehiclePerformanceProfile.AccumulatedMetricSummary(
            request: request,
            system: system,
            nameKey: accumulator.nameKey,
            unit: accumulator.unit,
            isPrimary: false,
            observedSessionCount: accumulator.sessionMedians.count,
            totalSampleCount: accumulator.totalSamples,
            accumulatedMedian: medianStats.median,
            accumulatedP95: p95Stats.p95,
            minimumValue: minVal,
            maximumValue: maxVal,
            latestSessionMedian: accumulator.latestMedian,
            trendComparison: trend
        )
    }

    /// 蓄積指標サマリーの `isPrimary` フラグを更新します。
    ///
    /// 責務: 主要指標フラグを確定させた新しい蓄積サマリーを返します。
    private func markPrimary(
        _ summary: VehiclePerformanceProfile.AccumulatedMetricSummary,
        isPrimary: Bool
    ) -> VehiclePerformanceProfile.AccumulatedMetricSummary {
        VehiclePerformanceProfile.AccumulatedMetricSummary(
            request: summary.request,
            system: summary.system,
            nameKey: summary.nameKey,
            unit: summary.unit,
            isPrimary: isPrimary,
            observedSessionCount: summary.observedSessionCount,
            totalSampleCount: summary.totalSampleCount,
            accumulatedMedian: summary.accumulatedMedian,
            accumulatedP95: summary.accumulatedP95,
            minimumValue: summary.minimumValue,
            maximumValue: summary.maximumValue,
            latestSessionMedian: summary.latestSessionMedian,
            trendComparison: summary.trendComparison
        )
    }

    /// 1〜2行環境要約用の集計メタを構築します。
    ///
    /// 責務: 対象車両の有効セッションから天候区分件数・平均外気温・最大風速を集計します。
    private func buildEnvironmentAggregate(
        from entries: [VehicleTelemetrySessionEntry]
    ) -> VehiclePerformanceProfile.EnvironmentAggregate {
        let validEntries = filterEligibleEntries(entries: entries, filter: .all)
        let summaries = validEntries.compactMap(\.observation.environmentSummary)
        let dryCount = summaries.filter { !$0.isRainOrStrongWind }.count
        let rainOrWindCount = summaries.filter(\.isRainOrStrongWind).count
        let temps = summaries.compactMap(\.averageTemperatureCelsius).filter(\.isFinite)
        let avgTemp = temps.isEmpty ? nil : temps.reduce(0, +) / Double(temps.count)
        let maxWind = summaries.compactMap(\.maxWindSpeedMetersPerSecond).filter(\.isFinite).max()
        let rainyCount = summaries.filter(\.hasRain).count
        return VehiclePerformanceProfile.EnvironmentAggregate(
            availableSnapshotSessionCount: summaries.count,
            dryAndCalmSessionCount: dryCount,
            rainOrStrongWindSessionCount: rainOrWindCount,
            averageTemperatureCelsius: avgTemp,
            maxWindSpeedMetersPerSecond: maxWind,
            rainySessionCount: rainyCount
        )
    }

    /// 自由記述・実施者情報を除外した安全な直近整備イベント要約（最大3件）を構築します。
    ///
    /// 責務: 削除済み・他車両の整備記録を除外し、作業種別・重さ・日時・距離のみを抽出します。
    private func buildSafeMaintenanceSummaries(
        vehicleID: VehicleID,
        records: [MaintenanceRecord],
        referenceDate: Date
    ) -> [VehiclePerformanceProfile.SafeMaintenanceSummary] {
        let filtered = records
            .filter { $0.vehicleID == vehicleID && $0.deletedAt == nil }
            .sorted { $0.performedAt > $1.performedAt }
            .prefix(3)
        return filtered.map { record in
            var seenWorkTypes: Set<MaintenanceWorkType> = []
            let uniqueWorkTypes = record.workItems.compactMap { item -> MaintenanceWorkType? in
                guard seenWorkTypes.insert(item.workType).inserted else { return nil }
                return item.workType
            }
            let daysSince = max(0, Int(floor(referenceDate.timeIntervalSince(record.performedAt) / 86_400)))
            return VehiclePerformanceProfile.SafeMaintenanceSummary(
                performedAt: record.performedAt,
                odometerKilometers: record.odometerKilometers,
                kind: record.kind,
                workTypes: uniqueWorkTypes,
                isDamageReport: record.isDamageReport,
                daysSincePerformed: daysSince
            )
        }
    }

    /// 比較除外状況・データ不足・直近重整備に関する構造化注記を生成します。
    ///
    /// 責務: 隠蔽せずに利用者へ明示すべき母数制約・補足を列挙します。
    private func buildReferenceNotes(
        trendComparison: VehicleTelemetryTrendComparison,
        recentMaintenance: [VehiclePerformanceProfile.SafeMaintenanceSummary]
    ) -> [VehiclePerformanceProfile.ReferenceNote] {
        var notes: [VehiclePerformanceProfile.ReferenceNote] = []
        if trendComparison.excludedIncompleteSessionCount > 0 {
            notes.append(.incompleteSessionsExcluded(trendComparison.excludedIncompleteSessionCount))
        }
        if trendComparison.excludedRemovedRawSessionCount > 0 {
            notes.append(.removedRawSessionsExcluded(trendComparison.excludedRemovedRawSessionCount))
        }
        if trendComparison.interruptedIncludedSessionCount > 0 {
            notes.append(.interruptedSessionsIncluded(trendComparison.interruptedIncludedSessionCount))
        }
        if trendComparison.status == .insufficientData {
            notes.append(
                .insufficientReferenceSessions(
                    current: trendComparison.referenceSessionCount,
                    required: trendComparison.minimumReferenceSessionCount
                )
            )
        }
        if let heavy = recentMaintenance.first(where: { $0.kind == .heavy }) {
            notes.append(.recentHeavyMaintenanceRecorded(daysAgo: heavy.daysSincePerformed))
        }
        return notes
    }
}
