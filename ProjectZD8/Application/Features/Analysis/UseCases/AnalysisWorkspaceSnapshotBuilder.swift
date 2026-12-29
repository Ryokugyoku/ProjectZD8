import Foundation
import ZD8Domain

/// キャッシュ済みセッション群・整備・交通規制・車両設定から全 6 系統の解析スナップショットを構築する純粋ビルダーです。
nonisolated enum AnalysisWorkspaceSnapshotBuilder {
    /// スナップショット構築に必要な不変入力一式です。
    struct Input: Sendable {
        /// 対象車両プロフィールです。
        let vehicle: VehicleProfile
        /// 車両に属する全有効セッションのキャッシュ要素（時刻昇順）です。
        let orderedSessions: [AnalysisCachedSession]
        /// 適用する共通フィルタ・補正条件です。
        let filter: AnalysisWorkspaceFilter
        /// 読み込み済みの整備統合サマリーです。
        let maintenanceSummary: AnalysisMaintenanceSummary
        /// 読み込み済みの全セッション交通規制サマリーです。
        let roadRegulationSummary: AnalysisRoadRegulationSummary
        /// 車両別対応 PID 一覧です。
        let vehicleCapabilities: [VehiclePIDCapability]
        /// 期間フィルタおよび構築時刻に用いる基準日時です。
        let referenceDate: Date
        /// 期間フィルタ計算に用いるカレンダーです。
        let calendar: Calendar
        /// 車両属性考慮済みの PID 定義マップです。
        var resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
        /// 車両別の手動採用元選択辞書です。
        var metricPreferences: [String: OBDPIDRequest] = [:]
        /// 対応 PID 群がカバーする共通指標キー集合です。
        var supportedCanonicalMetricKeys: Set<String> = []
    }

    /// 共通フィルタ適用・6 系統ポリシー実行・環境/交通規制/整備統合を行い `AnalysisWorkspaceSnapshot` を生成します。
    ///
    /// 責務: メモリ上のセッションキャッシュのみを用いて、ハブ＋5 詳細系統の全解析結果を一貫再計算します。
    /// - Parameter input: スナップショット構築入力。
    /// - Returns: 全 6 系統の解析結果を含む不変スナップショット。
    static func build(_ input: Input) -> AnalysisWorkspaceSnapshot {
        let filtered = filterSessions(
            input.orderedSessions,
            filter: input.filter,
            referenceDate: input.referenceDate,
            calendar: input.calendar
        )
        let analyzedSessions = filtered.filter(\.hasAnalyzableData)
        let pendingEstimate = computePendingEstimate(from: input.orderedSessions)

        let oilResolution = OilThermalPresetResolver.resolve(
            manualProfile: input.vehicle.analysisPreferences?.oilThermalProfile,
            maintenanceMetadata: input.maintenanceSummary.latestEngineOilMetadata
        )
        let engineResult = buildEngineResult(
            analyzedSessions: analyzedSessions,
            applyWeatherCorrection: input.filter.isWeatherCorrectionEnabled
        )
        let thermalResult = buildThermalResult(
            analyzedSessions: analyzedSessions,
            oilProfile: oilResolution.profile
        )
        let drivetrainResult = buildDrivetrainResult(
            analyzedSessions: analyzedSessions,
            profile: input.vehicle.analysisPreferences?.transmissionProfile,
            preferredATFRequest: input.metricPreferences[CanonicalMetricKey.atFluidTemperature.rawValue]
        )
        let drivingResult = buildDrivingResult(analyzedSessions: analyzedSessions)
        let electricalResult = buildElectricalResult(analyzedSessions: analyzedSessions)
        let extendedOutput = AnalysisWorkspaceExtendedSnapshotBuilder.build(
            analyzedSessions: analyzedSessions,
            resolvedDefinitions: input.resolvedDefinitions
        )
        let envAggregate = buildEnvironmentAggregate(filteredSessions: filtered, weatherFilter: input.filter.weather)
        let filteredRoadReg = AnalysisRoadRegulationSummary.aggregate(
            sessionIDs: filtered.map(\.session.id),
            hasActiveDatasets: input.roadRegulationSummary.hasActiveDatasets,
            sessionSummariesByID: input.roadRegulationSummary.sessionSummariesByID
        )
        let hubInputs = makeHubInputs(
            totalSessionCount: filtered.count,
            analyzedSessionCount: analyzedSessions.count,
            pendingEstimate: pendingEstimate,
            totalDistanceKilometers: drivingResult.totalDistanceKilometers,
            weatherFilter: input.filter.weather,
            engine: engineResult,
            thermal: thermalResult,
            drivetrain: drivetrainResult,
            driving: drivingResult,
            electrical: electricalResult,
            maintenance: input.maintenanceSummary,
            extendedSnapshot: extendedOutput.extendedSnapshot,
            extendedSampleCountsBySystem: extendedOutput.extendedSampleCountsBySystem
        )
        let hubSummary = AnalysisHubSummaryPolicy().summarize(hubInputs)

        return AnalysisWorkspaceSnapshot(
            vehicleID: input.vehicle.id,
            totalVehicleSessionCount: input.orderedSessions.count,
            filteredSessionCount: filtered.count,
            analyzedSessionCount: analyzedSessions.count,
            pendingDownloadEstimate: pendingEstimate,
            appliedFilter: input.filter,
            oilThermalResolution: oilResolution,
            hubSummary: hubSummary,
            engineCombustion: engineResult,
            thermalManagement: thermalResult,
            drivetrain: drivetrainResult,
            drivingBehavior: drivingResult,
            electricalHealth: electricalResult,
            environmentAggregate: envAggregate,
            roadRegulationSummary: filteredRoadReg,
            maintenanceSummary: input.maintenanceSummary,
            vehicleCapabilities: input.vehicleCapabilities,
            resolvedDefinitions: input.resolvedDefinitions,
            supportedCanonicalMetricKeys: input.supportedCanonicalMetricKeys,
            extendedDiagnostics: extendedOutput.extendedSnapshot,
            computedAt: input.referenceDate
        )
    }

    /// 期間フィルタと共通天候フィルタを適用したセッション列を返します。
    ///
    /// 責務: 開始時刻と環境要約に基づいて対象セッションを絞り込みます。
    private static func filterSessions(
        _ sessions: [AnalysisCachedSession],
        filter: AnalysisWorkspaceFilter,
        referenceDate: Date,
        calendar: Calendar
    ) -> [AnalysisCachedSession] {
        sessions.filter { cached in
            filter.period.includes(cached.session.startedAt, referenceDate: referenceDate, calendar: calendar)
                && filter.weather.matches(summary: cached.environmentSummary)
        }
    }

    /// 車両の全セッションキャッシュから未ダウンロード（`.removed`）見積りを算出します。
    ///
    /// 責務: `BatchRawDownloadEstimate` と同じ基準で残件数・推定容量を最新化します。
    private static func computePendingEstimate(from sessions: [AnalysisCachedSession]) -> BatchRawDownloadEstimate {
        let removed = sessions
            .filter { $0.session.rawLogSummary.localState == .removed && !$0.hasAnalyzableData }
            .map(\.session)
            .sorted { lhs, rhs in
                if lhs.startedAt != rhs.startedAt {
                    return lhs.startedAt > rhs.startedAt
                }
                return lhs.id.rawValue.uuidString < rhs.id.rawValue.uuidString
            }
        let totalBytes = removed.reduce(into: Int64(0)) { partial, session in
            partial += max(0, session.rawLogSummary.byteCount)
        }
        return BatchRawDownloadEstimate(
            targetSessionIDs: removed.map(\.id),
            totalEstimatedBytes: totalBytes
        )
    }

    /// エンジン燃焼解析を実行します。
    ///
    /// 責務: 気象補正トグルがオフの場合は環境要約を渡さず生値ベースで算出します。
    private static func buildEngineResult(
        analyzedSessions: [AnalysisCachedSession],
        applyWeatherCorrection: Bool
    ) -> EngineCombustionAnalysisResult {
        let inputs = analyzedSessions.map { cached in
            EngineCombustionSessionInput(
                sessionID: cached.session.id,
                startedAt: cached.session.startedAt,
                samples: cached.telemetrySamples,
                environmentSummary: applyWeatherCorrection ? cached.environmentSummary : nil
            )
        }
        return EngineCombustionAnalysisPolicy().analyze(sessions: inputs)
    }

    /// 熱マネジメント解析を実行します。
    ///
    /// 責務: 解決済みオイル熱負荷プロファイルを適用して帯別負荷・未暖気・冷却回復・水温帯を算出します。
    private static func buildThermalResult(
        analyzedSessions: [AnalysisCachedSession],
        oilProfile: OilThermalThresholdProfile
    ) -> ThermalManagementAnalysisResult {
        let inputs = analyzedSessions.map { cached in
            ThermalManagementSessionInput(
                sessionID: cached.session.id,
                startedAt: cached.session.startedAt,
                endedAt: cached.session.endedAt,
                samples: cached.telemetrySamples
            )
        }
        return ThermalManagementAnalysisPolicy().analyze(sessions: inputs, oilProfile: oilProfile)
    }

    /// 駆動・トランスミッション解析を実行します。
    ///
    /// 責務: 車両の手動/自動トランスミッション設定と AT 油温採用元選択を適用して集計します。
    private static func buildDrivetrainResult(
        analyzedSessions: [AnalysisCachedSession],
        profile: TransmissionAnalysisProfile?,
        preferredATFRequest: OBDPIDRequest?
    ) -> DrivetrainAnalysisResult {
        let inputs = analyzedSessions.map { cached in
            DrivetrainAnalysisSessionInput(
                sessionID: cached.session.id,
                startedAt: cached.session.startedAt,
                endedAt: cached.session.endedAt,
                samples: cached.telemetrySamples
            )
        }
        return DrivetrainAnalysisPolicy().analyze(
            sessions: inputs,
            profile: profile,
            preferredATFRequest: preferredATFRequest
        )
    }

    /// 走行・ドライビング解析を実行します。
    ///
    /// 責務: テレメトリ・GPS 標高速度・環境要約を投入し、シビアコンディション・燃費分解・運転スタイルを算出します。
    private static func buildDrivingResult(
        analyzedSessions: [AnalysisCachedSession]
    ) -> DrivingBehaviorAnalysisResult {
        let inputs = analyzedSessions.map { cached in
            DrivingBehaviorSessionInput(
                sessionID: cached.session.id,
                startedAt: cached.session.startedAt,
                endedAt: cached.session.endedAt,
                distanceKilometers: cached.session.recordedDistanceKilometers,
                telemetrySamples: cached.telemetrySamples,
                elevationSpeedSamples: cached.elevationSpeedSamples,
                environmentSummary: cached.environmentSummary
            )
        }
        return DrivingBehaviorAnalysisPolicy().analyze(sessions: inputs)
    }

    /// 電装・ヘルス解析を実行します。
    ///
    /// 責務: ECU 電圧 3 ライン・外気温・MIL/消去距離を投入して電装傾向と充電収支を算出します。
    private static func buildElectricalResult(
        analyzedSessions: [AnalysisCachedSession]
    ) -> ElectricalHealthAnalysisResult {
        let inputs = analyzedSessions.map { cached in
            ElectricalHealthSessionInput(
                sessionID: cached.session.id,
                startedAt: cached.session.startedAt,
                endedAt: cached.session.endedAt,
                distanceKilometers: cached.session.recordedDistanceKilometers,
                environmentSummary: cached.environmentSummary,
                samples: cached.electricalSamples,
                milOnDistanceKilometers: cached.milOnDistanceKilometers,
                distanceSinceCodesClearedKilometers: cached.distanceSinceCodesClearedKilometers
            )
        }
        return ElectricalHealthAnalysisPolicy().analyze(sessions: inputs)
    }

    /// WeatherKit 全 8 項目の横断環境集計を構築します。
    ///
    /// 責務: フィルタ対象セッションの環境スナップショットと OBD 外気温を集計します。
    private static func buildEnvironmentAggregate(
        filteredSessions: [AnalysisCachedSession],
        weatherFilter: AnalysisWeatherFilter
    ) -> AnalysisEnvironmentAggregate {
        var snapshots: [ConnectionSessionID: DrivingEnvironmentSnapshot] = [:]
        var obdAmbients: [ConnectionSessionID: Double] = [:]
        for cached in filteredSessions {
            if let snapshot = cached.environmentSnapshot {
                snapshots[cached.session.id] = snapshot
            }
            if let ambient = cached.obdAmbientCelsius {
                obdAmbients[cached.session.id] = ambient
            }
        }
        return AnalysisEnvironmentAggregator.aggregate(
            snapshots: snapshots,
            obdAmbientBySessionID: obdAmbients,
            filter: weatherFilter
        )
    }

    /// 5 系統解析結果・拡張サンプル数と整備サマリーから全体解析ハブ入力を構築します。
    ///
    /// 責務: 系統ごとのデータ有無・観察安定スコア・注目トピック件数・拡張観察件数を `AnalysisHubDomainInputs` へ集約します。
    private static func makeHubInputs(
        totalSessionCount: Int,
        analyzedSessionCount: Int,
        pendingEstimate: BatchRawDownloadEstimate,
        totalDistanceKilometers: Double,
        weatherFilter: AnalysisWeatherFilter,
        engine: EngineCombustionAnalysisResult,
        thermal: ThermalManagementAnalysisResult,
        drivetrain: DrivetrainAnalysisResult,
        driving: DrivingBehaviorAnalysisResult,
        electrical: ElectricalHealthAnalysisResult,
        maintenance: AnalysisMaintenanceSummary,
        extendedSnapshot: AnalysisWorkspaceExtendedSnapshot? = nil,
        extendedSampleCountsBySystem: [AnalysisHubSystemKind: Int] = [:]
    ) -> AnalysisHubDomainInputs {
        let standardInputs = [
            makeEngineSystemInput(engine),
            makeThermalSystemInput(thermal),
            makeDrivetrainSystemInput(drivetrain),
            makeDrivingSystemInput(driving),
            makeElectricalSystemInput(electrical)
        ]
        let systemInputs = AnalysisWorkspaceExtendedSnapshotBuilder.mergeHubSystemInputs(
            standardInputs,
            extendedSnapshot: extendedSnapshot,
            extendedSampleCountsBySystem: extendedSampleCountsBySystem
        )
        return AnalysisHubDomainInputs(
            totalSessionCount: totalSessionCount,
            analyzedSessionCount: analyzedSessionCount,
            pendingDownloadSessionCount: pendingEstimate.totalCount,
            pendingDownloadEstimatedBytes: pendingEstimate.totalEstimatedBytes,
            totalDistanceKilometers: totalDistanceKilometers,
            appliedWeatherFilter: weatherFilter,
            systemInputs: systemInputs,
            maintenanceCareItemCount: maintenance.careItemCount,
            maintenanceAttentionCount: maintenance.attentionCount
        )
    }

    /// エンジン系統のハブ入力を生成します。
    ///
    /// 責務: 燃焼・アイドル・減速負圧・点火・O2 の取得有無と偏位からスコアと注目件数を算出します。
    private static func makeEngineSystemInput(_ result: EngineCombustionAnalysisResult) -> AnalysisHubDomainInputs.SystemInput {
        let o2Samples = result.oxygenSensorFluctuation.map { $0.upstreamSampleCount + $0.downstreamSampleCount } ?? 0
        let ltftSamples = result.ltftAirDensity.weatherCorrectedSampleCount + result.ltftAirDensity.uncorrectedSampleCount
        let totalSamples = ltftSamples + result.warmIdle.sampleCount + result.decelerationVacuum.sampleCount
            + result.ignitionMargin.sampleCount + o2Samples
        let hasData = totalSamples > 0
        guard hasData else {
            return .init(kind: .engine, hasData: false, highlightSummaryKey: "analysis.hub.system.insufficient_data")
        }
        var score = 100.0
        var attention = 0
        if let ltft = result.ltftAirDensity.correctedLTFTDeviationPercent {
            let excess = max(0.0, abs(ltft) - 3.0)
            score -= min(35.0, excess * 4.5)
        }
        if result.ltftAirDensity.tendency == .leanSideDeviation || result.ltftAirDensity.tendency == .richSideDeviation {
            attention += 1
        }
        if let idleStd = result.warmIdle.engineSpeedStandardDeviationRPM, idleStd > 45.0 {
            score -= min(15.0, (idleStd - 45.0) * 0.25)
        }
        if let o2Ratio = result.oxygenSensorFluctuation?.fluctuationRatio, o2Ratio >= 0.70 {
            score -= min(20.0, (o2Ratio - 0.70) * 40.0)
            attention += 1
        }
        let key = attention > 0 ? "analysis.hub.system.engine.highlight.attention" : "analysis.hub.system.engine.highlight.stable"
        return .init(
            kind: .engine,
            hasData: true,
            observationStabilityScore: min(max(score, 0.0), 100.0),
            sampleCount: totalSamples,
            highlightSummaryKey: key,
            attentionTopicCount: attention
        )
    }

    /// 熱マネジメント系統のハブ入力を生成します。
    ///
    /// 責務: 油温熱負荷指数・未暖気イベント・巡航水温安定帯からスコアと注目件数を算出します。
    private static func makeThermalSystemInput(_ result: ThermalManagementAnalysisResult) -> AnalysisHubDomainInputs.SystemInput {
        let totalSamples = (result.oilThermalLoad?.sampleCount ?? 0)
            + result.coldRunStress.sampleCount
            + result.coolingRecovery.sampleCount
            + result.cruiseCoolantStability.sampleCount
        let hasData = totalSamples > 0
        guard hasData else {
            return .init(kind: .thermalManagement, hasData: false, highlightSummaryKey: "analysis.hub.system.insufficient_data")
        }
        var score = 100.0
        var attention = 0
        if let oil = result.oilThermalLoad {
            score -= min(40.0, oil.cumulativeHeatLoadIndex * 0.4)
            if oil.severeRatio > 0.01 || oil.warningRatio >= 0.20 {
                attention += 1
            }
        }
        if result.coldRunStress.eventCount > 0 {
            score -= min(25.0, Double(result.coldRunStress.eventCount) * 4.0)
            attention += 1
        }
        let cruiseTendency = result.cruiseCoolantStability.tendency
        if cruiseTendency != .stableBand && cruiseTendency != .insufficientData {
            score -= 15.0
            attention += 1
        }
        let key = attention > 0 ? "analysis.hub.system.thermal.highlight.attention" : "analysis.hub.system.thermal.highlight.stable"
        return .init(
            kind: .thermalManagement,
            hasData: true,
            observationStabilityScore: min(max(score, 0.0), 100.0),
            sampleCount: totalSamples,
            highlightSummaryKey: key,
            attentionTopicCount: attention
        )
    }

    /// 駆動・ミッション系統のハブ入力を生成します。
    ///
    /// 責務: 走行ウィンドウ・CVT 張り付き・AT 油温帯からスコアと注目件数を算出します。
    private static func makeDrivetrainSystemInput(_ result: DrivetrainAnalysisResult) -> AnalysisHubDomainInputs.SystemInput {
        let totalSamples = result.validDrivingWindowCount
            + (result.throttleResponse?.sampleCount ?? 0)
            + (result.atfTemperature?.sampleCount ?? 0)
        guard totalSamples > 0 else {
            return .init(kind: .drivetrain, hasData: false, highlightSummaryKey: "analysis.hub.system.insufficient_data")
        }
        var score = 100.0
        var attention = 0
        if let sticking = result.cvtResult?.ratioStickingRatio {
            score -= min(35.0, sticking * 45.0)
            if sticking >= 0.25 { attention += 1 }
        }
        let atfImpact = atfTemperaturePenaltyAndAttention(result.atfTemperature)
        score -= atfImpact.penalty
        attention += atfImpact.attention
        let key = attention > 0 ? "analysis.hub.system.drivetrain.highlight.attention" : "analysis.hub.system.drivetrain.highlight.stable"
        return .init(
            kind: .drivetrain,
            hasData: true,
            observationStabilityScore: min(max(score, 0.0), 100.0),
            sampleCount: totalSamples,
            highlightSummaryKey: key,
            attentionTopicCount: attention
        )
    }

    /// AT 油温サマリーからスコア減点量と注目件数増分を算出します。
    ///
    /// 責務: 高温滞在率と最高到達油温（110°C 以上）に基づく早期不調検知の減点・注目件数を計算します。
    private static func atfTemperaturePenaltyAndAttention(_ atf: ATFTemperatureSummary?) -> (penalty: Double, attention: Int) {
        guard let atf else { return (0.0, 0) }
        let atfHighRatio = atf.highTemperatureRatio.isFinite ? max(0.0, atf.highTemperatureRatio) : 0.0
        let isHighTempPeak = atf.maxTemperatureCelsius.isFinite && atf.maxTemperatureCelsius >= 110.0
        let penalty = min(30.0, max(atfHighRatio * 40.0, isHighTempPeak ? 10.0 : 0.0))
        let attention = (atfHighRatio > 0.02 || isHighTempPeak) ? 1 : 0
        return (penalty, attention)
    }

    /// 走行・ドライビング系統のハブ入力を生成します。
    ///
    /// 責務: シビアコンディション総合比率と対象件数からスコアと注目件数を算出します。
    private static func makeDrivingSystemInput(_ result: DrivingBehaviorAnalysisResult) -> AnalysisHubDomainInputs.SystemInput {
        let hasData = result.sessionCount > 0 && (result.totalDurationSeconds > 0 || result.totalDistanceKilometers > 0)
        guard hasData else {
            return .init(kind: .drivingBehavior, hasData: false, highlightSummaryKey: "analysis.hub.system.insufficient_data")
        }
        let composite = result.severeConditionBreakdown.compositeSevereConditionRatio ?? 0.0
        let score = min(max(100.0 - composite * 45.0, 0.0), 100.0)
        let ratios = [
            result.severeConditionBreakdown.shortTripRatio,
            result.severeConditionBreakdown.lowSpeedRatio,
            result.severeConditionBreakdown.highRPMOrLoadRatio,
            result.severeConditionBreakdown.uphillMountainRatio,
            result.severeConditionBreakdown.adverseWeatherOrExtremeTempRatio
        ].compactMap { $0 }
        let attention = ratios.filter { $0 >= 0.30 }.count
        let sampleCount = max(result.sessionCount, result.severeConditionBreakdown.evidence.sampleCount)
        let key = attention > 0 ? "analysis.hub.system.driving.highlight.attention" : "analysis.hub.system.driving.highlight.stable"
        return .init(
            kind: .drivingBehavior,
            hasData: true,
            observationStabilityScore: score,
            sampleCount: sampleCount,
            highlightSummaryKey: key,
            attentionTopicCount: attention
        )
    }

    /// 電装・ヘルス系統のハブ入力を生成します。
    ///
    /// 責務: 電装解析の観察安定スコアとバッテリー/オルタ/MIL 注目件数をそのままハブ入力へ橋渡しします。
    private static func makeElectricalSystemInput(_ result: ElectricalHealthAnalysisResult) -> AnalysisHubDomainInputs.SystemInput {
        let hasData = result.totalValidVoltageSampleCount > 0 || !result.diagnosticDistanceHistory.entries.isEmpty
        guard hasData else {
            return .init(kind: .electrical, hasData: false, highlightSummaryKey: "analysis.hub.system.insufficient_data")
        }
        let alternatorAttention = result.sourceTendency.isLowChargingVoltageTendencyObserved
            || result.sourceTendency.isHighChargingVoltageTendencyObserved
            || result.sourceTendency.isChargingVoltageUnstableTendencyObserved
        var attention = 0
        if result.sourceTendency.isLowStartingVoltageTendencyObserved { attention += 1 }
        if alternatorAttention { attention += 1 }
        if result.diagnosticDistanceHistory.hasPositiveMILOnDistance { attention += 1 }
        let key = attention > 0 ? "analysis.hub.system.electrical.highlight.attention" : "analysis.hub.system.electrical.highlight.stable"
        return .init(
            kind: .electrical,
            hasData: true,
            observationStabilityScore: result.observationStabilityScore,
            sampleCount: max(result.totalValidVoltageSampleCount, result.diagnosticDistanceHistory.entries.count),
            highlightSummaryKey: key,
            attentionTopicCount: attention
        )
    }
}
