import Foundation

/// エンジン系統（#13）の Tier 1 拡張診断（燃圧・実トルク・参照トルク・燃料消費率・指令 EGR）を客観観察するポリシーです。
nonisolated public struct EngineFuelTorqueDiagnosticsPolicy: Sendable {
    /// 燃圧・トルク・燃料消費率・EGR 診断が扱う指標種別です。
    nonisolated public enum MetricKind: String, CaseIterable, Codable, Equatable, Sendable {
        /// 相対燃圧（`fuel_rail_pressure_relative` / `01/22`）です。
        case fuelRailPressureRelative
        /// ゲージ燃圧（`fuel_rail_gauge_pressure` / `01/23`）です。
        case fuelRailGaugePressure
        /// 絶対燃圧（`fuel_rail_absolute_pressure` / `01/59`）です。
        case fuelRailAbsolutePressure
        /// 実エンジントルク比（`actual_engine_torque` / `01/62`）です。
        case actualEngineTorque
        /// 基準エンジントルク（`engine_reference_torque` / `01/63`）です。
        case engineReferenceTorque
        /// エンジン燃料消費率（`engine_fuel_rate` / `01/5E`）です。
        case engineFuelRate
        /// 指令 EGR 開度（`commanded_egr` / `01/2C`）です。
        case commandedEGR
    }

    /// 単一指標のロバスト統計とサンプリング・定義メタデータを保持します。
    nonisolated public struct MetricObservation: Equatable, Sendable, Identifiable {
        /// 指標種別に基づく一意識別子です。
        public var id: String { kind.rawValue }
        /// 対象の指標種別です。
        public let kind: MetricKind
        /// 対応する共通指標キーです。
        public let canonicalMetricKey: CanonicalMetricKey
        /// 統計計算に使用した有効サンプル件数です。
        public let sampleCount: Int
        /// 有効サンプルの最小値です。
        public let minValue: Double
        /// 有効サンプルの中央値（p50）です。
        public let medianValue: Double
        /// 有効サンプルの 95 パーセンタイル値です。
        public let p95Value: Double
        /// 有効サンプルの最大値です。
        public let maxValue: Double
        /// 時系列上で最後に観測された有効値です。
        public let latestValue: Double?
        /// 数値の単位です。
        public let unit: String
        /// 実測中央サンプリング間隔（秒）です。算出不能時は `nil` です。
        public let medianGapSeconds: TimeInterval?
        /// 適用された PID 定義の改訂番号です。未解決時は `nil` です。
        public let definitionRevision: Int?
        /// PID 定義の由来（データ元）区分です。
        public let originKind: OBDPIDOriginKind
        /// 算出根拠インスペクター用の記述モデルです。
        public let evidence: CalculationEvidenceDescriptor

        /// 単一指標の観察結果を生成します。
        ///
        /// 責務: min/median/p95/max/latest/sampleCount と実測中央間隔・定義メタデータ・算出根拠を保持します。
        public init(
            kind: MetricKind, canonicalMetricKey: CanonicalMetricKey, sampleCount: Int,
            minValue: Double, medianValue: Double, p95Value: Double, maxValue: Double,
            latestValue: Double?, unit: String, medianGapSeconds: TimeInterval?,
            definitionRevision: Int?, originKind: OBDPIDOriginKind, evidence: CalculationEvidenceDescriptor
        ) {
            self.kind = kind
            self.canonicalMetricKey = canonicalMetricKey
            self.sampleCount = sampleCount
            self.minValue = minValue
            self.medianValue = medianValue
            self.p95Value = p95Value
            self.maxValue = maxValue
            self.latestValue = latestValue
            self.unit = unit
            self.medianGapSeconds = medianGapSeconds
            self.definitionRevision = definitionRevision
            self.originKind = originKind
            self.evidence = evidence
        }
    }

    /// 燃圧・トルク・燃料消費率・EGR 拡張診断の全体結果です。
    nonisolated public struct Result: Equatable, Sendable {
        /// 相対燃圧の観察結果です。未観測時は `nil` です。
        public let fuelRailPressureRelative: MetricObservation?
        /// ゲージ燃圧の観察結果です。未観測時は `nil` です。
        public let fuelRailGaugePressure: MetricObservation?
        /// 絶対燃圧の観察結果です。未観測時は `nil` です。
        public let fuelRailAbsolutePressure: MetricObservation?
        /// 実エンジントルク比の観察結果です。未観測時は `nil` です。
        public let actualEngineTorque: MetricObservation?
        /// 基準エンジントルクの観察結果です。未観測時は `nil` です。
        public let engineReferenceTorque: MetricObservation?
        /// エンジン燃料消費率の観察結果です。未観測時は `nil` です。
        public let engineFuelRate: MetricObservation?
        /// 指令 EGR 開度の観察結果です。未観測時は `nil` です。
        public let commandedEGR: MetricObservation?
        /// 対象指標に該当し P0 境界（未検証・独自定義・廃止定義）で除外したサンプル件数です。
        public let excludedUnverifiedOrLocalCount: Int

        /// 観測された全指標を定義順で返します。
        public var allObservedMetrics: [MetricObservation] {
            [
                fuelRailPressureRelative, fuelRailGaugePressure, fuelRailAbsolutePressure,
                actualEngineTorque, engineReferenceTorque, engineFuelRate, commandedEGR
            ].compactMap { $0 }
        }

        /// 観測された燃圧指標（相対・ゲージ・絶対）のみを返します。
        public var fuelPressureObservations: [MetricObservation] {
            [fuelRailPressureRelative, fuelRailGaugePressure, fuelRailAbsolutePressure].compactMap { $0 }
        }

        /// 少なくとも 1 指標が観測されたかを示します。
        public var hasAnyObservedData: Bool { !allObservedMetrics.isEmpty }

        /// 指定種別の観察結果を返します。未観測時は `nil` です。
        ///
        /// 責務: 指標種別に対応する観察結果を返します。
        public func observation(for kind: MetricKind) -> MetricObservation? {
            switch kind {
            case .fuelRailPressureRelative: fuelRailPressureRelative
            case .fuelRailGaugePressure: fuelRailGaugePressure
            case .fuelRailAbsolutePressure: fuelRailAbsolutePressure
            case .actualEngineTorque: actualEngineTorque
            case .engineReferenceTorque: engineReferenceTorque
            case .engineFuelRate: engineFuelRate
            case .commandedEGR: commandedEGR
            }
        }

        /// 燃圧・トルク・燃料消費率・EGR 診断結果を生成します。
        ///
        /// 責務: 全 7 指標の個別観察結果（未観測時は `nil`）と除外境界件数を保持します。
        public init(
            fuelRailPressureRelative: MetricObservation?, fuelRailGaugePressure: MetricObservation?,
            fuelRailAbsolutePressure: MetricObservation?, actualEngineTorque: MetricObservation?,
            engineReferenceTorque: MetricObservation?, engineFuelRate: MetricObservation?,
            commandedEGR: MetricObservation?, excludedUnverifiedOrLocalCount: Int
        ) {
            self.fuelRailPressureRelative = fuelRailPressureRelative
            self.fuelRailGaugePressure = fuelRailGaugePressure
            self.fuelRailAbsolutePressure = fuelRailAbsolutePressure
            self.actualEngineTorque = actualEngineTorque
            self.engineReferenceTorque = engineReferenceTorque
            self.engineFuelRate = engineFuelRate
            self.commandedEGR = commandedEGR
            self.excludedUnverifiedOrLocalCount = max(0, excludedUnverifiedOrLocalCount)
        }
    }

    /// 指標仕様の内部定義です。
    private struct MetricSpec {
        let kind: MetricKind
        let key: CanonicalMetricKey
        let titleKey: String
        let gapProfile: AdaptiveTelemetryGapPolicy.Profile
    }

    /// エンジン系統拡張診断 3 ポリシーで共有する検証・値域通過後の内部正規化サンプルです。
    internal struct CollectedSample {
        let sequence: Int64
        let observedAt: Date
        let request: OBDPIDRequest
        let key: CanonicalMetricKey
        let displayName: String
        let unit: String
        let value: Double
        let originKind: OBDPIDOriginKind
        let definition: OBDPIDDefinition?
    }

    private static let specs: [MetricSpec] = [
        MetricSpec(
            kind: .fuelRailPressureRelative, key: .fuelRailPressureRelative,
            titleKey: "analysis.engine.fuel_rail_pressure_relative.title", gapProfile: .highFrequencyControl
        ),
        MetricSpec(
            kind: .fuelRailGaugePressure, key: .fuelRailGaugePressure,
            titleKey: "analysis.engine.fuel_rail_gauge_pressure.title", gapProfile: .highFrequencyControl
        ),
        MetricSpec(
            kind: .fuelRailAbsolutePressure, key: .fuelRailAbsolutePressure,
            titleKey: "analysis.engine.fuel_rail_absolute_pressure.title", gapProfile: .highFrequencyControl
        ),
        MetricSpec(
            kind: .actualEngineTorque, key: .actualEngineTorque,
            titleKey: "analysis.engine.actual_engine_torque.title", gapProfile: .highFrequencyControl
        ),
        MetricSpec(
            kind: .engineReferenceTorque, key: .engineReferenceTorque,
            titleKey: "analysis.engine.engine_reference_torque.title", gapProfile: .slowThermalOrState
        ),
        MetricSpec(
            kind: .engineFuelRate, key: .engineFuelRate,
            titleKey: "analysis.engine.fuel_rate.title", gapProfile: .highFrequencyControl
        ),
        MetricSpec(
            kind: .commandedEGR, key: .commandedEGR,
            titleKey: "analysis.engine.commanded_egr.title", gapProfile: .highFrequencyControl
        )
    ]

    private static let specByKey: [CanonicalMetricKey: MetricSpec] = Dictionary(uniqueKeysWithValues: specs.map { ($0.key, $0) })

    private static let standardFallbackKeysByPID: [UInt16: CanonicalMetricKey] = [
        0x22: .fuelRailPressureRelative, 0x23: .fuelRailGaugePressure, 0x2C: .commandedEGR,
        0x59: .fuelRailAbsolutePressure, 0x5E: .engineFuelRate,
        0x62: .actualEngineTorque, 0x63: .engineReferenceTorque
    ]

    /// ポリシーを初期化します。
    ///
    /// 責務: ステートレスな燃圧・トルク・燃料消費率・EGR 診断ポリシーを生成します。
    public init() {}

    /// 単一セッションのテレメトリサンプルから燃圧・トルク・燃料消費率・EGR 診断結果を算出します。
    ///
    /// 責務: 単一セッション配列を `analyze(sessions:resolvedDefinitions:)` へ委譲し、7 指標のロバスト統計と算出根拠を返します。
    /// - Parameters:
    ///   - samples: セッションの観測サンプル配列。
    ///   - resolvedDefinitions: 解決済み PID 定義辞書（任意）。
    /// - Returns: 燃圧・トルク・燃料消費率・EGR の診断結果。
    public func analyze(
        samples: [SessionTelemetrySampleInput],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> Result {
        analyze(sessions: [samples], resolvedDefinitions: resolvedDefinitions)
    }

    /// 複数セッションのテレメトリサンプル群から燃圧・トルク・燃料消費率・EGR 診断結果を算出します。
    ///
    /// 責務: `.verified` かつ非 `.localCustom` の有限サンプルのみを対象とし、セッション跨ぎ空白を除外したギャップ評価で 7 指標を算出します。
    /// - Parameters:
    ///   - sessions: セッション単位に分割された観測サンプル配列の配列。
    ///   - resolvedDefinitions: 解決済み PID 定義辞書（任意）。
    /// - Returns: 燃圧・トルク・燃料消費率・EGR の診断結果。
    public func analyze(
        sessions: [[SessionTelemetrySampleInput]],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> Result {
        let (groupedBySession, merged, excludedCount) = Self.collectSamplesBySession(
            sessions: sessions,
            resolvedDefinitions: resolvedDefinitions,
            resolveKey: Self.resolveTargetKey
        )
        let byKind = Dictionary(
            uniqueKeysWithValues: Self.specs.compactMap { spec -> (MetricKind, MetricObservation)? in
                guard let obs = buildObservation(
                    spec: spec,
                    samples: merged[spec.key] ?? [],
                    sessionSamples: groupedBySession[spec.key] ?? []
                ) else { return nil }
                return (spec.kind, obs)
            }
        )
        return Result(
            fuelRailPressureRelative: byKind[.fuelRailPressureRelative],
            fuelRailGaugePressure: byKind[.fuelRailGaugePressure],
            fuelRailAbsolutePressure: byKind[.fuelRailAbsolutePressure],
            actualEngineTorque: byKind[.actualEngineTorque],
            engineReferenceTorque: byKind[.engineReferenceTorque],
            engineFuelRate: byKind[.engineFuelRate],
            commandedEGR: byKind[.commandedEGR],
            excludedUnverifiedOrLocalCount: excludedCount
        )
    }

    /// セッション単位の配列から P0 境界・値域検証済みのサンプルを収集し、セッション構造を保った辞書と統合辞書を返します。
    ///
    /// 責務: セッション跨ぎギャップ汚染や跨ぎ誤結合を防ぐため、各セッションのインデックスを保持したまま有効サンプルを整列収集します。
    internal static func collectSamplesBySession(
        sessions: [[SessionTelemetrySampleInput]],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition],
        resolveKey: (SessionTelemetrySampleInput, OBDPIDDefinition?) -> CanonicalMetricKey?
    ) -> (groupedBySession: [CanonicalMetricKey: [[CollectedSample]]], merged: [CanonicalMetricKey: [CollectedSample]], excludedCount: Int) {
        var perSessionResults: [[CanonicalMetricKey: [CollectedSample]]] = []
        var allKeys: Set<CanonicalMetricKey> = []
        var totalExcluded = 0
        for session in sessions {
            let (grouped, excluded) = collectSamples(
                samples: session,
                resolvedDefinitions: resolvedDefinitions,
                resolveKey: resolveKey
            )
            perSessionResults.append(grouped)
            allKeys.formUnion(grouped.keys)
            totalExcluded += excluded
        }
        var groupedBySession: [CanonicalMetricKey: [[CollectedSample]]] = [:]
        var merged: [CanonicalMetricKey: [CollectedSample]] = [:]
        for key in allKeys {
            let sessionLists = perSessionResults.map { $0[key] ?? [] }
            groupedBySession[key] = sessionLists
            merged[key] = sessionLists.flatMap { $0 }.sorted {
                $0.observedAt != $1.observedAt ? $0.observedAt < $1.observedAt : $0.sequence < $1.sequence
            }
        }
        return (groupedBySession, merged, totalExcluded)
    }

    /// 対象キー解決後に P0 境界・有限性・値域検証を適用し、`CanonicalMetricKey` ごとに時刻整列した辞書を返します。
    ///
    /// 責務: 対象指標に該当するサンプルのみから未検証・独自定義・廃止定義を計上除外し、他系統サンプルを除外件数へ混入させません。
    internal static func collectSamples(
        samples: [SessionTelemetrySampleInput],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition],
        resolveKey: (SessionTelemetrySampleInput, OBDPIDDefinition?) -> CanonicalMetricKey?
    ) -> ([CanonicalMetricKey: [CollectedSample]], Int) {
        var grouped: [CanonicalMetricKey: [CollectedSample]] = [:]
        var excludedCount = 0
        for sample in samples {
            let def = resolvedDefinitions[sample.request]
            guard let key = resolveKey(sample, def) else { continue }
            let defAllowed = def.map { !$0.isDeprecated && $0.verificationStatus == .verified && $0.originKind != .localCustom } ?? true
            guard sample.isVerifiedOfficialOrCommunity, defAllowed else {
                excludedCount += 1
                continue
            }
            guard let valid = makeValidSample(sample: sample, key: key, definition: def) else { continue }
            grouped[key, default: []].append(valid)
        }
        for key in grouped.keys {
            grouped[key]?.sort { $0.observedAt != $1.observedAt ? $0.observedAt < $1.observedAt : $0.sequence < $1.sequence }
        }
        return (grouped, excludedCount)
    }

    /// 1 件の対象サンプルがデコード可・有限・値域内かを検証して正規化サンプルを返します。
    ///
    /// 責務: 非有限値・定義範囲外を除外し、表示名・単位・由来を確定した共通内部表現を生成します。
    private static func makeValidSample(
        sample: SessionTelemetrySampleInput,
        key: CanonicalMetricKey,
        definition: OBDPIDDefinition?
    ) -> CollectedSample? {
        guard sample.isDecodable, let value = sample.value, value.isFinite,
              sample.observedAt.timeIntervalSinceReferenceDate.isFinite,
              isWithinBounds(value: value, sample: sample, definition: definition) else {
            return nil
        }
        let name = trimmedNonEmpty(definition?.nameKey) ?? trimmedNonEmpty(sample.nameKey) ?? sample.request.formattedCode
        let unit = trimmedNonEmpty(sample.unit) ?? trimmedNonEmpty(definition?.unit) ?? CanonicalMetricCatalog.descriptor(for: key).expectedUnit
        return CollectedSample(
            sequence: sample.sequence, observedAt: sample.observedAt, request: sample.request,
            key: key, displayName: name, unit: unit, value: value,
            originKind: definition?.originKind ?? sample.originKind, definition: definition
        )
    }

    /// サンプルおよび定義の上下限範囲内に収まるかを検証します。
    ///
    /// 責務: 有限上下限が設定されている場合の範囲外値を除外します。
    private static func isWithinBounds(value: Double, sample: SessionTelemetrySampleInput, definition: OBDPIDDefinition?) -> Bool {
        if let minBound = sample.minimumValue ?? definition?.minimumValue, minBound.isFinite, value < minBound { return false }
        if let maxBound = sample.maximumValue ?? definition?.maximumValue, maxBound.isFinite, value > maxBound { return false }
        return true
    }

    /// 単一指標のロバスト統計・適応ギャップ評価・算出根拠を構築します。
    ///
    /// 責務: 0 件時は `nil` を返し、1 件以上時は min/median/p95/max/latest とセッション単位ギャップ評価・算出根拠を生成します。
    private func buildObservation(
        spec: MetricSpec,
        samples: [CollectedSample],
        sessionSamples: [[CollectedSample]]
    ) -> MetricObservation? {
        guard !samples.isEmpty, let stats = TelemetryMetricStatistics.compute(from: samples.map(\.value)) else { return nil }
        let gapEval = AdaptiveTelemetryGapPolicy.evaluateSessions(
            sessionTimestamps: sessionSamples.map { $0.map(\.observedAt) },
            profile: spec.gapProfile
        )
        let last = samples[samples.count - 1]
        let evidence = Self.makeEvidence(
            title: spec.titleKey, samples: samples, sampleCount: stats.sampleCount,
            conditions: Self.buildStandardConditions(from: samples),
            formula: "min / median / p95 / max / latest (n = \(stats.sampleCount))",
            leadLimitation: "選択区間の実測値統計であり、単体部品の良否断定を行うものではありません。",
            samplingNote: gapEval.samplingNote
        )
        return MetricObservation(
            kind: spec.kind, canonicalMetricKey: spec.key, sampleCount: stats.sampleCount,
            minValue: stats.minimum, medianValue: stats.median, p95Value: stats.p95, maxValue: stats.maximum,
            latestValue: stats.latestValue, unit: last.unit, medianGapSeconds: gapEval.medianGapSeconds,
            definitionRevision: last.definition?.revision, originKind: last.originKind, evidence: evidence
        )
    }

    /// サンプルまたは定義から対象の `CanonicalMetricKey` を解決します。
    ///
    /// 責務: 明示キーを最優先し、未設定の標準 Service 01 PID はカタログ契約に基づきフォールバック解決します。
    private static func resolveTargetKey(sample: SessionTelemetrySampleInput, definition: OBDPIDDefinition?) -> CanonicalMetricKey? {
        if let raw = trimmedNonEmpty(sample.canonicalMetricKey) ?? trimmedNonEmpty(definition?.canonicalMetricKey) {
            guard let key = CanonicalMetricKey(rawValue: raw), specByKey[key] != nil else { return nil }
            return key
        }
        guard sample.request.header == nil, sample.request.service == 0x01 else { return nil }
        return standardFallbackKeysByPID[sample.request.pid]
    }

    /// 採用サンプル群の定義由来および定義リビジョンから抽出条件一覧を構築します。
    ///
    /// 責務: 複数 PID・複数気筒混在時でも全由来・全リビジョンを漏れなく決定論的順序で列挙します。
    internal static func buildStandardConditions(from samples: [CollectedSample]) -> [String] {
        let origins = Set(samples.map(\.originKind.rawValue)).sorted()
        let revisions = Set(samples.compactMap { $0.definition?.revision }).sorted()
        var conditions: [String] = []
        if !origins.isEmpty {
            conditions.append("定義由来: \(origins.joined(separator: ", "))")
        }
        if !revisions.isEmpty {
            let revText = revisions.map { "rev.\($0)" }.joined(separator: ", ")
            conditions.append("定義リビジョン: \(revText)")
        }
        conditions.append("未校正・独自定義・非有限値・定義範囲外を除外")
        return conditions
    }

    /// 算出根拠インスペクター向けの `CalculationEvidenceDescriptor` を構築します。
    ///
    /// 責務: 重複排除・昇順整列済み PID 参照と抽出条件・算出式・限界注記を一括生成します。
    internal static func makeEvidence(
        title: String, samples: [CollectedSample], sampleCount: Int, conditions: [String],
        formula: String, thresholds: [CalculationEvidenceDescriptor.ReferenceThreshold] = [],
        leadLimitation: String, samplingNote: String?
    ) -> CalculationEvidenceDescriptor {
        var seen: Set<OBDPIDRequest> = []
        var usedPIDs: [CalculationEvidenceDescriptor.PIDReference] = []
        for sample in samples where seen.insert(sample.request).inserted {
            usedPIDs.append(.init(
                request: sample.request, label: sample.displayName,
                definitionRevision: sample.definition?.revision, masterSource: sample.definition?.masterSource
            ))
        }
        usedPIDs.sort {
            ($0.request.service, $0.request.pid, $0.request.header.map(Int.init) ?? -1)
                < ($1.request.service, $1.request.pid, $1.request.header.map(Int.init) ?? -1)
        }
        var limitations = [leadLimitation]
        if let samplingNote { limitations.append(samplingNote) }
        return CalculationEvidenceDescriptor(
            title: title, usedPIDs: usedPIDs, extractionConditions: conditions,
            formulaExpression: formula, referenceThresholds: thresholds,
            sampleCount: sampleCount, limitations: limitations
        )
    }

    /// 前後空白を除去し空文字を `nil` へ正規化します。
    ///
    /// 責務: キー・名称・単位文字列の空白揺れを吸収します。
    internal static func trimmedNonEmpty(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}
