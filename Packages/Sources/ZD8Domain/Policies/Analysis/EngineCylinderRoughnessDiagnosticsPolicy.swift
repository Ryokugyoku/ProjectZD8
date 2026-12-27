import Foundation

/// エンジン系統（#13）の Tier 1 拡張診断（気筒別ラフネス・気筒別失火カウンタ）を客観観察するポリシーです。
nonisolated public struct EngineCylinderRoughnessDiagnosticsPolicy: Sendable {
    /// 4 気筒エンジンの気筒番号識別子です。
    nonisolated public enum CylinderNumber: Int, CaseIterable, Codable, Equatable, Sendable {
        /// 第 1 気筒です。
        case cylinder1 = 1
        /// 第 2 気筒です。
        case cylinder2 = 2
        /// 第 3 気筒です。
        case cylinder3 = 3
        /// 第 4 気筒です。
        case cylinder4 = 4
    }

    /// 単一気筒のラフネス統計および定義メタデータです。
    nonisolated public struct CylinderRoughnessObservation: Equatable, Sendable, Identifiable {
        /// 気筒番号（`1...4`）に基づく一意識別子です。
        public var id: Int { cylinder.rawValue }
        /// 対象の気筒番号です。
        public let cylinder: CylinderNumber
        /// 有効サンプル件数です。
        public let sampleCount: Int
        /// 最小値です。
        public let minimum: Double
        /// 中央値（p50）です。
        public let median: Double
        /// 95 パーセンタイル値です。
        public let p95: Double
        /// 最大値です。
        public let maximum: Double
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

        /// 単一気筒ラフネス観察結果を生成します。
        ///
        /// 責務: 気筒単位の統計値・実測中央間隔・定義メタデータ・算出根拠を不変値として保持します。
        public init(
            cylinder: CylinderNumber, sampleCount: Int, minimum: Double, median: Double, p95: Double,
            maximum: Double, latestValue: Double?, unit: String, medianGapSeconds: TimeInterval?,
            definitionRevision: Int?, originKind: OBDPIDOriginKind, evidence: CalculationEvidenceDescriptor
        ) {
            self.cylinder = cylinder
            self.sampleCount = sampleCount
            self.minimum = minimum
            self.median = median
            self.p95 = p95
            self.maximum = maximum
            self.latestValue = latestValue
            self.unit = unit
            self.medianGapSeconds = medianGapSeconds
            self.definitionRevision = definitionRevision
            self.originKind = originKind
            self.evidence = evidence
        }
    }

    /// 気筒別ラフネスの横断統計および気筒間ばらつき（客観レンジ）サマリーです。
    nonisolated public struct RoughnessSummary: Equatable, Sendable {
        /// 有効観測が存在する気筒別のラフネス観察結果（気筒番号昇順）です。
        public let cylinders: [CylinderRoughnessObservation]
        /// 全観測気筒の中で最大値（`maximum`）を記録した気筒です。未観測時は `nil` です。
        public let peakCylinder: CylinderNumber?
        /// 全観測気筒を通じた最大ラフネス値です。未観測時は `nil` です。
        public let peakValue: Double?
        /// 観測気筒間における中央値（`median`）の最大 − 最小レンジです。2 気筒未満では `nil` です。
        public let interCylinderMedianRange: Double?
        /// 観測気筒間における最大値（`maximum`）の最大 − 最小レンジです。2 気筒未満では `nil` です。
        public let interCylinderMaximumRange: Double?
        /// 観測気筒間における最新値（`latestValue`）の最大 − 最小レンジです。2 気筒未満では `nil` です。
        public let interCylinderLatestRange: Double?
        /// ラフネス横断集計用の算出根拠記述モデルです。未観測時は `nil` です。
        public let evidence: CalculationEvidenceDescriptor?

        /// 指定気筒のラフネス観察結果を返します。未観測時は `nil` です。
        ///
        /// 責務: 気筒番号に対応する観察結果を検索し、未観測時は `nil` を返します。
        public func observation(for cylinder: CylinderNumber) -> CylinderRoughnessObservation? {
            cylinders.first { $0.cylinder == cylinder }
        }

        /// 気筒別ラフネスサマリーを生成します。
        ///
        /// 責務: 気筒別統計一覧・最大気筒・気筒間客観レンジ・算出根拠を保持します。
        public init(
            cylinders: [CylinderRoughnessObservation], peakCylinder: CylinderNumber?, peakValue: Double?,
            interCylinderMedianRange: Double?, interCylinderMaximumRange: Double?,
            interCylinderLatestRange: Double?, evidence: CalculationEvidenceDescriptor?
        ) {
            self.cylinders = cylinders
            self.peakCylinder = peakCylinder
            self.peakValue = peakValue
            self.interCylinderMedianRange = interCylinderMedianRange
            self.interCylinderMaximumRange = interCylinderMaximumRange
            self.interCylinderLatestRange = interCylinderLatestRange
            self.evidence = evidence
        }
    }

    /// 単一気筒の失火カウンタ観察結果です。
    nonisolated public struct CylinderMisfireObservation: Equatable, Sendable, Identifiable {
        /// 気筒番号（`1...4`）に基づく一意識別子です。
        public var id: Int { cylinder.rawValue }
        /// 対象の気筒番号です。
        public let cylinder: CylinderNumber
        /// 有効サンプル件数です。
        public let sampleCount: Int
        /// セッション内で最初に観測されたカウンタ値です。
        public let initialValue: Double
        /// セッション内で最後に観測された最新カウンタ値です。
        public let latestValue: Double
        /// セッション内の最小カウンタ値です。
        public let minimumValue: Double
        /// セッション内の最大カウンタ値です。
        public let maximumValue: Double
        /// セッション内で観測された隣接正増分の総和（`Σ max(0, v_i - v_{i-1})`）です。
        public let sessionIncrement: Double
        /// セッション内の増分または非ゼロ最新値が観測されたかを示します。
        public var hasMisfireOccurrence: Bool { sessionIncrement > 0 || latestValue > 0 }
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

        /// 単一気筒の失火カウンタ観察結果を生成します。
        ///
        /// 責務: 初期値・最新値・セッション内増分・定義メタデータ・算出根拠を不変値として保持します。
        public init(
            cylinder: CylinderNumber, sampleCount: Int, initialValue: Double, latestValue: Double,
            minimumValue: Double, maximumValue: Double, sessionIncrement: Double, unit: String,
            medianGapSeconds: TimeInterval?, definitionRevision: Int?, originKind: OBDPIDOriginKind,
            evidence: CalculationEvidenceDescriptor
        ) {
            self.cylinder = cylinder
            self.sampleCount = sampleCount
            self.initialValue = initialValue
            self.latestValue = latestValue
            self.minimumValue = minimumValue
            self.maximumValue = maximumValue
            self.sessionIncrement = max(0, sessionIncrement)
            self.unit = unit
            self.medianGapSeconds = medianGapSeconds
            self.definitionRevision = definitionRevision
            self.originKind = originKind
            self.evidence = evidence
        }
    }

    /// 気筒別失火カウンタの統合観察結果です。
    nonisolated public struct MisfireSummary: Equatable, Sendable {
        /// 有効観測が存在する気筒別の失火カウンタ観察結果（気筒番号昇順）です。
        public let cylinders: [CylinderMisfireObservation]
        /// 全観測気筒のセッション内増分合計です。0 気筒時は `nil` です。
        public let totalSessionIncrement: Double?
        /// セッション内正増分（`> 0`）が観測された気筒一覧です。
        public let incrementedCylinders: [CylinderNumber]
        /// セッション内増分または非ゼロ最新値が観測された発生気筒一覧です。
        public let occurredCylinders: [CylinderNumber]
        /// 失火横断集計用の算出根拠記述モデルです。未観測時は `nil` です。
        public let evidence: CalculationEvidenceDescriptor?

        /// 指定気筒の失火カウンタ観察結果を返します。未観測時は `nil` です。
        ///
        /// 責務: 気筒番号に対応する失火カウンタ観察結果を検索し、未観測時は `nil` を返します。
        public func observation(for cylinder: CylinderNumber) -> CylinderMisfireObservation? {
            cylinders.first { $0.cylinder == cylinder }
        }

        /// 気筒別失火サマリーを生成します。
        ///
        /// 責務: 気筒別失火観察一覧・増分合計・発生気筒一覧・算出根拠を保持します。
        public init(
            cylinders: [CylinderMisfireObservation], totalSessionIncrement: Double?,
            incrementedCylinders: [CylinderNumber], occurredCylinders: [CylinderNumber],
            evidence: CalculationEvidenceDescriptor?
        ) {
            self.cylinders = cylinders
            self.totalSessionIncrement = totalSessionIncrement
            self.incrementedCylinders = incrementedCylinders
            self.occurredCylinders = occurredCylinders
            self.evidence = evidence
        }
    }

    /// 気筒別ラフネス・失火拡張診断の全体結果です。
    nonisolated public struct Result: Equatable, Sendable {
        /// 気筒別ラフネス観察結果です。
        public let roughness: RoughnessSummary
        /// 気筒別失火カウンタ観察結果です。
        public let misfire: MisfireSummary
        /// 対象指標に該当し P0 境界（未検証・独自定義・廃止定義）で除外したサンプル件数です。
        public let excludedUnverifiedOrLocalCount: Int
        /// ラフネスまたは失火の少なくとも 1 指標が観測されたかを示します。
        public var hasAnyObservedData: Bool { !roughness.cylinders.isEmpty || !misfire.cylinders.isEmpty }

        /// 気筒別ラフネス・失火診断結果を生成します。
        ///
        /// 責務: ラフネス・失火サマリーおよび除外境界件数を不変値として保持します。
        public init(roughness: RoughnessSummary, misfire: MisfireSummary, excludedUnverifiedOrLocalCount: Int) {
            self.roughness = roughness
            self.misfire = misfire
            self.excludedUnverifiedOrLocalCount = max(0, excludedUnverifiedOrLocalCount)
        }
    }

    private typealias CollectedSample = EngineFuelTorqueDiagnosticsPolicy.CollectedSample

    private static let roughnessKeys: [(CylinderNumber, CanonicalMetricKey)] = [
        (.cylinder1, .cylinderRoughnessCyl1), (.cylinder2, .cylinderRoughnessCyl2),
        (.cylinder3, .cylinderRoughnessCyl3), (.cylinder4, .cylinderRoughnessCyl4)
    ]

    private static let misfireKeys: [(CylinderNumber, CanonicalMetricKey)] = [
        (.cylinder1, .misfireCountCyl1), (.cylinder2, .misfireCountCyl2),
        (.cylinder3, .misfireCountCyl3), (.cylinder4, .misfireCountCyl4)
    ]

    private static let targetKeys: Set<CanonicalMetricKey> = Set(roughnessKeys.map(\.1) + misfireKeys.map(\.1))

    /// ポリシーを初期化します。
    ///
    /// 責務: ステートレスな気筒別ラフネス・失火診断ポリシーを生成します。
    public init() {}

    /// 単一セッションのテレメトリサンプルから気筒別ラフネス・失火診断結果を算出します。
    ///
    /// 責務: 単一セッション配列を `analyze(sessions:resolvedDefinitions:)` へ委譲し、気筒別統計・ばらつきレンジ・失火増分を算出します。
    /// - Parameters:
    ///   - samples: セッションの観測サンプル配列。
    ///   - resolvedDefinitions: 解決済み PID 定義辞書（任意）。
    /// - Returns: 気筒別ラフネスおよび失火サマリーを含む診断結果。
    public func analyze(
        samples: [SessionTelemetrySampleInput],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> Result {
        analyze(sessions: [samples], resolvedDefinitions: resolvedDefinitions)
    }

    /// 複数セッションのテレメトリサンプル群から気筒別ラフネス・失火診断結果を算出します。
    ///
    /// 責務: 非廃止・`.verified`・非 `.localCustom` の有限サンプルからセッション跨ぎ空白・跨ぎリセット誤集計を防ぎつつ気筒別統計を算出します。
    /// - Parameters:
    ///   - sessions: セッション単位に分割された観測サンプル配列の配列。
    ///   - resolvedDefinitions: 解決済み PID 定義辞書（任意）。
    /// - Returns: 気筒別ラフネスおよび失火サマリーを含む診断結果。
    public func analyze(
        sessions: [[SessionTelemetrySampleInput]],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> Result {
        let (groupedBySession, merged, excludedCount) = EngineFuelTorqueDiagnosticsPolicy.collectSamplesBySession(
            sessions: sessions,
            resolvedDefinitions: resolvedDefinitions,
            resolveKey: Self.resolveTargetKey
        )
        return Result(
            roughness: buildRoughnessSummary(groupedBySession: groupedBySession, merged: merged),
            misfire: buildMisfireSummary(groupedBySession: groupedBySession, merged: merged),
            excludedUnverifiedOrLocalCount: excludedCount
        )
    }

    /// サンプルまたは定義の `canonicalMetricKey` から本ポリシー対象のキーを解決します。
    ///
    /// 責務: カタログに実在する気筒別ラフネス・失火キーのみを通過させます。
    private static func resolveTargetKey(
        sample: SessionTelemetrySampleInput,
        definition: OBDPIDDefinition?
    ) -> CanonicalMetricKey? {
        let raw = EngineFuelTorqueDiagnosticsPolicy.trimmedNonEmpty(sample.canonicalMetricKey)
            ?? EngineFuelTorqueDiagnosticsPolicy.trimmedNonEmpty(definition?.canonicalMetricKey)
        guard let raw, let key = CanonicalMetricKey(rawValue: raw), targetKeys.contains(key) else {
            return nil
        }
        return key
    }

    /// 気筒別ラフネス（cyl 1〜4）の統計と気筒間レンジを構築します。
    ///
    /// 責務: 各気筒の統計計算と、2 気筒以上観測時の気筒間最小−最大レンジ算出を行います。
    private func buildRoughnessSummary(
        groupedBySession: [CanonicalMetricKey: [[CollectedSample]]],
        merged: [CanonicalMetricKey: [CollectedSample]]
    ) -> RoughnessSummary {
        var observations: [CylinderRoughnessObservation] = []
        var allSamples: [CollectedSample] = []
        for (cylinder, key) in Self.roughnessKeys {
            guard let list = merged[key], !list.isEmpty,
                  let stats = TelemetryMetricStatistics.compute(from: list.map(\.value)) else { continue }
            allSamples.append(contentsOf: list)
            let sessionTimestamps = (groupedBySession[key] ?? []).map { $0.map(\.observedAt) }
            let gapEval = AdaptiveTelemetryGapPolicy.evaluateSessions(
                sessionTimestamps: sessionTimestamps,
                profile: .highFrequencyControl
            )
            let last = list[list.count - 1]
            let evidence = EngineFuelTorqueDiagnosticsPolicy.makeEvidence(
                title: "analysis.engine.roughness.cyl\(cylinder.rawValue).title",
                samples: list, sampleCount: stats.sampleCount,
                conditions: EngineFuelTorqueDiagnosticsPolicy.buildStandardConditions(from: list),
                formula: "min / median / p95 / max / latest (n = \(stats.sampleCount))",
                leadLimitation: "選択区間の実測値統計であり、単体部品の良否断定を行うものではありません。",
                samplingNote: gapEval.samplingNote
            )
            observations.append(CylinderRoughnessObservation(
                cylinder: cylinder, sampleCount: stats.sampleCount, minimum: stats.minimum, median: stats.median,
                p95: stats.p95, maximum: stats.maximum, latestValue: stats.latestValue, unit: last.unit,
                medianGapSeconds: gapEval.medianGapSeconds, definitionRevision: last.definition?.revision,
                originKind: last.originKind, evidence: evidence
            ))
        }
        let peak = observations.max { $0.maximum != $1.maximum ? $0.maximum < $1.maximum : $0.cylinder.rawValue > $1.cylinder.rawValue }
        let summaryEvidence = observations.isEmpty ? nil : EngineFuelTorqueDiagnosticsPolicy.makeEvidence(
            title: "analysis.engine.roughness.summary.title",
            samples: allSamples, sampleCount: allSamples.count,
            conditions: EngineFuelTorqueDiagnosticsPolicy.buildStandardConditions(from: allSamples),
            formula: "spread = max(cyl_metric) - min(cyl_metric) across observed cylinders",
            leadLimitation: "気筒間の数値差を客観表示するものであり、単体部品の良否断定を行うものではありません。",
            samplingNote: representativeSamplingNote(from: observations.compactMap(\.medianGapSeconds))
        )
        return RoughnessSummary(
            cylinders: observations, peakCylinder: peak?.cylinder, peakValue: peak?.maximum,
            interCylinderMedianRange: spreadRange(observations.map(\.median)),
            interCylinderMaximumRange: spreadRange(observations.map(\.maximum)),
            interCylinderLatestRange: spreadRange(observations.compactMap(\.latestValue)),
            evidence: summaryEvidence
        )
    }

    /// 気筒別失火カウンタ（cyl 1〜4）の増分・最新値・発生気筒を構築します。
    ///
    /// 責務: セッション単位で隣接正増分総和と最新値を計算し、セッション跨ぎリセット誤集計を防止しつつ客観集計します。
    private func buildMisfireSummary(
        groupedBySession: [CanonicalMetricKey: [[CollectedSample]]],
        merged: [CanonicalMetricKey: [CollectedSample]]
    ) -> MisfireSummary {
        var observations: [CylinderMisfireObservation] = []
        var allSamples: [CollectedSample] = []
        for (cylinder, key) in Self.misfireKeys {
            guard let list = merged[key], !list.isEmpty else { continue }
            allSamples.append(contentsOf: list)
            let values = list.map(\.value)
            let sessionLists = groupedBySession[key] ?? []
            let gapEval = AdaptiveTelemetryGapPolicy.evaluateSessions(
                sessionTimestamps: sessionLists.map { $0.map(\.observedAt) },
                profile: .highFrequencyControl
            )
            let sessionIncrement = sessionLists.reduce(0.0) { $0 + computePositiveIncrementSum($1.map(\.value)) }
            let last = list[list.count - 1]
            let evidence = EngineFuelTorqueDiagnosticsPolicy.makeEvidence(
                title: "analysis.engine.misfire.cyl\(cylinder.rawValue).title",
                samples: list, sampleCount: values.count,
                conditions: EngineFuelTorqueDiagnosticsPolicy.buildStandardConditions(from: list),
                formula: "increment = Σ max(0, count_i - count_{i-1}),  latest = count_last",
                leadLimitation: "ECU 報告カウンタ値の観察結果であり、単体部品の良否断定を行うものではありません。",
                samplingNote: gapEval.samplingNote
            )
            observations.append(CylinderMisfireObservation(
                cylinder: cylinder, sampleCount: values.count, initialValue: values[0],
                latestValue: values[values.count - 1], minimumValue: values.min() ?? values[0],
                maximumValue: values.max() ?? values[0], sessionIncrement: sessionIncrement,
                unit: last.unit, medianGapSeconds: gapEval.medianGapSeconds,
                definitionRevision: last.definition?.revision, originKind: last.originKind, evidence: evidence
            ))
        }
        let summaryEvidence = observations.isEmpty ? nil : EngineFuelTorqueDiagnosticsPolicy.makeEvidence(
            title: "analysis.engine.misfire.summary.title",
            samples: allSamples, sampleCount: allSamples.count,
            conditions: EngineFuelTorqueDiagnosticsPolicy.buildStandardConditions(from: allSamples),
            formula: "total_increment = Σ_cyl Σ max(0, count_i - count_{i-1})",
            leadLimitation: "セッション内増分および最新カウンタ値の実測集計であり、単体部品の良否断定を行うものではありません。",
            samplingNote: representativeSamplingNote(from: observations.compactMap(\.medianGapSeconds))
        )
        return MisfireSummary(
            cylinders: observations,
            totalSessionIncrement: observations.isEmpty ? nil : observations.reduce(0.0) { $0 + $1.sessionIncrement },
            incrementedCylinders: observations.filter { $0.sessionIncrement > 0 }.map(\.cylinder),
            occurredCylinders: observations.filter(\.hasMisfireOccurrence).map(\.cylinder),
            evidence: summaryEvidence
        )
    }

    /// 各気筒で個別評価された中央間隔群から横断サマリー用の代表補間限界注記を生成します。
    ///
    /// 責務: 複数気筒の時刻混在による過密誤評価を避け、各気筒実測中央値の中央代表値で注記を記述します。
    private func representativeSamplingNote(from medianGaps: [TimeInterval]) -> String? {
        let validGaps = medianGaps.filter { $0.isFinite && $0 > 0 }.sorted()
        guard !validGaps.isEmpty else { return nil }
        let representative = validGaps[validGaps.count / 2]
        if representative < 0.1 {
            return "各気筒の実測中央サンプリング間隔（代表値 0.1 秒未満）に基づく補間限界あり"
        }
        return String(format: "各気筒の実測中央サンプリング間隔（代表値 約 %.1f 秒）に基づく補間限界あり", representative)
    }

    /// 2 要素以上の数値配列から最大 − 最小レンジを返します。
    ///
    /// 責務: 比較対象が 2 気筒未満の場合は `nil` を返し 0 に潰しません。
    private func spreadRange(_ values: [Double]) -> Double? {
        guard values.count >= 2, let minVal = values.min(), let maxVal = values.max() else { return nil }
        return max(0, maxVal - minVal)
    }

    /// 時系列数値列から隣接正増分の総和を計算します。
    ///
    /// 責務: カウンタのリセット（減少）を挟んでも単調増加分の実測増分総和を安全に算出します。
    private func computePositiveIncrementSum(_ values: [Double]) -> Double {
        guard values.count >= 2 else { return 0 }
        return zip(values, values.dropFirst()).reduce(0.0) { $0 + max(0, $1.1 - $1.0) }
    }
}
