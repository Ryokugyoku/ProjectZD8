import Foundation

/// 電装・ヘルス系統（#17）の Tier 1 拡張診断指標（バッテリー充放電電流・温度・SOC・オルタネーターデューティ・オドメータ）を算出するポリシーです。
nonisolated public struct ElectricalExtendedDiagnosticsPolicy: Sendable {
    /// 統合解析結果の互換型エイリアスです。
    public typealias Result = ElectricalExtendedDiagnosticsResult
    /// スカラー電装拡張指標サマリーの互換型エイリアスです。
    public typealias MetricSummary = ElectricalExtendedDiagnosticsResult.MetricSummary
    /// オドメータ観察結果の互換型エイリアスです。
    public typealias OdometerObservation = ElectricalExtendedDiagnosticsResult.OdometerObservation

    /// 検証・値域チェックを通過した 1 サンプルの内部表現です。
    private struct ValidSample {
        let sequence: Int64
        let observedAt: Date
        let request: OBDPIDRequest
        let nameKey: String?
        let unit: String?
        let value: Double
    }

    /// 収集フェーズの集計バケットです。
    private struct CollectionBucket {
        var samplesByKey: [CanonicalMetricKey: [ValidSample]] = [:]
        var sessionTimestampsByKey: [CanonicalMetricKey: [[Date]]] = [:]
        var outOfRangeByKey: [CanonicalMetricKey: Int] = [:]
        var excludedUnverifiedOrLocalCustomCount: Int = 0
        var excludedOutOfRangeOrNonFiniteCount: Int = 0
    }

    /// 対象となる電装拡張 5 指標の共通キー集合です。
    private static let targetKeySet: Set<CanonicalMetricKey> = [
        .batteryCurrent, .batteryTemperature, .batterySOC, .alternatorDuty, .odometer
    ]

    /// 共通指標キー未設定時にオドメータとして補完する既知 PID 要求集合です。
    private static let knownOdometerRequests: Set<OBDPIDRequest> = [
        OBDPIDRequest(service: 0x01, pid: 0xA6),
        OBDPIDRequest(service: 0x22, pid: 0x10E5),
        OBDPIDRequest(service: 0x22, pid: 0x10E5, header: 0x7A2)
    ]

    /// ポリシーを初期化します。
    ///
    /// 責務: ステートレスな電装・ヘルス拡張診断ポリシーを生成します。
    public init() {}

    /// 入力サンプル列から電装・ヘルス Tier 1 拡張診断結果を算出します。
    ///
    /// 責務: 単一セッション配列を `analyze(sessions:resolvedDefinitions:)` へ委譲します。
    public func analyze(
        samples: [SessionTelemetrySampleInput],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> ElectricalExtendedDiagnosticsResult {
        analyze(sessions: [samples], resolvedDefinitions: resolvedDefinitions)
    }

    /// 複数セッションの入力サンプル列から電装・ヘルス Tier 1 拡張診断結果を算出します。
    ///
    /// 責務: セッション単位でギャップ評価しつつ、検証済み公式・承認済み定義の有限値のみから客観統計と算出根拠を返します。
    public func analyze(
        sessions: [[SessionTelemetrySampleInput]],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> ElectricalExtendedDiagnosticsResult {
        Self.analyze(sessions: sessions, resolvedDefinitions: resolvedDefinitions)
    }

    /// 入力サンプル列から電装・ヘルス Tier 1 拡張診断結果を算出します。
    ///
    /// 責務: 単一セッション配列を `analyze(sessions:resolvedDefinitions:)` へ委譲します。
    public static func analyze(
        samples: [SessionTelemetrySampleInput],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> ElectricalExtendedDiagnosticsResult {
        analyze(sessions: [samples], resolvedDefinitions: resolvedDefinitions)
    }

    /// 複数セッションの入力サンプル列から電装・ヘルス Tier 1 拡張診断結果を算出します。
    ///
    /// 責務: セッション単位でギャップ評価しつつ、検証済み公式・承認済み定義の有限値のみから客観統計と算出根拠を返します。
    public static func analyze(
        sessions: [[SessionTelemetrySampleInput]],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> ElectricalExtendedDiagnosticsResult {
        let bucket = collectTargetSamplesBySession(from: sessions, resolvedDefinitions: resolvedDefinitions)
        return ElectricalExtendedDiagnosticsResult(
            batteryCurrent: buildMetricSummary(for: .batteryCurrent, bucket: bucket, resolvedDefinitions: resolvedDefinitions),
            batteryTemperature: buildMetricSummary(for: .batteryTemperature, bucket: bucket, resolvedDefinitions: resolvedDefinitions),
            batterySOC: buildMetricSummary(for: .batterySOC, bucket: bucket, resolvedDefinitions: resolvedDefinitions),
            alternatorDuty: buildMetricSummary(for: .alternatorDuty, bucket: bucket, resolvedDefinitions: resolvedDefinitions),
            odometer: buildOdometerObservation(bucket: bucket, resolvedDefinitions: resolvedDefinitions),
            excludedUnverifiedOrLocalCustomCount: bucket.excludedUnverifiedOrLocalCustomCount,
            excludedOutOfRangeOrNonFiniteCount: bucket.excludedOutOfRangeOrNonFiniteCount
        )
    }

    /// 複数セッションから対象 5 指標を収集し、セッション別タイムスタンプを保持したまま統合バケットを構築します。
    ///
    /// 責務: セッション跨ぎギャップ汚染を防ぐため各セッション独立の整列時刻列を保持し、全体配列は時系列昇順で統合します。
    private static func collectTargetSamplesBySession(
        from sessions: [[SessionTelemetrySampleInput]],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> CollectionBucket {
        let sessionBuckets = sessions.map { collectTargetSamples(from: $0, resolvedDefinitions: resolvedDefinitions) }
        var merged = CollectionBucket()
        for sessionBucket in sessionBuckets {
            merged.excludedUnverifiedOrLocalCustomCount += sessionBucket.excludedUnverifiedOrLocalCustomCount
            merged.excludedOutOfRangeOrNonFiniteCount += sessionBucket.excludedOutOfRangeOrNonFiniteCount
            for (key, count) in sessionBucket.outOfRangeByKey {
                merged.outOfRangeByKey[key, default: 0] += count
            }
            for (key, samples) in sessionBucket.samplesByKey {
                merged.samplesByKey[key, default: []].append(contentsOf: samples)
            }
        }
        for key in merged.samplesByKey.keys {
            merged.samplesByKey[key]?.sort {
                $0.observedAt != $1.observedAt ? $0.observedAt < $1.observedAt : $0.sequence < $1.sequence
            }
            merged.sessionTimestampsByKey[key] = sessionBuckets.map {
                ($0.samplesByKey[key] ?? []).map(\.observedAt)
            }
        }
        return merged
    }

    /// 対象 5 指標のサンプルを収集し、未検証・独自定義・廃止定義・不正値を除外します。
    ///
    /// 責務: 適格性と有効値域を検証し、時系列順に整列した有効サンプルバケットを構築します。
    private static func collectTargetSamples(
        from samples: [SessionTelemetrySampleInput],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> CollectionBucket {
        var bucket = CollectionBucket()
        for sample in samples {
            let definition = resolvedDefinitions[sample.request]
            guard let targetKey = resolveTargetMetricKey(sample: sample, definition: definition) else { continue }
            guard isEligibleSample(sample: sample, definition: definition) else {
                bucket.excludedUnverifiedOrLocalCustomCount += 1
                continue
            }
            guard let value = extractValidValue(sample: sample, definition: definition) else {
                bucket.excludedOutOfRangeOrNonFiniteCount += 1
                bucket.outOfRangeByKey[targetKey, default: 0] += 1
                continue
            }
            bucket.samplesByKey[targetKey, default: []].append(ValidSample(
                sequence: sample.sequence, observedAt: sample.observedAt, request: sample.request,
                nameKey: sample.nameKey, unit: sample.unit, value: value
            ))
        }
        for key in bucket.samplesByKey.keys {
            bucket.samplesByKey[key]?.sort {
                $0.observedAt != $1.observedAt ? $0.observedAt < $1.observedAt : $0.sequence < $1.sequence
            }
        }
        return bucket
    }

    /// サンプルおよび定義から対象の電装拡張 `CanonicalMetricKey` を解決します。
    ///
    /// 責務: 共通指標キーを最優先し、未指定時のみ既知オドメータ PID 要求へフォールバックします。
    private static func resolveTargetMetricKey(
        sample: SessionTelemetrySampleInput,
        definition: OBDPIDDefinition?
    ) -> CanonicalMetricKey? {
        if let rawKey = firstNonEmptyString([sample.canonicalMetricKey, definition?.canonicalMetricKey]) {
            guard let key = CanonicalMetricKey(rawValue: rawKey), targetKeySet.contains(key) else { return nil }
            return key
        }
        return knownOdometerRequests.contains(sample.request) ? .odometer : nil
    }

    /// サンプルおよび解決済み定義が検証済み・非独自・非廃止であるかを判定します。
    ///
    /// 責務: `.experimental`・`.localCustom`・`definition.isDeprecated` の観測値が集計へ混入しないよう遮断します。
    private static func isEligibleSample(
        sample: SessionTelemetrySampleInput,
        definition: OBDPIDDefinition?
    ) -> Bool {
        guard sample.verificationStatus == .verified, sample.originKind != .localCustom else { return false }
        if let definition {
            return !definition.isDeprecated && definition.verificationStatus == .verified && definition.originKind != .localCustom
        }
        return true
    }

    /// サンプルのデコード可否・有限値・時刻有限性・定義値域を検証し有効数値を返します。
    ///
    /// 責務: 非有限値や値域外を 0 埋めせず `nil` として除外対象を識別します。
    private static func extractValidValue(
        sample: SessionTelemetrySampleInput,
        definition: OBDPIDDefinition?
    ) -> Double? {
        guard sample.isDecodable,
              let value = sample.value,
              value.isFinite,
              sample.observedAt.timeIntervalSinceReferenceDate.isFinite,
              isWithinBounds(value: value, sample: sample, definition: definition) else {
            return nil
        }
        return value
    }

    /// サンプル値が定義上下限の範囲内であるかを検証します。
    ///
    /// 責務: 許容最小・最大値が設定されている場合に範囲外の異常値を除外します。
    private static func isWithinBounds(
        value: Double,
        sample: SessionTelemetrySampleInput,
        definition: OBDPIDDefinition?
    ) -> Bool {
        let minBound = sample.minimumValue ?? definition?.minimumValue
        let maxBound = sample.maximumValue ?? definition?.maximumValue
        if let minBound, minBound.isFinite, value < minBound { return false }
        if let maxBound, maxBound.isFinite, value > maxBound { return false }
        return true
    }

    /// 単一スカラー電装拡張指標のサマリーを構築します。
    ///
    /// 責務: 0 件時は `nil` とし、1 件以上時はロバスト統計と `.slowThermalOrState` ギャップ評価・算出根拠を生成します。
    private static func buildMetricSummary(
        for key: CanonicalMetricKey,
        bucket: CollectionBucket,
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> MetricSummary? {
        guard let samples = bucket.samplesByKey[key], !samples.isEmpty,
              let stats = TelemetryMetricStatistics.compute(
                  from: samples.map(\.value),
                  excludedOutOfRangeCount: bucket.outOfRangeByKey[key, default: 0]
              ) else { return nil }
        let unit = firstNonEmptyString(
            samples.map(\.unit) + samples.map { resolvedDefinitions[$0.request]?.unit }
        ) ?? CanonicalMetricCatalog.descriptor(for: key).expectedUnit
        let gapEvaluation = AdaptiveTelemetryGapPolicy.evaluateSessions(
            sessionTimestamps: bucket.sessionTimestampsByKey[key] ?? [],
            profile: .slowThermalOrState
        )
        let usedPIDs = buildPIDReferences(from: samples, resolvedDefinitions: resolvedDefinitions)
        let evidence = makeEvidence(
            title: "analysis.electrical.extended.\(key.rawValue).title",
            key: key, unit: unit, usedPIDs: usedPIDs, extraConditions: [],
            formulaExpression: "min / median / p95 / max / latest (n = \(stats.sampleCount))",
            sampleCount: stats.sampleCount,
            limitations: ["取得期間内の実測値統計であり、単体部品の良否断定を行うものではありません。"],
            samplingNote: gapEvaluation.samplingNote
        )
        return MetricSummary(
            canonicalMetricKey: key, unit: unit, statistics: stats,
            medianGapSeconds: gapEvaluation.medianGapSeconds, samplingNote: gapEvaluation.samplingNote,
            usedPIDs: usedPIDs, evidence: evidence
        )
    }

    /// オドメータの取得範囲推移・安全増分距離・適応ギャップ評価を構築します。
    ///
    /// 責務: `.slowThermalOrState` を適用し、単調減少や 1 点のみ時の増分距離を `nil` として安全に扱います。
    private static func buildOdometerObservation(
        bucket: CollectionBucket,
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> OdometerObservation? {
        guard let samples = bucket.samplesByKey[.odometer],
              let first = samples.first, let last = samples.last else { return nil }
        let isMonotonic = zip(samples, samples.dropFirst()).allSatisfy { $0.value <= $1.value }
        let diff = last.value - first.value
        let deltaKilometers: Double? = (samples.count >= 2 && isMonotonic && diff.isFinite) ? max(0.0, diff) : nil
        let unit = firstNonEmptyString(
            samples.map(\.unit) + samples.map { resolvedDefinitions[$0.request]?.unit }
        ) ?? CanonicalMetricCatalog.descriptor(for: .odometer).expectedUnit
        let gapEvaluation = AdaptiveTelemetryGapPolicy.evaluateSessions(
            sessionTimestamps: bucket.sessionTimestampsByKey[.odometer] ?? [],
            profile: .slowThermalOrState
        )
        let maxGapText = gapEvaluation.maxGapSeconds.rounded() == gapEvaluation.maxGapSeconds
            ? String(Int(gapEvaluation.maxGapSeconds))
            : String(format: "%.1f", gapEvaluation.maxGapSeconds)
        var limitations = ["ECU 報告値の記録範囲推移であり、計量証明値として扱うものではありません。"]
        if !isMonotonic {
            limitations.append("時系列上でオドメータ値の減少を検知したため増分距離は未確定（非算出）としています。")
        } else if samples.count < 2 {
            limitations.append("有効観測点が 2 件未満のため記録範囲内の増分距離は未確定（非算出）としています。")
        }
        let usedPIDs = buildPIDReferences(from: samples, resolvedDefinitions: resolvedDefinitions)
        let evidence = makeEvidence(
            title: "analysis.electrical.extended.odometer.title",
            key: .odometer, unit: unit, usedPIDs: usedPIDs,
            extraConditions: ["適応ギャップ評価: slowThermalOrState（上限 \(maxGapText) 秒）"],
            formulaExpression: "deltaKm = (n >= 2 && monotonic) ? max(0, endKm - startKm) : nil",
            sampleCount: samples.count, limitations: limitations, samplingNote: gapEvaluation.samplingNote
        )
        return OdometerObservation(
            unit: unit, startKilometers: first.value, endKilometers: last.value,
            deltaKilometers: deltaKilometers, isMonotonicNonDecreasing: isMonotonic,
            sampleCount: samples.count, medianGapSeconds: gapEvaluation.medianGapSeconds,
            maxGapSeconds: gapEvaluation.maxGapSeconds, samplingNote: gapEvaluation.samplingNote,
            firstObservedAt: first.observedAt, lastObservedAt: last.observedAt,
            usedPIDs: usedPIDs, evidence: evidence
        )
    }

    /// サンプル列から重複なしのソート済み `PIDReference` 配列を生成します。
    ///
    /// 責務: 解決済み定義のリビジョン・配信元・表示名キーを補完して算出根拠用の PID 参照一覧を組み立てます。
    private static func buildPIDReferences(
        from samples: [ValidSample],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> [CalculationEvidenceDescriptor.PIDReference] {
        var firstByRequest: [OBDPIDRequest: ValidSample] = [:]
        for sample in samples where firstByRequest[sample.request] == nil {
            firstByRequest[sample.request] = sample
        }
        let sortedRequests = firstByRequest.keys.sorted {
            ($0.service, $0.pid, $0.header.map(Int.init) ?? -1) < ($1.service, $1.pid, $1.header.map(Int.init) ?? -1)
        }
        return sortedRequests.compactMap { request in
            guard let representative = firstByRequest[request] else { return nil }
            let definition = resolvedDefinitions[request]
            let pidHex = request.pid > 0xFF ? String(format: "%04X", request.pid) : String(format: "%02X", request.pid)
            let label = firstNonEmptyString([definition?.nameKey, representative.nameKey])
                ?? String(format: "obd.pid.%02X.%@.name", request.service, pidHex)
            return CalculationEvidenceDescriptor.PIDReference(
                request: request, label: label,
                definitionRevision: definition?.revision, masterSource: definition?.masterSource
            )
        }
    }

    /// 共通の算出根拠記述モデルを生成します。
    ///
    /// 責務: 抽出条件・算出式・サンプル数・実測間隔限界・安全表現準拠の制約注記を統一形式で構築します。
    private static func makeEvidence(
        title: String, key: CanonicalMetricKey, unit: String,
        usedPIDs: [CalculationEvidenceDescriptor.PIDReference],
        extraConditions: [String], formulaExpression: String,
        sampleCount: Int, limitations: [String], samplingNote: String?
    ) -> CalculationEvidenceDescriptor {
        let unitSuffix = unit.isEmpty ? "" : " [\(unit)]"
        var conditions = [
            "対象指標キー: \(key.rawValue)\(unitSuffix)",
            "検証済み（verified）・非廃止・端末独自定義（localCustom）除外・有限数値のみを採用"
        ]
        conditions.append(contentsOf: extraConditions)
        var allLimitations = limitations
        if let samplingNote { allLimitations.append(samplingNote) }
        return CalculationEvidenceDescriptor(
            title: title, usedPIDs: usedPIDs, extractionConditions: conditions,
            formulaExpression: formulaExpression, sampleCount: sampleCount, limitations: allLimitations
        )
    }

    /// 候補配列から前後空白除去後の最初の非空文字列を返します。
    ///
    /// 責務: 共通指標キー・単位・表示名キーの表記揺れを吸収しつつ優先順フォールバックを解決します。
    private static func firstNonEmptyString(_ candidates: [String?]) -> String? {
        for candidate in candidates {
            if let trimmed = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
                return trimmed
            }
        }
        return nil
    }
}
