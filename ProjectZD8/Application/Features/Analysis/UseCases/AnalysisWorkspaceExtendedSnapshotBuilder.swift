import Foundation
import ZD8Domain

/// 5 系統（#13〜#17）の Tier 1 拡張診断および Tier 2 動的指標サマリーを組み立てる純粋ビルダーです。
nonisolated enum AnalysisWorkspaceExtendedSnapshotBuilder {
    /// 拡張スナップショット構築結果と系統ごとの拡張観察サンプル件数を束ねた出力です。
    struct Output: Equatable, Sendable {
        /// 全 5 系統の Tier 1 拡張診断結果および Tier 2 動的指標サマリーです。
        let extendedSnapshot: AnalysisWorkspaceExtendedSnapshot
        /// ハブ系統ごとの拡張データ（Tier 1 拡張＋Tier 2 動的指標）の重複なし有効サンプル件数です。
        let extendedSampleCountsBySystem: [AnalysisHubSystemKind: Int]

        /// 指定系統の拡張有効サンプル件数を返します。
        ///
        /// 責務: 辞書未登録系統の参照時にも安全に `0` を返します。
        func extendedSampleCount(for system: AnalysisHubSystemKind) -> Int {
            extendedSampleCountsBySystem[system] ?? 0
        }
    }

    /// 系統別の Tier 1 拡張消費済みキー・要求およびサンプル合計を保持する内部集計結果です。
    private struct Tier1ExtendedUsage {
        var sampleCount: Int = 0
        var consumedKeys: Set<CanonicalMetricKey> = []
        var consumedRequests: Set<OBDPIDRequest> = []

        /// Tier 1 拡張指標で消費されたサンプル件数・共通指標キー・OBD 要求識別子を記録します。
        ///
        /// 責務: Tier 2 動的指標との二重計上を防ぐため、消費済みキー・要求とサンプル件数を累積します。
        mutating func record(
            sampleCount: Int,
            key: CanonicalMetricKey?,
            requests: [OBDPIDRequest]
        ) {
            self.sampleCount += max(0, sampleCount)
            if let key {
                consumedKeys.insert(key)
            }
            consumedRequests.formUnion(requests)
        }
    }

    /// フィルタ通過・ローカル Raw 保持セッション群と解決済み定義から 5 系統拡張スナップショットを構築します。
    ///
    /// 責務: P0 除外境界（非廃止・`.verified`・非 `.localCustom`）を通過したサンプルのみを用い、5 系統 Tier 1 拡張・Tier 2 動的指標・系統別拡張サンプル数を算出します。
    /// - Note: 全ポリシーへセッション配列単位（`sessions:`）でサンプルを供給し、セッション間空白を除外したギャップ評価・セッション内結合・セッション内増分算出を行います。
    /// - Parameters:
    ///   - analyzedSessions: フィルタ一致かつローカル Raw 保持済みセッション群（開始時刻昇順）。
    ///   - resolvedDefinitions: 車両属性を反映して解決された PID 定義辞書。
    /// - Returns: 拡張スナップショットと系統別拡張サンプル数の出力。
    static func build(
        analyzedSessions: [AnalysisCachedSession],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> Output {
        let filteredSamplesBySession = analyzedSessions.map { cached in
            filterVerifiedSamples(cached.telemetrySamples, resolvedDefinitions: resolvedDefinitions)
        }
        let thermalInputs = buildThermalInputs(
            analyzedSessions: analyzedSessions,
            filteredSamplesBySession: filteredSamplesBySession
        )
        let drivingInputs = buildDrivingInputs(
            analyzedSessions: analyzedSessions,
            filteredSamplesBySession: filteredSamplesBySession
        )

        let engineVVTAndKnock = EngineVVTAndKnockDiagnosticsPolicy().analyze(
            sessions: filteredSamplesBySession,
            resolvedDefinitions: resolvedDefinitions
        )
        let engineCylinderRoughness = EngineCylinderRoughnessDiagnosticsPolicy().analyze(
            sessions: filteredSamplesBySession,
            resolvedDefinitions: resolvedDefinitions
        )
        let engineFuelTorque = EngineFuelTorqueDiagnosticsPolicy().analyze(
            sessions: filteredSamplesBySession,
            resolvedDefinitions: resolvedDefinitions
        )
        let thermalExtended = ThermalExtendedDiagnosticsPolicy().analyze(
            sessions: thermalInputs,
            resolvedDefinitions: resolvedDefinitions
        )
        let drivetrainExtended = DrivetrainExtendedDiagnosticsPolicy().analyze(
            sessions: filteredSamplesBySession,
            resolvedDefinitions: resolvedDefinitions
        )
        let drivingChassisDynamics = DrivingChassisDynamicsPolicy().analyze(
            sessions: drivingInputs,
            resolvedDefinitions: resolvedDefinitions
        )
        let electricalExtended = ElectricalExtendedDiagnosticsPolicy().analyze(
            sessions: filteredSamplesBySession,
            resolvedDefinitions: resolvedDefinitions
        )
        let dynamicMetricsByCategory = CategoryDynamicMetricCatalogPolicy.summarizeAll(
            sessions: filteredSamplesBySession.map { $0.filter(\.isDecodable) },
            resolvedDefinitions: resolvedDefinitions
        )

        let extendedSnapshot = AnalysisWorkspaceExtendedSnapshot(
            engineVVTAndKnock: engineVVTAndKnock,
            engineCylinderRoughness: engineCylinderRoughness,
            engineFuelTorque: engineFuelTorque,
            thermalExtended: thermalExtended,
            drivetrainExtended: drivetrainExtended,
            drivingChassisDynamics: drivingChassisDynamics,
            electricalExtended: electricalExtended,
            dynamicMetricsByCategory: dynamicMetricsByCategory
        )
        let counts = buildExtendedSampleCountsBySystem(from: extendedSnapshot)
        return Output(
            extendedSnapshot: extendedSnapshot,
            extendedSampleCountsBySystem: counts
        )
    }

    /// 標準 5 系統のハブ入力へ拡張観察件数・`hasExtendedDataOnly`・早期不調兆候シグナルを統合します。
    ///
    /// 責務: 異常兆候がない系統は標準スコア・重み・注目件数を 100% 不変維持し、兆候検知時のみ減点・注目件数加算・attention キー更新を行います。
    static func mergeHubSystemInputs(
        _ standardInputs: [AnalysisHubDomainInputs.SystemInput],
        extendedSnapshot: AnalysisWorkspaceExtendedSnapshot? = nil,
        extendedSampleCountsBySystem: [AnalysisHubSystemKind: Int]
    ) -> [AnalysisHubDomainInputs.SystemInput] {
        standardInputs.map { input in
            let extendedCount = max(0, extendedSampleCountsBySystem[input.kind] ?? 0)
            let signal = extendedSnapshot.map {
                AnalysisExtendedHealthSignalEvaluator.evaluate(system: input.kind, extendedSnapshot: $0)
            } ?? .none
            return mergedSystemInput(input, extendedCount: extendedCount, signal: signal)
        }
    }

    /// 単一系統の標準入力へ拡張件数と早期不調兆候シグナルを統合した `SystemInput` を構築します。
    ///
    /// 責務: 標準データあり/なし双方に対して、シグナル有無に応じたスコア減点・注目件数・ハイライトキーを適用します。
    private static func mergedSystemInput(
        _ input: AnalysisHubDomainInputs.SystemInput,
        extendedCount: Int,
        signal: AnalysisExtendedHealthSignalEvaluator.Signal
    ) -> AnalysisHubDomainInputs.SystemInput {
        let hasSignal = signal.attentionCount > 0 || signal.scorePenalty > 0
        if input.hasData {
            let adjustedScore = hasSignal
                ? input.observationStabilityScore.map { max(0.0, $0 - signal.scorePenalty) }
                : input.observationStabilityScore
            let attentionCount = hasSignal
                ? input.attentionTopicCount + signal.attentionCount
                : input.attentionTopicCount
            let highlightKey = hasSignal
                ? AnalysisExtendedHealthSignalEvaluator.attentionHighlightKey(for: input.kind)
                : input.highlightSummaryKey
            return .init(
                kind: input.kind,
                hasData: true,
                observationStabilityScore: adjustedScore,
                sampleCount: input.sampleCount,
                highlightSummaryKey: highlightKey,
                attentionTopicCount: attentionCount,
                weight: input.weight,
                hasExtendedDataOnly: false,
                extendedSampleCount: extendedCount
            )
        }
        guard extendedCount > 0 else { return input }
        let highlightKey = hasSignal
            ? AnalysisExtendedHealthSignalEvaluator.attentionHighlightKey(for: input.kind)
            : "analysis.hub.system.insufficient_data"
        return .init(
            kind: input.kind,
            hasData: false,
            observationStabilityScore: nil,
            sampleCount: 0,
            highlightSummaryKey: highlightKey,
            attentionTopicCount: signal.attentionCount,
            weight: nil,
            hasExtendedDataOnly: true,
            extendedSampleCount: extendedCount
        )
    }

    /// `OBDPIDCategoryResolver.resolveOptional` 等へ渡す前に P0 除外境界を通過したサンプルだけを抽出します。
    ///
    /// 責務: `verificationStatus == .verified && originKind != .localCustom` を満たすサンプルのみを残します。
    private static func filterVerifiedSamples(
        _ samples: [SessionTelemetrySampleInput],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> [SessionTelemetrySampleInput] {
        samples.filter { sample in
            isVerifiedOfficialOrCommunity(
                sample: sample,
                definition: resolvedDefinitions[sample.request]
            )
        }
    }

    /// サンプルおよび解決済み定義が検証済み・非廃止かつ `.localCustom` 以外であるかを判定します。
    ///
    /// 責務: 未検証（`.experimental`）・廃止済み（`isDeprecated`）・端末独自定義（`.localCustom`）を分類・解析前に確実に除外します。
    private static func isVerifiedOfficialOrCommunity(
        sample: SessionTelemetrySampleInput,
        definition: OBDPIDDefinition?
    ) -> Bool {
        guard sample.verificationStatus == .verified,
              sample.originKind != .localCustom else {
            return false
        }
        if let definition {
            return !definition.isDeprecated
                && definition.verificationStatus == .verified
                && definition.originKind != .localCustom
        }
        return true
    }

    /// 熱マネジメント拡張診断用のセッション入力列を組み立てます。
    ///
    /// 責務: P0 フィルタ済みサンプルのみを保持した `ThermalManagementSessionInput` 配列を生成します。
    private static func buildThermalInputs(
        analyzedSessions: [AnalysisCachedSession],
        filteredSamplesBySession: [[SessionTelemetrySampleInput]]
    ) -> [ThermalManagementSessionInput] {
        zip(analyzedSessions, filteredSamplesBySession).map { cached, samples in
            ThermalManagementSessionInput(
                sessionID: cached.session.id,
                startedAt: cached.session.startedAt,
                endedAt: cached.session.endedAt,
                samples: samples
            )
        }
    }

    /// 走行・シャシー拡張診断用のセッション入力列を組み立てます。
    ///
    /// 責務: P0 フィルタ済みサンプルのみを保持した `DrivingBehaviorSessionInput` 配列を生成します。
    private static func buildDrivingInputs(
        analyzedSessions: [AnalysisCachedSession],
        filteredSamplesBySession: [[SessionTelemetrySampleInput]]
    ) -> [DrivingBehaviorSessionInput] {
        zip(analyzedSessions, filteredSamplesBySession).map { cached, samples in
            DrivingBehaviorSessionInput(
                sessionID: cached.session.id,
                startedAt: cached.session.startedAt,
                endedAt: cached.session.endedAt,
                distanceKilometers: cached.session.recordedDistanceKilometers,
                telemetrySamples: samples,
                elevationSpeedSamples: cached.elevationSpeedSamples,
                environmentSummary: cached.environmentSummary
            )
        }
    }

    /// 全 5 系統の拡張有効サンプル件数マップ（Tier 1 拡張＋未重複 Tier 2 動的指標）を算出します。
    ///
    /// 責務: 各系統について Tier 1 拡張消費分と重複しない Tier 2 動的指標サンプル数を合算します。
    private static func buildExtendedSampleCountsBySystem(
        from snapshot: AnalysisWorkspaceExtendedSnapshot
    ) -> [AnalysisHubSystemKind: Int] {
        [
            .engine: countEngineExtendedSamples(snapshot),
            .thermalManagement: countThermalExtendedSamples(snapshot),
            .drivetrain: countDrivetrainExtendedSamples(snapshot),
            .drivingBehavior: countDrivingExtendedSamples(snapshot),
            .electrical: countElectricalExtendedSamples(snapshot)
        ]
    }

    /// エンジン系統の Tier 1 拡張 3 種と重複しない Tier 2 動的指標の合計サンプル数を算出します。
    ///
    /// 責務: VVT・ノック・気筒別ラフネス/失火・燃圧/トルク/EGR の観測サンプル数に未重複 Tier 2 件数を加えます。
    private static func countEngineExtendedSamples(_ snapshot: AnalysisWorkspaceExtendedSnapshot) -> Int {
        var usage = Tier1ExtendedUsage()
        recordVVTAndKnockUsage(snapshot.engineVVTAndKnock, into: &usage)
        recordRoughnessAndMisfireUsage(snapshot.engineCylinderRoughness, into: &usage)
        for metric in snapshot.engineFuelTorque.allObservedMetrics {
            usage.record(
                sampleCount: metric.sampleCount,
                key: metric.canonicalMetricKey,
                requests: metric.evidence.usedPIDs.map(\.request)
            )
        }
        return usage.sampleCount + countUnconsumedTier2Samples(
            in: snapshot.dynamicSummary(for: .engine),
            excluding: usage
        )
    }

    /// VVT・ノック診断結果の有効サンプル数と消費済み指標を記録します。
    ///
    /// 責務: チャネル別実角/目標角およびノック補正/遅角の件数・消費キー・PID を集計バケットへ追加します。
    private static func recordVVTAndKnockUsage(
        _ vvtResult: EngineVVTAndKnockDiagnosticsPolicy.Result,
        into usage: inout Tier1ExtendedUsage
    ) {
        for channel in vvtResult.allChannels {
            let keys = vvtCanonicalKeys(for: channel.channel)
            if let actual = channel.actual {
                usage.record(sampleCount: actual.sampleCount, key: keys.actual, requests: actual.evidence.usedPIDs.map(\.request))
            }
            if let target = channel.target {
                usage.record(sampleCount: target.sampleCount, key: keys.target, requests: target.evidence.usedPIDs.map(\.request))
            }
        }
        for knock in [vvtResult.knock.correction, vvtResult.knock.retard].compactMap({ $0 }) {
            usage.record(
                sampleCount: knock.summary.sampleCount,
                key: knock.canonicalMetricKey,
                requests: knock.summary.evidence.usedPIDs.map(\.request)
            )
        }
    }

    /// 気筒別ラフネス・失火診断結果の有効サンプル数と消費済み指標を記録します。
    ///
    /// 責務: 各気筒のラフネス・失火サンプル数および消費キー・PID を集計バケットへ追加します。
    private static func recordRoughnessAndMisfireUsage(
        _ result: EngineCylinderRoughnessDiagnosticsPolicy.Result,
        into usage: inout Tier1ExtendedUsage
    ) {
        let roughnessKeys: [EngineCylinderRoughnessDiagnosticsPolicy.CylinderNumber: CanonicalMetricKey] = [
            .cylinder1: .cylinderRoughnessCyl1, .cylinder2: .cylinderRoughnessCyl2,
            .cylinder3: .cylinderRoughnessCyl3, .cylinder4: .cylinderRoughnessCyl4
        ]
        let misfireKeys: [EngineCylinderRoughnessDiagnosticsPolicy.CylinderNumber: CanonicalMetricKey] = [
            .cylinder1: .misfireCountCyl1, .cylinder2: .misfireCountCyl2,
            .cylinder3: .misfireCountCyl3, .cylinder4: .misfireCountCyl4
        ]
        for obs in result.roughness.cylinders {
            usage.record(
                sampleCount: obs.sampleCount,
                key: roughnessKeys[obs.cylinder],
                requests: obs.evidence.usedPIDs.map(\.request)
            )
        }
        for obs in result.misfire.cylinders {
            usage.record(
                sampleCount: obs.sampleCount,
                key: misfireKeys[obs.cylinder],
                requests: obs.evidence.usedPIDs.map(\.request)
            )
        }
    }

    /// 熱マネジメント系統の拡張有効サンプル数を算出します。
    ///
    /// 責務: 熱マネジメント Tier 1 拡張 5 指標と未重複 Tier 2 動的指標のサンプル数を合算します。
    private static func countThermalExtendedSamples(_ snapshot: AnalysisWorkspaceExtendedSnapshot) -> Int {
        var usage = Tier1ExtendedUsage()
        for observation in snapshot.thermalExtended.observations {
            usage.record(
                sampleCount: observation.sampleCount,
                key: observation.canonicalMetricKey,
                requests: observation.evidence.usedPIDs.map(\.request)
            )
        }
        return usage.sampleCount + countUnconsumedTier2Samples(
            in: snapshot.dynamicSummary(for: .thermalManagement),
            excluding: usage
        )
    }

    /// 駆動・ミッション系統の拡張有効サンプル数を算出します。
    ///
    /// 責務: トルコン疎側（`turbine_speed`）と駆動系拡張 5 指標および未重複 Tier 2 動的指標を合算します。
    private static func countDrivetrainExtendedSamples(_ snapshot: AnalysisWorkspaceExtendedSnapshot) -> Int {
        var usage = Tier1ExtendedUsage()
        let drivetrain = snapshot.drivetrainExtended
        if let tc = drivetrain.torqueConverter, tc.sparseSampleCount > 0 {
            let turbineRequests = tc.evidence.usedPIDs.first.map { [$0.request] } ?? []
            usage.record(sampleCount: tc.sparseSampleCount, key: .turbineSpeed, requests: turbineRequests)
        }
        let discreteMetrics = [
            drivetrain.gearPosition, drivetrain.shiftPosition,
            drivetrain.clutchSwitch, drivetrain.lockupClutchState
        ].compactMap { $0 }
        for metric in discreteMetrics {
            usage.record(sampleCount: metric.statistics.sampleCount, key: metric.canonicalMetricKey, requests: [metric.request])
        }
        if let linePressure = drivetrain.linePressure {
            usage.record(
                sampleCount: linePressure.statistics.sampleCount,
                key: linePressure.canonicalMetricKey,
                requests: [linePressure.request]
            )
        }
        return usage.sampleCount + countUnconsumedTier2Samples(
            in: snapshot.dynamicSummary(for: .drivetrain),
            excluding: usage
        )
    }

    /// 走行・ドライビング系統の拡張有効サンプル数を算出します。
    ///
    /// 責務: シャシー拡張指標（舵角・ブレーキ・4輪車輪速・G・ヨーレート）と未重複 Tier 2 動的指標を合算します。
    private static func countDrivingExtendedSamples(_ snapshot: AnalysisWorkspaceExtendedSnapshot) -> Int {
        var usage = Tier1ExtendedUsage()
        let chassis = snapshot.drivingChassisDynamics
        if let steering = chassis.steeringAngle {
            usage.record(
                sampleCount: steering.sampleCount,
                key: .steeringAngle,
                requests: steering.statistics.evidence.usedPIDs.map(\.request)
            )
        }
        if let brake = chassis.brakeSwitch {
            usage.record(
                sampleCount: brake.sampleCount,
                key: .brakeSwitch,
                requests: brake.evidence.usedPIDs.map(\.request)
            )
        }
        let scalarMetrics: [(CanonicalMetricKey, DrivingChassisDynamicsResult.MetricSummary?)] = [
            (.brakePressure, chassis.brakePressure),
            (.wheelSpeedFL, chassis.wheelSpeeds?.frontLeft),
            (.wheelSpeedFR, chassis.wheelSpeeds?.frontRight),
            (.wheelSpeedRL, chassis.wheelSpeeds?.rearLeft),
            (.wheelSpeedRR, chassis.wheelSpeeds?.rearRight),
            (.lateralAcceleration, chassis.lateralAcceleration),
            (.longitudinalAcceleration, chassis.longitudinalAcceleration),
            (.yawRate, chassis.yawRate)
        ]
        for (key, summary) in scalarMetrics {
            guard let summary else { continue }
            usage.record(sampleCount: summary.sampleCount, key: key, requests: summary.evidence.usedPIDs.map(\.request))
        }
        return usage.sampleCount + countUnconsumedTier2Samples(
            in: snapshot.dynamicSummary(for: .drivingBehavior),
            excluding: usage
        )
    }

    /// 電装・ヘルス系統の拡張有効サンプル数を算出します。
    ///
    /// 責務: 電装拡張 5 指標（電流・温度・SOC・オルタネーター・オドメータ）と未重複 Tier 2 動的指標を合算します。
    private static func countElectricalExtendedSamples(_ snapshot: AnalysisWorkspaceExtendedSnapshot) -> Int {
        var usage = Tier1ExtendedUsage()
        let electrical = snapshot.electricalExtended
        let scalarMetrics = [
            electrical.batteryCurrent, electrical.batteryTemperature,
            electrical.batterySOC, electrical.alternatorDuty
        ].compactMap { $0 }
        for metric in scalarMetrics {
            usage.record(
                sampleCount: metric.statistics.sampleCount,
                key: metric.canonicalMetricKey,
                requests: metric.usedPIDs.map(\.request)
            )
        }
        if let odometer = electrical.odometer {
            usage.record(sampleCount: odometer.sampleCount, key: .odometer, requests: odometer.usedPIDs.map(\.request))
        }
        return usage.sampleCount + countUnconsumedTier2Samples(
            in: snapshot.dynamicSummary(for: .electrical),
            excluding: usage
        )
    }

    /// Tier 1 拡張で既に計上された項目を除いた Tier 2 動的指標の合計サンプル数を返します。
    ///
    /// 責務: 同一サンプルの二重計上を防ぎつつ Tier 2 独自の拡張指標サンプル数を正確に計上します。
    private static func countUnconsumedTier2Samples(
        in summary: CategoryDynamicMetricSummary,
        excluding usage: Tier1ExtendedUsage
    ) -> Int {
        summary.items.reduce(0) { total, item in
            if let key = item.canonicalMetricKey, usage.consumedKeys.contains(key) {
                return total
            }
            if usage.consumedRequests.contains(item.request) {
                return total
            }
            return total + item.sampleCount
        }
    }

    /// VVT チャネル種別に対応する実角・目標角 `CanonicalMetricKey` を返します。
    ///
    /// 責務: VVT 各チャネルとカタログ共通指標キーの対応を一元管理します。
    private static func vvtCanonicalKeys(
        for channel: EngineVVTAndKnockDiagnosticsPolicy.ChannelKind
    ) -> (actual: CanonicalMetricKey, target: CanonicalMetricKey?) {
        switch channel {
        case .intakeBank1: (.vvtIntakeAngleBank1, .vvtIntakeTargetBank1)
        case .exhaustBank1: (.vvtExhaustAngleBank1, .vvtExhaustTargetBank1)
        case .intakeBank2: (.vvtIntakeAngleBank2, nil)
        case .exhaustBank2: (.vvtExhaustAngleBank2, nil)
        }
    }
}
