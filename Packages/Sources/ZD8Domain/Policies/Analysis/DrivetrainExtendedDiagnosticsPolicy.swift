import Foundation

/// 駆動・ミッション系統（#15）の Tier 1 拡張診断ポリシーです。
///
/// 責務: 疎側 `turbine_speed` 起点結合によるトルコン速度比・スリップ回転差と、ギア段・シフト・クラッチ・ロックアップ・ライン圧を算出します。
nonisolated public struct DrivetrainExtendedDiagnosticsPolicy: Sendable {
    /// 統合解析結果型のエイリアスです。
    public typealias Result = DrivetrainExtendedDiagnosticsResult
    /// トルコン結合観測ペア型のエイリアスです。
    public typealias TorqueConverterJoinedSample = DrivetrainExtendedDiagnosticsResult.TorqueConverterJoinedSample
    /// トルコン結合解析結果型のエイリアスです。
    public typealias TorqueConverterAnalysis = DrivetrainExtendedDiagnosticsResult.TorqueConverterAnalysis
    /// 離散状態別カウント型のエイリアスです。
    public typealias DiscreteStateCount = DrivetrainExtendedDiagnosticsResult.DiscreteStateCount
    /// 離散状態指標観察結果型のエイリアスです。
    public typealias DiscreteMetricObservation = DrivetrainExtendedDiagnosticsResult.DiscreteMetricObservation
    /// 連続値拡張指標観察結果型のエイリアスです。
    public typealias ContinuousMetricObservation = DrivetrainExtendedDiagnosticsResult.ContinuousMetricObservation

    /// 採用済み単一指標の時系列表現です。
    private struct AdoptedSeries {
        let key: CanonicalMetricKey
        let request: OBDPIDRequest
        let samples: [SessionTelemetrySampleInput]
        let samplesBySession: [[SessionTelemetrySampleInput]]
        let definition: OBDPIDDefinition?
        let displayName: String
        let unit: String
    }

    /// 離散状態分布と 0/1 ON 集計の内部中間表現です。
    private struct DiscreteSummary {
        let stateCounts: [DiscreteStateCount]
        let onSampleCount: Int?
        let onTransitionCount: Int?
        let onRatio: Double?
    }

    /// 標準エンジン回転数 PID 要求（`01/0C`）です。
    private static let standardEngineSpeedRequest = OBDPIDRequest(service: 0x01, pid: 0x0C)
    /// トルコン結合の既定許容窓（秒）です。
    private static let defaultJoinWindowSeconds: TimeInterval = 2.5

    /// 駆動・ミッション拡張診断ポリシーを初期化します。
    ///
    /// 責務: ステートレスな Tier 1 拡張診断ポリシーを生成します。
    public init() {}

    /// セッションのテレメトリサンプル列から駆動・ミッション系統 Tier 1 拡張診断を算出します。
    ///
    /// 責務: 単一セッション配列を `analyze(sessions:resolvedDefinitions:)` へ委譲します。
    public func analyze(
        samples: [SessionTelemetrySampleInput],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> Result {
        analyze(sessions: [samples], resolvedDefinitions: resolvedDefinitions)
    }

    /// 複数セッションのテレメトリサンプル群から駆動・ミッション系統 Tier 1 拡張診断を算出します。
    ///
    /// 責務: セッション跨ぎギャップ汚染・誤結合を排しつつ、検証済みサンプルのみから駆動・ミッション拡張診断を算出します。
    public func analyze(
        sessions: [[SessionTelemetrySampleInput]],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> Result {
        let tcAnalysis = analyzeTorqueConverter(sessions: sessions, resolvedDefinitions: resolvedDefinitions)
        return Result(
            torqueConverter: tcAnalysis.isEmpty ? nil : tcAnalysis,
            gearPosition: buildDiscreteObservation(key: .gearPosition, includesBinaryOn: false, fromSessions: sessions, defs: resolvedDefinitions),
            shiftPosition: buildDiscreteObservation(key: .shiftPosition, includesBinaryOn: false, fromSessions: sessions, defs: resolvedDefinitions),
            clutchSwitch: buildDiscreteObservation(key: .clutchSwitch, includesBinaryOn: true, fromSessions: sessions, defs: resolvedDefinitions),
            lockupClutchState: buildDiscreteObservation(key: .lockupClutchState, includesBinaryOn: true, fromSessions: sessions, defs: resolvedDefinitions),
            linePressure: buildContinuousObservation(key: .linePressure, fromSessions: sessions, defs: resolvedDefinitions)
        )
    }

    /// `turbine_speed`（疎側）起点で `engine_speed`（密側）を二分探索結合し、トルコン速度比・スリップ回転差を算出します。
    ///
    /// 責務: 単一セッション配列を `analyzeTorqueConverter(sessions:resolvedDefinitions:)` へ委譲します。
    public func analyzeTorqueConverter(
        samples: [SessionTelemetrySampleInput],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> TorqueConverterAnalysis {
        analyzeTorqueConverter(sessions: [samples], resolvedDefinitions: resolvedDefinitions)
    }

    /// 複数セッションのテレメトリサンプル群からセッション内部のみで `turbine_speed` と `engine_speed` を結合し、トルコン解析結果を算出します。
    ///
    /// 責務: 密側 p95 に基づく許容窓をセッション跨ぎ空白なしで算出し、各セッション内部のみで最近傍結合して速度比・スリップを返します。
    public func analyzeTorqueConverter(
        sessions: [[SessionTelemetrySampleInput]],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> TorqueConverterAnalysis {
        let turbineSeries = extractAdoptedSeries(for: .turbineSpeed, fallback: nil, fromSessions: sessions, defs: resolvedDefinitions)
        let engineSeries = extractAdoptedSeries(
            for: .engineSpeed, fallback: Self.standardEngineSpeedRequest, fromSessions: sessions, defs: resolvedDefinitions
        )
        let turbineBySession = turbineSeries?.samplesBySession ?? []
        let engineBySession = engineSeries?.samplesBySession ?? []
        let joinResult = AnalysisTelemetrySeries.joinPairs(
            sparseSessions: turbineBySession, denseSessions: engineBySession, defaultWindowSeconds: Self.defaultJoinWindowSeconds
        )
        let turbineCount = turbineSeries?.samples.count ?? 0
        guard turbineCount > 0 else {
            let evidence = buildTorqueConverterEvidence(
                turbineSeries: nil, engineSeries: engineSeries, toleranceSeconds: joinResult.toleranceSeconds,
                joinedSampleCount: 0, sparseSampleCount: 0, denseEval: nil
            )
            return TorqueConverterAnalysis(
                sparseSampleCount: 0, joinedPairCount: 0, toleranceSeconds: joinResult.toleranceSeconds,
                joinedSamples: [], speedRatioStatistics: nil, slipRPMStatistics: nil, evidence: evidence
            )
        }
        let joinedSamples = joinResult.pairs.compactMap { pair -> TorqueConverterJoinedSample? in
            let slip = pair.denseValue - pair.sparseValue
            guard slip.isFinite else { return nil }
            let rawRatio = (pair.denseValue.isFinite && pair.denseValue != 0) ? (pair.sparseValue / pair.denseValue) : nil
            let safeRatio = (rawRatio?.isFinite == true) ? rawRatio : nil
            return TorqueConverterJoinedSample(
                observedAt: pair.observedAt, turbineSpeedRPM: pair.sparseValue,
                engineSpeedRPM: pair.denseValue, speedRatio: safeRatio, slipRPM: slip
            )
        }
        let denseEval = AnalysisTelemetrySeries.gapEvaluation(forSessions: engineBySession, profile: .highFrequencyControl)
        let evidence = buildTorqueConverterEvidence(
            turbineSeries: turbineSeries, engineSeries: engineSeries, toleranceSeconds: joinResult.toleranceSeconds,
            joinedSampleCount: joinedSamples.count, sparseSampleCount: turbineCount, denseEval: denseEval
        )
        return TorqueConverterAnalysis(
            sparseSampleCount: turbineCount, joinedPairCount: joinedSamples.count,
            toleranceSeconds: joinResult.toleranceSeconds, joinedSamples: joinedSamples,
            speedRatioStatistics: TelemetryMetricStatistics.compute(from: joinedSamples.compactMap(\.speedRatio)),
            slipRPMStatistics: TelemetryMetricStatistics.compute(from: joinedSamples.map(\.slipRPM)),
            evidence: evidence
        )
    }

    /// トルコン結合解析向けの算出根拠記述モデルを生成します。
    ///
    /// 責務: 実採用許容窓・密側 p95・ゼロ除算防止条件・限界事項を記録します。
    private func buildTorqueConverterEvidence(
        turbineSeries: AdoptedSeries?,
        engineSeries: AdoptedSeries?,
        toleranceSeconds: TimeInterval,
        joinedSampleCount: Int,
        sparseSampleCount: Int,
        denseEval: AdaptiveTelemetryGapPolicy.Evaluation?
    ) -> CalculationEvidenceDescriptor {
        let usedPIDs = [turbineSeries, engineSeries].compactMap { series -> CalculationEvidenceDescriptor.PIDReference? in
            guard let series else { return nil }
            return .init(
                request: series.request,
                label: series.displayName,
                definitionRevision: series.definition?.revision,
                masterSource: series.definition?.masterSource
            )
        }
        var conditions = [
            "検証済み（verified）・非廃止（!isDeprecated）かつ端末独自定義（localCustom）以外の有限値サンプルのみ採用",
            String(format: "実採用結合許容窓: %.2f 秒（疎側 turbine_speed 起点で密側 engine_speed を二分探索照合）", toleranceSeconds),
            "engine_speed == 0 または非有限時は速度比を nil としゼロ除算を防止"
        ]
        if let denseP95 = denseEval?.p95GapSeconds, denseP95.isFinite {
            conditions.append(String(format: "密側 engine_speed 実測 p95 間隔: %.2f 秒", denseP95))
        }
        var limitations = [
            "疎側（turbine_speed）と密側（engine_speed）のサンプリング周期差により、許容窓内で最近傍結合した参考値です。",
            "選択区間の観測データに基づく記述統計であり、部品の状態判定や整備要否を示すものではありません。"
        ]
        if sparseSampleCount > 0, joinedSampleCount == 0 {
            limitations.append("結合可能なペアが 0 件のため、速度比およびスリップ回転差の統計は未算出です。")
        }
        if let note = denseEval?.samplingNote {
            limitations.append(note)
        }
        return CalculationEvidenceDescriptor(
            title: "analysis.drivetrain.torque_converter.evidence.title",
            usedPIDs: usedPIDs,
            usedWeatherMetrics: [],
            extractionConditions: conditions,
            formulaExpression: "speed_ratio = turbine_speed / engine_speed, slip_rpm = engine_speed - turbine_speed",
            referenceThresholds: [.init(label: "実採用許容窓", valueText: String(format: "%.2f s", toleranceSeconds))],
            sampleCount: joinedSampleCount,
            limitations: limitations
        )
    }

    /// 離散状態拡張指標の観察結果を構築します。
    ///
    /// 責務: 状態別サンプル数分布・0/1 指標の ON 集計・統計・算出根拠を生成します。
    private func buildDiscreteObservation(
        key: CanonicalMetricKey,
        includesBinaryOn: Bool,
        fromSessions sessions: [[SessionTelemetrySampleInput]],
        defs: [OBDPIDRequest: OBDPIDDefinition]
    ) -> DiscreteMetricObservation? {
        guard let series = extractAdoptedSeries(for: key, fallback: nil, fromSessions: sessions, defs: defs),
              let stats = TelemetryMetricStatistics.compute(from: series.samples.compactMap(\.value)) else {
            return nil
        }
        let summary = summarizeDiscreteStates(values: series.samples.compactMap(\.value), includesBinaryOn: includesBinaryOn)
        let formula = includesBinaryOn
            ? "\(key.rawValue): state_counts, on_count (v >= 0.5), on_transitions (n = \(stats.sampleCount))"
            : "\(key.rawValue): min / median / p95 / max / state_counts (n = \(stats.sampleCount))"
        let evidence = buildMetricEvidence(series: series, formula: formula, sampleCount: stats.sampleCount, profile: .slowThermalOrState)
        return DiscreteMetricObservation(
            canonicalMetricKey: key, request: series.request, displayName: series.displayName, unit: series.unit,
            statistics: stats, stateCounts: summary.stateCounts, onSampleCount: summary.onSampleCount,
            onTransitionCount: summary.onTransitionCount, onRatio: summary.onRatio, evidence: evidence
        )
    }

    /// 連続値拡張指標の観察結果を構築します。
    ///
    /// 責務: 有効サンプル列からロバスト統計と算出根拠を生成します。
    private func buildContinuousObservation(
        key: CanonicalMetricKey,
        fromSessions sessions: [[SessionTelemetrySampleInput]],
        defs: [OBDPIDRequest: OBDPIDDefinition]
    ) -> ContinuousMetricObservation? {
        guard let series = extractAdoptedSeries(for: key, fallback: nil, fromSessions: sessions, defs: defs),
              let stats = TelemetryMetricStatistics.compute(from: series.samples.compactMap(\.value)) else {
            return nil
        }
        let evidence = buildMetricEvidence(
            series: series,
            formula: "\(key.rawValue): min / median / p95 / max / latest (n = \(stats.sampleCount))",
            sampleCount: stats.sampleCount, profile: .highFrequencyControl
        )
        return ContinuousMetricObservation(
            canonicalMetricKey: key, request: series.request, displayName: series.displayName,
            unit: series.unit, statistics: stats, evidence: evidence
        )
    }

    /// 指定共通指標キーに一致する検証済み・単一代表 PID のセッション別および統合時系列サンプル列を抽出します。
    ///
    /// 責務: P0 境界を適用し、複数候補時は直接一致・標準優先・件数・要求コード昇順で 1 PID を採用しセッション単位で整列します。
    private func extractAdoptedSeries(
        for key: CanonicalMetricKey,
        fallback: OBDPIDRequest?,
        fromSessions sessions: [[SessionTelemetrySampleInput]],
        defs: [OBDPIDRequest: OBDPIDDefinition]
    ) -> AdoptedSeries? {
        var totalsByRequest: [OBDPIDRequest: (directCount: Int, samples: [SessionTelemetrySampleInput])] = [:]
        let matchedBySession: [[SessionTelemetrySampleInput]] = sessions.map { session in
            session.filter { sample in
                let def = defs[sample.request]
                guard let isDirect = matchState(sample: sample, targetRaw: key.rawValue, fallback: fallback, def: def) else {
                    return false
                }
                totalsByRequest[sample.request, default: (0, [])].samples.append(sample)
                if isDirect { totalsByRequest[sample.request]?.directCount += 1 }
                return true
            }
        }
        guard let (selectedRequest, _) = totalsByRequest.min(by: {
            candidateRank(request: $0.key, entry: $0.value) < candidateRank(request: $1.key, entry: $1.value)
        }) else {
            return nil
        }
        let byOrder: (SessionTelemetrySampleInput, SessionTelemetrySampleInput) -> Bool = {
            $0.observedAt != $1.observedAt ? $0.observedAt < $1.observedAt : $0.sequence < $1.sequence
        }
        let samplesBySession = matchedBySession.map { $0.filter { $0.request == selectedRequest }.sorted(by: byOrder) }
        let sorted = samplesBySession.flatMap { $0 }.sorted(by: byOrder)
        let def = defs[selectedRequest]
        let meta = resolveMetadata(key: key, request: selectedRequest, samples: sorted, definition: def)
        return AdoptedSeries(
            key: key, request: selectedRequest, samples: sorted, samplesBySession: samplesBySession,
            definition: def, displayName: meta.displayName, unit: meta.unit
        )
    }

    /// サンプルの P0 検証・非廃止・有限・値域チェックを通過するか判定します。
    ///
    /// 責務: 未検証・廃止済み・独自定義・非有限・値域外のサンプルを除外します。
    private func isValidVerifiedSample(_ sample: SessionTelemetrySampleInput, def: OBDPIDDefinition?) -> Double? {
        func isAcceptedDefinition(_ def: OBDPIDDefinition?) -> Bool {
            guard let def else { return true }
            return !def.isDeprecated && def.verificationStatus == .verified && def.originKind != .localCustom
        }
        func isWithinBounds(_ value: Double, minBound: Double?, maxBound: Double?) -> Bool {
            if let minBound, minBound.isFinite, value < minBound { return false }
            if let maxBound, maxBound.isFinite, value > maxBound { return false }
            return true
        }
        guard sample.isVerifiedOfficialOrCommunity, sample.isDecodable,
              let value = sample.value, value.isFinite,
              sample.observedAt.timeIntervalSinceReferenceDate.isFinite,
              isAcceptedDefinition(def) else {
            return nil
        }
        let ok = isWithinBounds(
            value,
            minBound: sample.minimumValue ?? def?.minimumValue,
            maxBound: sample.maximumValue ?? def?.maximumValue
        )
        return ok ? value : nil
    }

    /// 検証済みサンプルが対象指標に一致するか判定します。
    ///
    /// 責務: 空文字を除外した正規化キーで直接一致（`true`）またはフォールバック一致（`false`）を識別します。
    private func matchState(
        sample: SessionTelemetrySampleInput,
        targetRaw: String,
        fallback: OBDPIDRequest?,
        def: OBDPIDDefinition?
    ) -> Bool? {
        guard isValidVerifiedSample(sample, def: def) != nil else { return nil }
        let rawKey = normalizeKey(sample.canonicalMetricKey) ?? normalizeKey(def?.canonicalMetricKey)
        if rawKey == targetRaw { return true }
        return (rawKey == nil && fallback == sample.request) ? false : nil
    }

    /// 共通指標キーや表示名キーの前後空白を除去し、空文字を `nil` へ正規化します。
    ///
    /// 責務: 非 `nil` の空白文字による定義フォールバック遮断を防ぎます。
    private func normalizeKey(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    /// 候補 PID の決定論的優先度タプル（辞書順で小さいほど優先）を返します。
    ///
    /// 責務: 直接キー一致・標準優先・件数・識別子順を定義します。
    private func candidateRank(
        request: OBDPIDRequest,
        entry: (directCount: Int, samples: [SessionTelemetrySampleInput])
    ) -> (Int, Int, Int, UInt8, UInt16, Int) {
        (
            entry.directCount > 0 ? 0 : 1,
            (request.service == 0x01 && request.header == nil) ? 0 : 1,
            -entry.samples.count,
            request.service,
            request.pid,
            request.header.map(Int.init) ?? -1
        )
    }

    /// 離散値列から状態別サンプル分布および 0/1 ON 集計を算出します。
    ///
    /// 責務: 状態別件数・比率・ON サンプル数・立ち上がり回数を求めます。
    private func summarizeDiscreteStates(values: [Double], includesBinaryOn: Bool) -> DiscreteSummary {
        var countsByLabel: [String: (value: Double, count: Int)] = [:]
        for value in values {
            let pair = normalizedDiscreteState(for: value)
            countsByLabel[pair.label, default: (pair.value, 0)].count += 1
        }
        let total = Double(values.count)
        let stateCounts = countsByLabel.map { label, entry in
            DiscreteStateCount(
                stateValue: entry.value,
                stateLabel: label,
                sampleCount: entry.count,
                ratio: total > 0 ? Double(entry.count) / total : 0.0
            )
        }.sorted { ($0.stateValue, $0.stateLabel) < ($1.stateValue, $1.stateLabel) }
        guard includesBinaryOn else {
            return DiscreteSummary(stateCounts: stateCounts, onSampleCount: nil, onTransitionCount: nil, onRatio: nil)
        }
        let onSamples = values.filter { $0 >= 0.5 }.count
        let onTransitions = values.reduce(into: (count: 0, previousOn: false)) { acc, value in
            let isOn = value >= 0.5
            if isOn && !acc.previousOn { acc.count += 1 }
            acc.previousOn = isOn
        }.count
        return DiscreteSummary(
            stateCounts: stateCounts,
            onSampleCount: onSamples,
            onTransitionCount: onTransitions,
            onRatio: total > 0 ? Double(onSamples) / total : 0.0
        )
    }

    /// 離散数値の微小誤差を正規化し、表示ラベルを組で返します。
    ///
    /// 責務: 整数範囲内の近傍値は `Int(exactly:)` で安全に整数表記し、範囲外巨大値や小数はトラップさせず文字列化します。
    private func normalizedDiscreteState(for value: Double) -> (value: Double, label: String) {
        let rounded = value.rounded()
        guard abs(value - rounded) < 1e-6 else {
            let scaled = (value * 100.0).rounded() / 100.0
            return (scaled, String(format: "%.2f", scaled))
        }
        let clean = rounded == 0 ? 0.0 : rounded
        if let exactInt = Int(exactly: clean) {
            return (clean, String(exactInt))
        }
        return (clean, clean.description)
    }

    /// 単一拡張指標向けの算出根拠記述モデルを生成します。
    ///
    /// 責務: 使用 PID・抽出条件・実測サンプリング注記・限界事項を構築します。
    private func buildMetricEvidence(
        series: AdoptedSeries,
        formula: String,
        sampleCount: Int,
        profile: AdaptiveTelemetryGapPolicy.Profile
    ) -> CalculationEvidenceDescriptor {
        let gapEval = AdaptiveTelemetryGapPolicy.evaluateSessions(
            sessionTimestamps: series.samplesBySession.map { $0.map(\.observedAt) },
            profile: profile
        )
        var conditions = ["検証済み（verified）・非廃止（!isDeprecated）かつ端末独自定義（localCustom）以外の有限値・値域内サンプルを採用"]
        if let revision = series.definition?.revision {
            conditions.append("定義リビジョン: rev.\(revision)")
        }
        var limitations = ["選択区間の観測データに基づく記述統計であり、部品の状態判定や整備要否を示すものではありません。"]
        if let note = gapEval.samplingNote {
            limitations.append(note)
        }
        return CalculationEvidenceDescriptor(
            title: series.displayName,
            usedPIDs: [.init(
                request: series.request,
                label: series.displayName,
                definitionRevision: series.definition?.revision,
                masterSource: series.definition?.masterSource
            )],
            usedWeatherMetrics: [],
            extractionConditions: conditions,
            formulaExpression: formula,
            referenceThresholds: [],
            sampleCount: sampleCount,
            limitations: limitations
        )
    }

    /// 表示名および単位を定義・サンプル・カタログの優先順で解決します。
    ///
    /// 責務: 定義優先で名称・単位を補完します。
    private func resolveMetadata(
        key: CanonicalMetricKey,
        request: OBDPIDRequest,
        samples: [SessionTelemetrySampleInput],
        definition: OBDPIDDefinition?
    ) -> (displayName: String, unit: String) {
        let defName = normalizeKey(definition?.nameKey)
        let sampleName = samples.lazy.compactMap { normalizeKey($0.nameKey) }.first
        let pidHex = request.pid > 0xFF ? String(format: "%04X", request.pid) : String(format: "%02X", request.pid)
        let fallbackName = String(format: "obd.pid.%02X.%@.name", request.service, pidHex)
        let displayName = defName ?? sampleName ?? fallbackName

        let sampleUnit = samples.lazy.compactMap { normalizeKey($0.unit) }.first
        let defUnit = normalizeKey(definition?.unit)
        let unit = sampleUnit ?? defUnit ?? CanonicalMetricCatalog.descriptor(for: key).expectedUnit
        return (displayName, unit)
    }
}
