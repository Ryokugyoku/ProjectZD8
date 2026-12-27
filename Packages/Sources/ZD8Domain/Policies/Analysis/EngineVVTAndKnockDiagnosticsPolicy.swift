import Foundation

/// エンジン系統（#13）の Tier 1 拡張診断（VVT 目標/実角偏差・ノック補正/遅角）を客観観察するポリシーです。
nonisolated public struct EngineVVTAndKnockDiagnosticsPolicy: Sendable {
    /// VVT（可変バルブタイミング）のバンク・吸排気チャネル種別です。
    nonisolated public enum ChannelKind: String, CaseIterable, Codable, Equatable, Sendable {
        /// バンク 1 吸気側 VVT です。
        case intakeBank1
        /// バンク 1 排気側 VVT です。
        case exhaustBank1
        /// バンク 2 吸気側 VVT です（目標角キーはカタログ未定義のため実角のみ対象）。
        case intakeBank2
        /// バンク 2 排気側 VVT です（目標角キーはカタログ未定義のため実角のみ対象）。
        case exhaustBank2
    }

    /// 単一指標のロバスト統計とサンプリング・定義メタデータを保持します。
    nonisolated public struct MetricSummary: Equatable, Sendable {
        /// 統計計算に使用した有効サンプル件数です。
        public let sampleCount: Int
        /// 有効サンプルの最小値です。
        public let minimum: Double
        /// 有効サンプルの中央値（p50）です。
        public let median: Double
        /// 有効サンプルの 95 パーセンタイル値です。
        public let p95: Double
        /// 有効サンプルの最大値です。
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

        /// 単一指標サマリーを生成します。
        ///
        /// 責務: 統計値・実測中央間隔・定義メタデータ・算出根拠を不変値として保持します。
        public init(
            sampleCount: Int, minimum: Double, median: Double, p95: Double, maximum: Double,
            latestValue: Double?, unit: String, medianGapSeconds: TimeInterval?,
            definitionRevision: Int?, originKind: OBDPIDOriginKind, evidence: CalculationEvidenceDescriptor
        ) {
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

    /// VVT 目標角と実角の近接時刻結合に基づく偏差観察結果です。
    nonisolated public struct VVTDeviationSummary: Equatable, Sendable {
        /// 許容時間窓内で結合できた観測ペア件数です。
        public let pairedSampleCount: Int
        /// 目標角 − 実角の符号付き平均偏差（°）です。
        public let meanSignedDeviationDegrees: Double
        /// |目標角 − 実角| の平均絶対偏差（°）です。
        public let meanAbsoluteDeviationDegrees: Double
        /// |目標角 − 実角| の 95 パーセンタイル絶対偏差（°）です。
        public let p95AbsoluteDeviationDegrees: Double
        /// |目標角 − 実角| の最大絶対偏差（°）です。
        public let maximumAbsoluteDeviationDegrees: Double
        /// 異密度結合で実際に採用した近接時刻許容窓（秒）です。
        public let joinToleranceSeconds: TimeInterval
        /// 算出根拠インスペクター用の記述モデルです。
        public let evidence: CalculationEvidenceDescriptor

        /// VVT 偏差サマリーを生成します。
        ///
        /// 責務: 目標−実角偏差統計・採用許容窓・算出根拠を不変値として保持します。
        public init(
            pairedSampleCount: Int, meanSignedDeviationDegrees: Double, meanAbsoluteDeviationDegrees: Double,
            p95AbsoluteDeviationDegrees: Double, maximumAbsoluteDeviationDegrees: Double,
            joinToleranceSeconds: TimeInterval, evidence: CalculationEvidenceDescriptor
        ) {
            self.pairedSampleCount = pairedSampleCount
            self.meanSignedDeviationDegrees = meanSignedDeviationDegrees
            self.meanAbsoluteDeviationDegrees = meanAbsoluteDeviationDegrees
            self.p95AbsoluteDeviationDegrees = p95AbsoluteDeviationDegrees
            self.maximumAbsoluteDeviationDegrees = maximumAbsoluteDeviationDegrees
            self.joinToleranceSeconds = joinToleranceSeconds
            self.evidence = evidence
        }
    }

    /// 単一 VVT チャネルの実角・目標角・偏差観察結果です。
    nonisolated public struct VVTChannelObservation: Equatable, Sendable {
        /// 対象の VVT チャネル種別です。
        public let channel: ChannelKind
        /// 実進角の統計結果です。未観測時は `nil` です。
        public let actual: MetricSummary?
        /// 目標角の統計結果です。未観測時またはカタログ未定義チャネルでは `nil` です。
        public let target: MetricSummary?
        /// 目標−実角偏差の統計結果です。結合ペア 0 件時は `nil` です。
        public let deviation: VVTDeviationSummary?
        /// 実角または目標角のいずれかが 1 件以上観測されたかを示します。
        public var isObserved: Bool { actual != nil || target != nil }

        /// VVT チャネル観察結果を生成します。
        ///
        /// 責務: チャネル単位の実角・目標角・偏差サマリーを不変値として保持します。
        public init(
            channel: ChannelKind, actual: MetricSummary?, target: MetricSummary?, deviation: VVTDeviationSummary?
        ) {
            self.channel = channel
            self.actual = actual
            self.target = target
            self.deviation = deviation
        }
    }

    /// ノック関連指標（ノック補正またはノック遅角）の観察結果です。
    nonisolated public struct KnockMetricObservation: Equatable, Sendable {
        /// 対象となった共通指標キーです。
        public let canonicalMetricKey: CanonicalMetricKey
        /// 統計サマリー（最小・中央値・p95・最大・最新値・サンプル数・根拠）です。
        public let summary: MetricSummary
        /// 非ゼロ値（`|value| > 1e-6`）が観測されたサンプル件数です。
        public let nonZeroSampleCount: Int
        /// 非ゼロのノック補正/遅角イベントが 1 件以上観測されたかを示します。
        public var hasObservedEvent: Bool { nonZeroSampleCount > 0 }

        /// ノック指標観察結果を生成します。
        ///
        /// 責務: ノック指標の統計サマリーとイベント観測件数を不変値として保持します。
        public init(canonicalMetricKey: CanonicalMetricKey, summary: MetricSummary, nonZeroSampleCount: Int) {
            self.canonicalMetricKey = canonicalMetricKey
            self.summary = summary
            self.nonZeroSampleCount = max(0, nonZeroSampleCount)
        }
    }

    /// ノック補正およびノック遅角の統合観察結果です。
    nonisolated public struct KnockDiagnosticsObservation: Equatable, Sendable {
        /// ノック補正学習値（`knock_correction`）の観察結果です。未観測時は `nil` です。
        public let correction: KnockMetricObservation?
        /// ノック遅角量（`knock_retard`）の観察結果です。未観測時は `nil` です。
        public let retard: KnockMetricObservation?
        /// いずれかのノック指標で非ゼロイベントが観測されたかを示します。
        public var hasAnyKnockEvent: Bool {
            (correction?.hasObservedEvent ?? false) || (retard?.hasObservedEvent ?? false)
        }
        /// ノック関連で観測された有効サンプル総数です。
        public var totalSampleCount: Int {
            (correction?.summary.sampleCount ?? 0) + (retard?.summary.sampleCount ?? 0)
        }

        /// ノック統合観察結果を生成します。
        ///
        /// 責務: ノック補正・遅角の個別観察結果を統合保持します。
        public init(correction: KnockMetricObservation?, retard: KnockMetricObservation?) {
            self.correction = correction
            self.retard = retard
        }
    }

    /// VVT・ノック拡張診断の全体結果です。
    nonisolated public struct Result: Equatable, Sendable {
        /// バンク 1 吸気 VVT 観察結果です。
        public let intakeBank1: VVTChannelObservation
        /// バンク 1 排気 VVT 観察結果です。
        public let exhaustBank1: VVTChannelObservation
        /// バンク 2 吸気 VVT 観察結果です。
        public let intakeBank2: VVTChannelObservation
        /// バンク 2 排気 VVT 観察結果です。
        public let exhaustBank2: VVTChannelObservation
        /// ノック補正・遅角観察結果です。
        public let knock: KnockDiagnosticsObservation
        /// 対象指標に該当し P0 境界（未検証・独自定義・廃止定義）で除外したサンプル件数です。
        public let excludedUnverifiedOrLocalCount: Int
        /// 全 4 チャネルの VVT 観察結果を定義順で返します。
        public var allChannels: [VVTChannelObservation] { [intakeBank1, exhaustBank1, intakeBank2, exhaustBank2] }
        /// VVT またはノックの少なくとも 1 指標が観測されたかを示します。
        public var hasAnyObservedData: Bool { allChannels.contains(where: \.isObserved) || knock.totalSampleCount > 0 }

        /// VVT・ノック診断結果を生成します。
        ///
        /// 責務: 全 VVT チャネルとノック観察結果・除外境界件数を不変値として保持します。
        public init(
            intakeBank1: VVTChannelObservation, exhaustBank1: VVTChannelObservation,
            intakeBank2: VVTChannelObservation, exhaustBank2: VVTChannelObservation,
            knock: KnockDiagnosticsObservation, excludedUnverifiedOrLocalCount: Int
        ) {
            self.intakeBank1 = intakeBank1
            self.exhaustBank1 = exhaustBank1
            self.intakeBank2 = intakeBank2
            self.exhaustBank2 = exhaustBank2
            self.knock = knock
            self.excludedUnverifiedOrLocalCount = max(0, excludedUnverifiedOrLocalCount)
        }
    }

    private typealias CollectedSample = EngineFuelTorqueDiagnosticsPolicy.CollectedSample

    /// VVT チャネルと共通指標キーの対応仕様です。
    private struct ChannelSpec {
        let kind: ChannelKind
        let actualKey: CanonicalMetricKey
        let targetKey: CanonicalMetricKey?
        let titleKey: String
    }

    private static let channelSpecs: [ChannelSpec] = [
        ChannelSpec(
            kind: .intakeBank1, actualKey: .vvtIntakeAngleBank1,
            targetKey: .vvtIntakeTargetBank1, titleKey: "analysis.engine.vvt.intake_bank1.title"
        ),
        ChannelSpec(
            kind: .exhaustBank1, actualKey: .vvtExhaustAngleBank1,
            targetKey: .vvtExhaustTargetBank1, titleKey: "analysis.engine.vvt.exhaust_bank1.title"
        ),
        ChannelSpec(kind: .intakeBank2, actualKey: .vvtIntakeAngleBank2, targetKey: nil, titleKey: "analysis.engine.vvt.intake_bank2.title"),
        ChannelSpec(kind: .exhaustBank2, actualKey: .vvtExhaustAngleBank2, targetKey: nil, titleKey: "analysis.engine.vvt.exhaust_bank2.title")
    ]

    private static let targetKeys: Set<CanonicalMetricKey> = [
        .vvtIntakeAngleBank1, .vvtIntakeTargetBank1, .vvtExhaustAngleBank1, .vvtExhaustTargetBank1,
        .vvtIntakeAngleBank2, .vvtExhaustAngleBank2, .knockCorrection, .knockRetard
    ]

    /// ポリシーを初期化します。
    ///
    /// 責務: ステートレスな VVT・ノック拡張診断ポリシーを生成します。
    public init() {}

    /// 単一セッションのテレメトリサンプルから VVT・ノック拡張診断結果を算出します。
    ///
    /// 責務: 単一セッション配列を `analyze(sessions:resolvedDefinitions:)` へ委譲し、VVT 統計・偏差およびノック統計を返します。
    /// - Parameters:
    ///   - samples: セッションの観測サンプル配列。
    ///   - resolvedDefinitions: 解決済み PID 定義辞書（任意）。
    /// - Returns: VVT 4 チャネルとノック指標を含む診断結果。
    public func analyze(
        samples: [SessionTelemetrySampleInput],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> Result {
        analyze(sessions: [samples], resolvedDefinitions: resolvedDefinitions)
    }

    /// 複数セッションのテレメトリサンプル群から VVT・ノック拡張診断結果を算出します。
    ///
    /// 責務: 非廃止・`.verified`・非 `.localCustom` の有限サンプルのみを抽出し、セッション跨ぎ結合と空白汚染を排除して診断結果を返します。
    /// - Parameters:
    ///   - sessions: セッション単位に分割された観測サンプル配列の配列。
    ///   - resolvedDefinitions: 解決済み PID 定義辞書（任意）。
    /// - Returns: VVT 4 チャネルとノック指標を含む診断結果。
    public func analyze(
        sessions: [[SessionTelemetrySampleInput]],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> Result {
        let (groupedBySession, merged, excludedCount) = EngineFuelTorqueDiagnosticsPolicy.collectSamplesBySession(
            sessions: sessions,
            resolvedDefinitions: resolvedDefinitions,
            resolveKey: Self.resolveTargetKey
        )
        let channels = Self.channelSpecs.map {
            buildChannelObservation(spec: $0, groupedBySession: groupedBySession, merged: merged)
        }
        let knock = KnockDiagnosticsObservation(
            correction: buildKnockObservation(key: .knockCorrection, groupedBySession: groupedBySession, merged: merged),
            retard: buildKnockObservation(key: .knockRetard, groupedBySession: groupedBySession, merged: merged)
        )
        return Result(
            intakeBank1: channels[0], exhaustBank1: channels[1],
            intakeBank2: channels[2], exhaustBank2: channels[3],
            knock: knock, excludedUnverifiedOrLocalCount: excludedCount
        )
    }

    /// サンプルまたは定義の `canonicalMetricKey` から本ポリシー対象のキーを解決します。
    ///
    /// 責務: カタログに実在する VVT・ノック対象キーのみを通過させます。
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

    /// VVT 単一チャネルの実角・目標角統計と結合偏差を構築します。
    ///
    /// 責務: 実角・目標角を別タイトルキーで識別し、双方が揃う場合は同一セッション内部のみで異密度結合を行います。
    private func buildChannelObservation(
        spec: ChannelSpec,
        groupedBySession: [CanonicalMetricKey: [[CollectedSample]]],
        merged: [CanonicalMetricKey: [CollectedSample]]
    ) -> VVTChannelObservation {
        let actualSamples = merged[spec.actualKey] ?? []
        let actualBySession = groupedBySession[spec.actualKey] ?? []
        let targetSamples = spec.targetKey.flatMap { merged[$0] } ?? []
        let targetBySession = spec.targetKey.flatMap { groupedBySession[$0] } ?? []
        return VVTChannelObservation(
            channel: spec.kind,
            actual: buildMetricSummary(samples: actualSamples, sessionSamples: actualBySession, title: "\(spec.titleKey).actual"),
            target: buildMetricSummary(samples: targetSamples, sessionSamples: targetBySession, title: "\(spec.titleKey).target"),
            deviation: buildVVTDeviation(
                titleKey: "\(spec.titleKey).deviation",
                actualSamples: actualSamples,
                actualBySession: actualBySession,
                targetSamples: targetSamples,
                targetBySession: targetBySession
            )
        )
    }

    /// ノック関連 1 指標の観察結果を構築します。
    ///
    /// 責務: ノック統計サマリーに加え、非ゼロイベント件数と観測有無を客観集計します。
    private func buildKnockObservation(
        key: CanonicalMetricKey,
        groupedBySession: [CanonicalMetricKey: [[CollectedSample]]],
        merged: [CanonicalMetricKey: [CollectedSample]]
    ) -> KnockMetricObservation? {
        let samples = merged[key] ?? []
        let sessionSamples = groupedBySession[key] ?? []
        let title = key == .knockCorrection ? "analysis.engine.knock.correction.title" : "analysis.engine.knock.retard.title"
        guard let summary = buildMetricSummary(samples: samples, sessionSamples: sessionSamples, title: title) else { return nil }
        let nonZeroCount = samples.reduce(0) { abs($1.value) > 1e-6 ? $0 + 1 : $0 }
        return KnockMetricObservation(canonicalMetricKey: key, summary: summary, nonZeroSampleCount: nonZeroCount)
    }

    /// 整列済みサンプル列から単一指標のロバスト統計と算出根拠を構築します。
    ///
    /// 責務: `TelemetryMetricStatistics` とセッション単位 `.highFrequencyControl` ギャップ評価を統合し、0 件時は `nil` を返します。
    private func buildMetricSummary(
        samples: [CollectedSample],
        sessionSamples: [[CollectedSample]],
        title: String
    ) -> MetricSummary? {
        guard !samples.isEmpty, let stats = TelemetryMetricStatistics.compute(from: samples.map(\.value)) else { return nil }
        let gapEval = AdaptiveTelemetryGapPolicy.evaluateSessions(
            sessionTimestamps: sessionSamples.map { $0.map(\.observedAt) },
            profile: .highFrequencyControl
        )
        let last = samples[samples.count - 1]
        let evidence = EngineFuelTorqueDiagnosticsPolicy.makeEvidence(
            title: title, samples: samples, sampleCount: stats.sampleCount,
            conditions: EngineFuelTorqueDiagnosticsPolicy.buildStandardConditions(from: samples),
            formula: "min / median / p95 / max / latest (n = \(stats.sampleCount))",
            leadLimitation: "選択区間の実測値統計であり、単体部品の良否断定を行うものではありません。",
            samplingNote: gapEval.samplingNote
        )
        return MetricSummary(
            sampleCount: stats.sampleCount, minimum: stats.minimum, median: stats.median, p95: stats.p95,
            maximum: stats.maximum, latestValue: stats.latestValue, unit: last.unit,
            medianGapSeconds: gapEval.medianGapSeconds, definitionRevision: last.definition?.revision,
            originKind: last.originKind, evidence: evidence
        )
    }

    /// VVT 実角・目標角列を異密度許容窓で各セッション内部のみで結合し、目標−実角偏差を算出します。
    ///
    /// 責務: 密側 p95 間隔から `AdaptiveTelemetryGapPolicy.resolveJoinToleranceSeconds` で窓を決め、セッション跨ぎを排除して結合します。
    private func buildVVTDeviation(
        titleKey: String,
        actualSamples: [CollectedSample],
        actualBySession: [[CollectedSample]],
        targetSamples: [CollectedSample],
        targetBySession: [[CollectedSample]]
    ) -> VVTDeviationSummary? {
        guard !actualSamples.isEmpty, !targetSamples.isEmpty else { return nil }
        let targetIsSparse = targetSamples.count <= actualSamples.count
        let sparseBySession = targetIsSparse ? targetBySession : actualBySession
        let denseBySession = targetIsSparse ? actualBySession : targetBySession
        let denseEval = AdaptiveTelemetryGapPolicy.evaluateSessions(
            sessionTimestamps: denseBySession.map { $0.map(\.observedAt) },
            profile: .highFrequencyControl
        )
        let tolerance = AdaptiveTelemetryGapPolicy.resolveJoinToleranceSeconds(denseP95GapSeconds: denseEval.p95GapSeconds)
        let signedDiffs = collectSignedDeviations(
            sparseBySession: sparseBySession,
            denseBySession: denseBySession,
            targetIsSparse: targetIsSparse,
            tolerance: tolerance
        )
        guard !signedDiffs.isEmpty else { return nil }
        let absDiffs = signedDiffs.map { abs($0) }.sorted()
        let evidence = EngineFuelTorqueDiagnosticsPolicy.makeEvidence(
            title: titleKey, samples: actualSamples + targetSamples, sampleCount: signedDiffs.count,
            conditions: [String(format: "近接時刻許容窓: ±%.2f 秒（AdaptiveTelemetryGapPolicy）", tolerance)]
                + EngineFuelTorqueDiagnosticsPolicy.buildStandardConditions(from: actualSamples + targetSamples),
            formula: "ΔVVT = target - actual [°],  mean(|ΔVVT|), p95(|ΔVVT|), max(|ΔVVT|)",
            thresholds: [.init(label: "近接結合許容窓", valueText: String(format: "%.2f s", tolerance))],
            leadLimitation: "非同期に取得される目標角と実角を最近傍結合した観察値であり、単体部品の良否断定を行うものではありません。",
            samplingNote: denseEval.samplingNote
        )
        return VVTDeviationSummary(
            pairedSampleCount: signedDiffs.count,
            meanSignedDeviationDegrees: signedDiffs.reduce(0.0, +) / Double(signedDiffs.count),
            meanAbsoluteDeviationDegrees: absDiffs.reduce(0.0, +) / Double(absDiffs.count),
            p95AbsoluteDeviationDegrees: TelemetryMetricStatistics.quantile(absDiffs, ratio: 0.95),
            maximumAbsoluteDeviationDegrees: absDiffs[absDiffs.count - 1],
            joinToleranceSeconds: tolerance, evidence: evidence
        )
    }

    /// セッション単位の疎密配列を各セッション内部のみで最近傍結合し、符号付き偏差配列を返します。
    ///
    /// 責務: セッション跨ぎ誤結合を防ぎつつ、許容窓内の `target - actual` 有限偏差を抽出します。
    private func collectSignedDeviations(
        sparseBySession: [[CollectedSample]],
        denseBySession: [[CollectedSample]],
        targetIsSparse: Bool,
        tolerance: TimeInterval
    ) -> [Double] {
        zip(sparseBySession, denseBySession).flatMap { sparse, dense -> [Double] in
            guard !sparse.isEmpty, !dense.isEmpty else { return [] }
            return sparse.compactMap { s in
                let d = dense[nearestIndex(in: dense, around: s.observedAt)]
                guard abs(d.observedAt.timeIntervalSince(s.observedAt)) <= tolerance else { return nil }
                let diff = (targetIsSparse ? s.value : d.value) - (targetIsSparse ? d.value : s.value)
                return diff.isFinite ? diff : nil
            }
        }
    }

    /// 昇順時刻配列から対象時刻に最も近いインデックスを二分探索で返します。
    ///
    /// 責務: 非空整列サンプル列の最近傍インデックスを O(log N) で特定します。
    private func nearestIndex(in samples: [CollectedSample], around targetDate: Date) -> Int {
        var low = 0
        var high = samples.count - 1
        while low < high {
            let mid = low + (high - low) / 2
            if samples[mid].observedAt < targetDate { low = mid + 1 } else { high = mid }
        }
        guard low > 0 else { return low }
        let prevDelta = abs(samples[low - 1].observedAt.timeIntervalSince(targetDate))
        let currDelta = abs(samples[low].observedAt.timeIntervalSince(targetDate))
        return prevDelta <= currDelta ? (low - 1) : low
    }
}
