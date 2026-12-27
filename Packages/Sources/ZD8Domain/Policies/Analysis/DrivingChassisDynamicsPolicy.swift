import Foundation

/// 走行・ドライビング系統（#16）の Tier 1 シャシー拡張指標（舵角・ブレーキ・4輪車輪速・前後横G・ヨーレート）を解析するポリシーです。
nonisolated public struct DrivingChassisDynamicsPolicy: Sendable {
    /// 統合解析結果の型エイリアスです。
    public typealias Result = DrivingChassisDynamicsResult
    /// 連続値指標サマリーの型エイリアスです。
    public typealias MetricSummary = DrivingChassisDynamicsResult.MetricSummary
    /// ステアリング舵角サマリーの型エイリアスです。
    public typealias SteeringSummary = DrivingChassisDynamicsResult.SteeringSummary
    /// ブレーキスイッチサマリーの型エイリアスです。
    public typealias BrakeSwitchSummary = DrivingChassisDynamicsResult.BrakeSwitchSummary
    /// 4 輪車輪速サマリーの型エイリアスです。
    public typealias WheelSpeedsSummary = DrivingChassisDynamicsResult.WheelSpeedsSummary

    /// 検証・単位変換済みの内部サンプル表現です。
    private struct NormalizedSample {
        let sessionIndex: Int
        let sequence: Int64
        let observedAt: Date
        let request: OBDPIDRequest
        let nameKey: String?
        let unit: String?
        let value: Double
        let definitionRevision: Int?
        let masterSource: OBDPIDMasterSource?

        var sampleInput: SessionTelemetrySampleInput {
            SessionTelemetrySampleInput(
                sequence: sequence, observedAt: observedAt, request: request, nameKey: nameKey,
                value: value, unit: unit, verificationStatus: .verified, isDecodable: true, originKind: .officialAdmin
            )
        }
    }

    /// ブレーキスイッチ積算用の状態バケットです。
    private struct BrakeAccumulator {
        var sampleCount: Int = 0
        var onSampleCount: Int = 0
        var onEventCount: Int = 0
        var onSeconds: Double = 0
        var totalSeconds: Double = 0
        var evaluations: [AdaptiveTelemetryGapPolicy.Evaluation] = []
        var usedSamples: [NormalizedSample] = []
    }

    private static let wheelKeys: Set<CanonicalMetricKey> = [
        .wheelSpeedFL, .wheelSpeedFR, .wheelSpeedRL, .wheelSpeedRR
    ]
    private static let targetKeys: Set<CanonicalMetricKey> = wheelKeys.union([
        .steeringAngle, .brakeSwitch, .brakePressure,
        .lateralAcceleration, .longitudinalAcceleration, .yawRate
    ])
    private static let wheelSpeedUnitFactors: [String: Double] = [
        "": 1.0, "km/h": 1.0, "kmh": 1.0, "kph": 1.0, "km/hr": 1.0,
        "mph": 1.609344, "mi/h": 1.609344,
        "m/s": 3.6, "mps": 3.6
    ]
    private static let safetyDisclaimer = "選択区間の実測値統計であり、単体部品の良否断定を行うものではありません。"

    /// ポリシーを初期化します。
    ///
    /// 責務: ステートレスなシャシー拡張診断ポリシーを生成します。
    public init() {}

    /// 単一セッションのサンプル列から Tier 1 シャシー拡張診断を実行します。
    ///
    /// 責務: 単一セッションのサンプルを `analyze(sessions:resolvedDefinitions:)` へ委譲します。
    public func analyze(
        samples: [SessionTelemetrySampleInput],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> Result {
        let startedAt = samples.map(\.observedAt).min() ?? Date(timeIntervalSince1970: 0)
        return analyze(
            sessions: [DrivingBehaviorSessionInput(startedAt: startedAt, telemetrySamples: samples)],
            resolvedDefinitions: resolvedDefinitions
        )
    }

    /// 複数セッションの入力から Tier 1 シャシー拡張診断を実行します。
    ///
    /// 責務: 検証済み公式・昇格定義のみを抽出し、舵角・ブレーキ・4輪車輪速・前後横G・ヨーレートを決定論的に集計します。
    public func analyze(
        sessions: [DrivingBehaviorSessionInput],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> Result {
        let sortedSessions = sessions.sorted {
            if $0.startedAt != $1.startedAt {
                return $0.startedAt < $1.startedAt
            }
            return ($0.sessionID?.rawValue.uuidString ?? "") < ($1.sessionID?.rawValue.uuidString ?? "")
        }
        let buckets = sortedSessions.enumerated().map {
            extractSessionSamples(from: $1.telemetrySamples, sessionIndex: $0, resolvedDefinitions: resolvedDefinitions)
        }
        let continuousSummary: (CanonicalMetricKey) -> MetricSummary? = { key in
            Self.buildMetricSummary(
                key: key,
                samples: Self.flattenedSamples(for: key, in: buckets),
                formula: "min / median / p95 / max / latest (\(key.rawValue))",
                limitations: [Self.safetyDisclaimer]
            )
        }
        return Result(
            analyzedSessionCount: sortedSessions.count,
            steeringAngle: Self.buildSteeringSummary(samples: Self.flattenedSamples(for: .steeringAngle, in: buckets)),
            brakeSwitch: Self.buildBrakeSwitchSummary(sessionSamples: buckets.map { $0[.brakeSwitch] ?? [] }),
            brakePressure: continuousSummary(.brakePressure),
            wheelSpeeds: Self.buildWheelSpeedsSummary(sessionBuckets: buckets),
            lateralAcceleration: continuousSummary(.lateralAcceleration),
            longitudinalAcceleration: continuousSummary(.longitudinalAcceleration),
            yawRate: continuousSummary(.yawRate)
        )
    }

    /// セッション別バケットから指定キーのサンプルを時系列昇順で統合します。
    ///
    /// 責務: 複数セッションに跨る同一指標サンプルを決定論的に整列します。
    private static func flattenedSamples(
        for key: CanonicalMetricKey,
        in buckets: [[CanonicalMetricKey: [NormalizedSample]]]
    ) -> [NormalizedSample] {
        buckets.flatMap { $0[key] ?? [] }.sorted {
            if $0.observedAt != $1.observedAt { return $0.observedAt < $1.observedAt }
            if $0.sessionIndex != $1.sessionIndex { return $0.sessionIndex < $1.sessionIndex }
            return $0.sequence < $1.sequence
        }
    }

    /// 単一セッションから有効なシャシー指標サンプルを抽出し、共通指標キー別に時系列整列します。
    ///
    /// 責務: 有効サンプルのみをグループ化して時刻・連番昇順へ整列します。
    private func extractSessionSamples(
        from samples: [SessionTelemetrySampleInput],
        sessionIndex: Int,
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> [CanonicalMetricKey: [NormalizedSample]] {
        var grouped: [CanonicalMetricKey: [NormalizedSample]] = [:]
        for sample in samples {
            guard let (key, normalized) = Self.normalizeSample(
                sample,
                sessionIndex: sessionIndex,
                definition: resolvedDefinitions[sample.request]
            ) else {
                continue
            }
            grouped[key, default: []].append(normalized)
        }
        for key in grouped.keys {
            grouped[key]?.sort {
                $0.observedAt != $1.observedAt ? $0.observedAt < $1.observedAt : $0.sequence < $1.sequence
            }
        }
        return grouped
    }

    /// 1 件の観測サンプルを検証・単位統一して内部表現へ変換します。
    ///
    /// 責務: 対象キー一致・値域・車輪速の `km/h` 統一を検証し、不適格サンプルを `nil` として除外します。
    private static func normalizeSample(
        _ sample: SessionTelemetrySampleInput,
        sessionIndex: Int,
        definition: OBDPIDDefinition?
    ) -> (CanonicalMetricKey, NormalizedSample)? {
        guard let rawValue = validatedRawValue(sample: sample, definition: definition),
              isWithinBounds(rawValue, sample: sample, definition: definition) else {
            return nil
        }
        let rawKey = (sample.canonicalMetricKey ?? definition?.canonicalMetricKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard let key = CanonicalMetricKey(rawValue: rawKey), targetKeys.contains(key) else {
            return nil
        }
        let resolvedUnit = [sample.unit, definition?.unit]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        var finalValue = rawValue
        var finalUnit = resolvedUnit
        if wheelKeys.contains(key) {
            guard let factor = wheelSpeedUnitFactors[(resolvedUnit ?? "").lowercased()] else {
                return nil
            }
            finalValue = rawValue * factor
            guard finalValue.isFinite else {
                return nil
            }
            finalUnit = CanonicalMetricUnit.kilometersPerHour
        }
        return (
            key,
            NormalizedSample(
                sessionIndex: sessionIndex, sequence: sample.sequence, observedAt: sample.observedAt,
                request: sample.request, nameKey: sample.nameKey ?? definition?.nameKey, unit: finalUnit,
                value: finalValue, definitionRevision: definition?.revision, masterSource: definition?.masterSource
            )
        )
    }

    /// サンプルの認証由来・廃止状態・デコード可否・有限性を検証して数値を返します。
    ///
    /// 責務: `.experimental`/`.localCustom`/廃止定義・非有限値を除外します。
    private static func validatedRawValue(
        sample: SessionTelemetrySampleInput,
        definition: OBDPIDDefinition?
    ) -> Double? {
        guard sample.isVerifiedOfficialOrCommunity,
              sample.isDecodable,
              let value = sample.value,
              value.isFinite,
              sample.observedAt.timeIntervalSinceReferenceDate.isFinite else {
            return nil
        }
        if let definition,
           definition.isDeprecated || definition.verificationStatus != .verified || definition.originKind == .localCustom {
            return nil
        }
        return value
    }

    /// 数値がサンプルまたは定義で指定された上下限範囲内にあるかを判定します。
    ///
    /// 責務: 有効な上下限値域外の異常値を除外します。
    private static func isWithinBounds(
        _ value: Double,
        sample: SessionTelemetrySampleInput,
        definition: OBDPIDDefinition?
    ) -> Bool {
        let minBound = sample.minimumValue ?? definition?.minimumValue
        let maxBound = sample.maximumValue ?? definition?.maximumValue
        if let minBound, minBound.isFinite, value < minBound { return false }
        if let maxBound, maxBound.isFinite, value > maxBound { return false }
        return true
    }

    /// 連続値指標の統計サマリーと算出根拠を構築します。
    ///
    /// 責務: `TelemetryMetricStatistics` と `CalculationEvidenceDescriptor` を組み合わせて返します。
    private static func buildMetricSummary(
        key: CanonicalMetricKey,
        samples: [NormalizedSample],
        formula: String,
        limitations: [String]
    ) -> MetricSummary? {
        guard let stats = TelemetryMetricStatistics.compute(from: samples.map(\.value)) else {
            return nil
        }
        let unit = samples.lazy.compactMap(\.unit).first { !$0.isEmpty }
            ?? CanonicalMetricCatalog.descriptor(for: key).expectedUnit
        let gapEval = AdaptiveTelemetryGapPolicy.evaluate(
            timestamps: samples.map(\.observedAt),
            profile: .highFrequencyControl
        )
        var allLimitations = limitations
        if let note = gapEval.samplingNote {
            allLimitations.append(note)
        }
        let evidence = CalculationEvidenceDescriptor(
            title: "analysis.driving.chassis.\(key.rawValue).evidence.title",
            usedPIDs: makePIDReferences(from: samples, fallbackKey: key),
            extractionConditions: ["検証済み・非独自定義（verified & !localCustom）かつ有限・値域内サンプルを抽出"],
            formulaExpression: formula,
            sampleCount: stats.sampleCount,
            limitations: allLimitations
        )
        return MetricSummary(
            unit: unit, sampleCount: stats.sampleCount, minValue: stats.minimum,
            medianValue: stats.median, p95Value: stats.p95, maxValue: stats.maximum,
            latestValue: stats.latestValue, evidence: evidence
        )
    }

    /// ステアリング舵角の基本統計と左右最大操舵角を構築します。
    ///
    /// 責務: 正値を左方向・負値を右方向（絶対値）として左右最大舵角を抽出し、`SteeringSummary` を返します。
    private static func buildSteeringSummary(samples: [NormalizedSample]) -> SteeringSummary? {
        let note = "正値を左方向・負値を右方向（車種・センサー仕様により逆符号の場合あり）として最大舵角を集計しています。"
        guard let stats = buildMetricSummary(
            key: .steeringAngle,
            samples: samples,
            formula: "min / median / p95 / max / latest; left = max(v > 0), right = max(|v < 0|)",
            limitations: [safetyDisclaimer, note]
        ) else {
            return nil
        }
        let values = samples.map(\.value)
        return SteeringSummary(
            statistics: stats,
            maxLeftAngleDegrees: values.filter { $0 > 0 }.max(),
            maxRightAngleDegrees: values.filter { $0 < 0 }.map { abs($0) }.max(),
            maxAbsoluteAngleDegrees: max(abs(stats.minValue), abs(stats.maxValue))
        )
    }

    /// 全セッションのブレーキスイッチサンプルから回数・割合・滞在時間を構築します。
    ///
    /// 責務: `.highFrequencyControl` 適応ギャップで通信途絶を除外し、ON 回数・割合・合計秒数を算出します。
    private static func buildBrakeSwitchSummary(sessionSamples: [[NormalizedSample]]) -> BrakeSwitchSummary? {
        var acc = BrakeAccumulator()
        for session in sessionSamples where !session.isEmpty {
            accumulateBrakeSession(session, into: &acc)
        }
        guard acc.sampleCount > 0 else {
            return nil
        }
        let coarsestEval = acc.evaluations.max { ($0.medianGapSeconds ?? 0) < ($1.medianGapSeconds ?? 0) }
        var limitations = [safetyDisclaimer]
        if let note = coarsestEval?.samplingNote {
            limitations.append(note)
        }
        let evidence = CalculationEvidenceDescriptor(
            title: "analysis.driving.chassis.brake_switch.evidence.title",
            usedPIDs: makePIDReferences(from: acc.usedSamples, fallbackKey: .brakeSwitch),
            extractionConditions: [
                "検証済み・非独自定義（verified & !localCustom）の 0/1 離散値を抽出",
                "適応ギャップ上限: AdaptiveTelemetryGapPolicy(.highFrequencyControl)"
            ],
            formulaExpression: "on_ratio = on_samples / total_samples; on_seconds = sum(dt | is_on && dt <= adaptive_max_gap)",
            sampleCount: acc.sampleCount,
            limitations: limitations
        )
        return BrakeSwitchSummary(
            sampleCount: acc.sampleCount, onSampleCount: acc.onSampleCount, onEventCount: acc.onEventCount,
            onSampleRatio: Double(acc.onSampleCount) / Double(acc.sampleCount), onTotalSeconds: acc.onSeconds,
            totalObservedSeconds: acc.totalSeconds, medianGapSeconds: coarsestEval?.medianGapSeconds, evidence: evidence
        )
    }

    /// 1 セッション分のブレーキスイッチ時系列をアキュムレータへ加算します。
    ///
    /// 責務: 立ち上がり・途絶後再観測で ON 回数を計数し、信頼区間秒数のみを積算します。
    private static func accumulateBrakeSession(_ session: [NormalizedSample], into acc: inout BrakeAccumulator) {
        let (durations, evaluation) = AdaptiveTelemetryGapPolicy.reliableDurations(
            timestamps: session.map(\.observedAt),
            profile: .highFrequencyControl
        )
        acc.evaluations.append(evaluation)
        acc.usedSamples.append(contentsOf: session)
        acc.sampleCount += session.count
        var prevOn = false
        for idx in session.indices {
            let isOn = session[idx].value >= 0.5
            let rawDt = idx > 0 ? session[idx].observedAt.timeIntervalSince(session[idx - 1].observedAt) : 0
            if isOn {
                acc.onSampleCount += 1
                if idx == 0 || !prevOn || rawDt > evaluation.maxGapSeconds {
                    acc.onEventCount += 1
                }
            }
            if durations[idx] > 0 {
                acc.totalSeconds += durations[idx]
                if isOn {
                    acc.onSeconds += durations[idx]
                }
            }
            prevOn = isOn
        }
    }

    /// 4 輪車輪速の各輪統計および左右・前後速度差統計を構築します。
    ///
    /// 責務: 全 4 輪を `km/h` へ統一し、近接時刻結合で左右輪速度差・前後輪速度差（0 件時は `nil`）を算出します。
    private static func buildWheelSpeedsSummary(
        sessionBuckets: [[CanonicalMetricKey: [NormalizedSample]]]
    ) -> WheelSpeedsSummary? {
        let wheelSummary: (CanonicalMetricKey) -> MetricSummary? = { key in
            buildMetricSummary(
                key: key,
                samples: flattenedSamples(for: key, in: sessionBuckets),
                formula: "km/h normalized (\(key.rawValue))",
                limitations: [safetyDisclaimer]
            )
        }
        let fl = wheelSummary(.wheelSpeedFL)
        let fr = wheelSummary(.wheelSpeedFR)
        let rl = wheelSummary(.wheelSpeedRL)
        let rr = wheelSummary(.wheelSpeedRR)
        guard fl != nil || fr != nil || rl != nil || rr != nil else {
            return nil
        }
        let lrDiff = buildWheelSpeedDifferenceSummary(
            sessionBuckets: sessionBuckets,
            pairs: [(.wheelSpeedFL, .wheelSpeedFR), (.wheelSpeedRL, .wheelSpeedRR)],
            title: "analysis.driving.chassis.wheel_speed_lr_diff.evidence.title",
            formula: "|wheel_speed_left - wheel_speed_right| (km/h)",
            limitation: "旋回時は内外輪差により左右輪速度差が生じるため、直進時と旋回時を区別して参照してください。"
        )
        let frDiff = buildWheelSpeedDifferenceSummary(
            sessionBuckets: sessionBuckets,
            pairs: [(.wheelSpeedFL, .wheelSpeedRL), (.wheelSpeedFR, .wheelSpeedRR)],
            title: "analysis.driving.chassis.wheel_speed_fr_diff.evidence.title",
            formula: "|wheel_speed_front - wheel_speed_rear| (km/h)",
            limitation: "前後輪の駆動スリップやタイヤ外径差でも前後輪速度差が生じるため、走行状況と合わせて参照してください。"
        )
        return WheelSpeedsSummary(
            unifiedUnit: CanonicalMetricUnit.kilometersPerHour,
            frontLeft: fl, frontRight: fr, rearLeft: rl, rearRight: rr,
            leftRightDifference: lrDiff, frontRearDifference: frDiff
        )
    }

    /// 指定された 2 輪ペア群を近接時刻結合し、速度差の統計サマリーを算出します。
    ///
    /// 責務: `AnalysisTelemetrySeries.joinPairs`（内部で `AdaptiveTelemetryGapPolicy.resolveJoinToleranceSeconds` を適用）で結合し、0 件時は `nil` を返します。
    private static func buildWheelSpeedDifferenceSummary(
        sessionBuckets: [[CanonicalMetricKey: [NormalizedSample]]],
        pairs: [(CanonicalMetricKey, CanonicalMetricKey)],
        title: String,
        formula: String,
        limitation: String
    ) -> MetricSummary? {
        var joinedPoints: [(observedAt: Date, diff: Double)] = []
        var tolerances: [TimeInterval] = []
        var usedSamples: [NormalizedSample] = []
        for bucket in sessionBuckets {
            for (lhsKey, rhsKey) in pairs {
                let lhs = bucket[lhsKey] ?? []
                let rhs = bucket[rhsKey] ?? []
                guard !lhs.isEmpty, !rhs.isEmpty else { continue }
                let sparse = lhs.count <= rhs.count ? lhs : rhs
                let dense = lhs.count <= rhs.count ? rhs : lhs
                let join = AnalysisTelemetrySeries.joinPairs(
                    sparseSamples: sparse.map(\.sampleInput),
                    denseSamples: dense.map(\.sampleInput)
                )
                guard !join.pairs.isEmpty else { continue }
                tolerances.append(join.toleranceSeconds)
                usedSamples.append(contentsOf: sparse + dense)
                joinedPoints.append(contentsOf: join.pairs.map {
                    ($0.observedAt, abs($0.sparseValue - $0.denseValue))
                })
            }
        }
        joinedPoints.sort { $0.observedAt < $1.observedAt }
        guard let stats = TelemetryMetricStatistics.compute(from: joinedPoints.map(\.diff)) else {
            return nil
        }
        let tolText = Set(tolerances.map { String(format: "%.2f", $0) }).sorted().joined(separator: ", ")
        let evidence = CalculationEvidenceDescriptor(
            title: title,
            usedPIDs: makePIDReferences(from: usedSamples, fallbackKey: nil),
            extractionConditions: [
                "全 4 輪車輪速を km/h へ統一",
                "同一・近接時刻結合許容窓（AdaptiveTelemetryGapPolicy.resolveJoinToleranceSeconds）: \(tolText) 秒"
            ],
            formulaExpression: formula,
            sampleCount: stats.sampleCount,
            limitations: [safetyDisclaimer, limitation]
        )
        return MetricSummary(
            unit: CanonicalMetricUnit.kilometersPerHour, sampleCount: stats.sampleCount,
            minValue: stats.minimum, medianValue: stats.median, p95Value: stats.p95,
            maxValue: stats.maximum, latestValue: stats.latestValue, evidence: evidence
        )
    }

    /// サンプル列から重複なしの決定論的 `PIDReference` 配列を構築します。
    ///
    /// 責務: `OBDPIDRequest` 昇順で一意化し、ラベル・定義リビジョン・配信元を付与します。
    private static func makePIDReferences(
        from samples: [NormalizedSample],
        fallbackKey: CanonicalMetricKey?
    ) -> [CalculationEvidenceDescriptor.PIDReference] {
        var byRequest: [OBDPIDRequest: NormalizedSample] = [:]
        for sample in samples where byRequest[sample.request] == nil {
            byRequest[sample.request] = sample
        }
        let sortedRequests = byRequest.keys.sorted {
            ($0.service, $0.pid, $0.header.map(Int.init) ?? -1)
                < ($1.service, $1.pid, $1.header.map(Int.init) ?? -1)
        }
        return sortedRequests.compactMap { req -> CalculationEvidenceDescriptor.PIDReference? in
            guard let sample = byRequest[req] else { return nil }
            let defaultLabel = fallbackKey.map { CanonicalMetricCatalog.descriptor(for: $0).defaultNameKey }
                ?? req.formattedCode
            let label = sample.nameKey.flatMap {
                $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0
            } ?? defaultLabel
            return CalculationEvidenceDescriptor.PIDReference(
                request: req, label: label,
                definitionRevision: sample.definitionRevision, masterSource: sample.masterSource
            )
        }
    }
}
