import Foundation

/// 5 系統（#13〜#17）の Tier 1 消費済み指標の単一正本と Tier 2 汎用動的指標の分類・統計算出を担うポリシーです。
nonisolated public struct CategoryDynamicMetricCatalogPolicy: Sendable {
    /// 分類・フィルタ通過後の 1 サンプル内部表現です。
    private struct ValidDynamicSample {
        let sequence: Int64
        let observedAt: Date
        let request: OBDPIDRequest
        let canonicalMetricKey: CanonicalMetricKey?
        let category: OBDPIDCategory
        let nameKey: String?
        let unit: String?
        let value: Double
        let originKind: OBDPIDOriginKind
    }

    /// フィルタ・分類フェーズの集計バケットです。
    private struct FilteredSamplesBucket {
        var groupedByRequest: [OBDPIDRequest: [ValidDynamicSample]] = [:]
        var excludedExperimentalOrLocalCount: Int = 0
        var excludedUnclassifiedCount: Int = 0
    }

    /// 旧未移行 AT 油温 PID（CAN ヘッダーなし）です。
    private static let legacyATFRequest = OBDPIDRequest(service: 0x21, pid: 0x17)
    /// 旧未移行 AT 油温 PID（CAN ヘッダー `0x7E1` 付き）です。
    private static let legacyATFHeaderRequest = OBDPIDRequest(service: 0x21, pid: 0x17, header: 0x7E1)

    /// エンジン系統（#13）の Tier 1 標準カードで消費済みの共通指標キー集合です。
    private static let engineTier1Keys: Set<CanonicalMetricKey> = [
        .engineSpeed,
        .calculatedEngineLoad,
        .timingAdvance,
        .intakeManifoldPressure,
        .shortTermFuelTrimBank1,
        .longTermFuelTrimBank1,
        .shortTermFuelTrimBank2,
        .longTermFuelTrimBank2,
        .massAirFlowRate
    ]

    /// 熱マネジメント系統（#14）の Tier 1 標準カード消費済みおよび二重表示防止の除外キー集合です。
    private static let thermalTier1Keys: Set<CanonicalMetricKey> = [
        .engineCoolantTemperature,
        .engineOilTemperature,
        .atFluidTemperature
    ]

    /// 駆動・ミッション系統（#15）の Tier 1 標準カードで消費済みの共通指標キー集合です。
    private static let drivetrainTier1Keys: Set<CanonicalMetricKey> = [
        .vehicleSpeed,
        .absoluteThrottlePosition,
        .relativeThrottlePosition,
        .acceleratorPedalPositionD,
        .acceleratorPedalPositionE,
        .acceleratorPedalPositionF,
        .relativeAcceleratorPedalPosition,
        .atFluidTemperature
    ]

    /// 電装・ヘルス系統（#17）の Tier 1 標準カードで消費済みの共通指標キー集合です。
    private static let electricalTier1Keys: Set<CanonicalMetricKey> = [
        .batteryVoltage,
        .ambientAirTemperature,
        .distanceWithMILOn,
        .distanceSinceCodesCleared
    ]

    /// エンジン系統（#13）の Tier 1 標準カードで消費済みの OBD 要求集合です。
    private static let engineTier1Requests: Set<OBDPIDRequest> = service01Requests([
        0x04, 0x06, 0x07, 0x08, 0x09, 0x0B, 0x0C, 0x0E, 0x10,
        0x14, 0x15, 0x18, 0x19, 0x24, 0x25, 0x34, 0x35, 0x43
    ])

    /// 熱マネジメント系統（#14）の Tier 1 消費済みおよび旧 AT 油温除外 OBD 要求集合です。
    private static let thermalTier1Requests: Set<OBDPIDRequest> = service01Requests([0x05, 0x5C])
        .union([legacyATFRequest, legacyATFHeaderRequest])

    /// 駆動・ミッション系統（#15）の Tier 1 標準カードで消費済みの OBD 要求集合です。
    private static let drivetrainTier1Requests: Set<OBDPIDRequest> = service01Requests([
        0x0C, 0x0D, 0x11, 0x45, 0x47, 0x48, 0x49, 0x4A, 0x4B, 0x4C, 0x5A
    ]).union([legacyATFRequest, legacyATFHeaderRequest])

    /// 走行・ドライビング系統（#16）の Tier 1 標準カードで消費済みの OBD 要求集合です。
    private static let drivingTier1Requests: Set<OBDPIDRequest> = service01Requests([
        0x04, 0x05, 0x0C, 0x0D, 0x10, 0x24, 0x34, 0x44, 0x5E
    ])

    /// 電装・ヘルス系統（#17）の Tier 1 標準カードで消費済みの OBD 要求集合です。
    private static let electricalTier1Requests: Set<OBDPIDRequest> = service01Requests([
        0x05, 0x0C, 0x0D, 0x21, 0x31, 0x42, 0x46
    ])

    /// Service 01 の PID 配列から `OBDPIDRequest` 集合を生成します。
    ///
    /// 責務: 標準 PID 除外集合の宣言重複を排し、簡潔に要求集合を構築します。
    private static func service01Requests(_ pids: [UInt8]) -> Set<OBDPIDRequest> {
        Set(pids.map { OBDPIDRequest(service: 0x01, pid: UInt16($0)) })
    }

    /// ポリシーを初期化します。
    ///
    /// 責務: ステートレスな Tier 2 動的指標カタログ・集計ポリシーを生成します。
    public init() {}

    /// 指定系統の Tier 1 標準カードで消費済みの `CanonicalMetricKey` 集合を返します。
    ///
    /// 責務: 二重表示防止のため Tier 2 から除外すべき共通指標キーを単一正本として返します。
    /// - Parameter category: 対象の 5 系統カテゴリ。
    /// - Returns: 除外対象となる `CanonicalMetricKey` の集合。
    public static func tier1ConsumedCanonicalKeys(for category: OBDPIDCategory) -> Set<CanonicalMetricKey> {
        switch category {
        case .engine: engineTier1Keys
        case .thermalManagement: thermalTier1Keys
        case .drivetrain: drivetrainTier1Keys
        case .drivingBehavior: []
        case .electrical: electricalTier1Keys
        }
    }

    /// 指定系統の Tier 1 標準カードで消費済みの `OBDPIDRequest` 集合を返します。
    ///
    /// 責務: 共通指標キーを持たない標準・旧互換 PID も含めて Tier 2 から除外する要求識別子集合を返します。
    /// - Parameter category: 対象の 5 系統カテゴリ。
    /// - Returns: 除外対象となる `OBDPIDRequest` の集合。
    public static func tier1ConsumedRequests(for category: OBDPIDCategory) -> Set<OBDPIDRequest> {
        switch category {
        case .engine: engineTier1Requests
        case .thermalManagement: thermalTier1Requests
        case .drivetrain: drivetrainTier1Requests
        case .drivingBehavior: drivingTier1Requests
        case .electrical: electricalTier1Requests
        }
    }

    /// 指定系統の Tier 2 動的指標サマリーを算出します。
    ///
    /// 責務: 単一セッション配列を `summarize(category:sessions:resolvedDefinitions:)` へ委譲します。
    public func summarize(
        category: OBDPIDCategory, samples: [SessionTelemetrySampleInput], resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> CategoryDynamicMetricSummary {
        Self.summarize(category: category, sessions: [samples], resolvedDefinitions: resolvedDefinitions)
    }

    /// 複数セッションから指定系統の Tier 2 動的指標サマリーを算出します。
    ///
    /// 責務: `.experimental`/`.localCustom` と未分類・Tier 1 消費済み・非有限値を除外し、セッション単位ギャップ評価でロバスト統計を算出します。
    public func summarize(
        category: OBDPIDCategory, sessions: [[SessionTelemetrySampleInput]], resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> CategoryDynamicMetricSummary {
        Self.summarize(category: category, sessions: sessions, resolvedDefinitions: resolvedDefinitions)
    }

    /// 指定系統の Tier 2 動的指標サマリーを算出します。
    ///
    /// 責務: 単一セッション配列を `summarize(category:sessions:resolvedDefinitions:)` へ委譲します。
    public static func summarize(
        category: OBDPIDCategory, samples: [SessionTelemetrySampleInput], resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> CategoryDynamicMetricSummary {
        summarize(category: category, sessions: [samples], resolvedDefinitions: resolvedDefinitions)
    }

    /// 複数セッションから指定系統の Tier 2 動的指標サマリーを算出します。
    ///
    /// 責務: `.experimental`/`.localCustom` と未分類・Tier 1 消費済み・非有限値を除外し、セッション単位ギャップ評価でロバスト統計を算出します。
    public static func summarize(
        category: OBDPIDCategory, sessions: [[SessionTelemetrySampleInput]], resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> CategoryDynamicMetricSummary {
        let sessionBuckets = sessions.map {
            collectDynamicSamples(samples: $0, targetCategory: category, resolvedDefinitions: resolvedDefinitions)
        }
        let items = buildSortedItems(from: sessionBuckets, resolvedDefinitions: resolvedDefinitions)
        return CategoryDynamicMetricSummary(
            category: category,
            items: items,
            excludedExperimentalOrLocalCount: sessionBuckets.reduce(0) { $0 + $1.excludedExperimentalOrLocalCount },
            excludedUnclassifiedCount: sessionBuckets.reduce(0) { $0 + $1.excludedUnclassifiedCount }
        )
    }

    /// 全 5 系統分の Tier 2 動的指標サマリーを一括算出します。
    ///
    /// 責務: 単一セッション配列を `summarizeAll(sessions:resolvedDefinitions:)` へ委譲します。
    public static func summarizeAll(
        samples: [SessionTelemetrySampleInput], resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> [OBDPIDCategory: CategoryDynamicMetricSummary] {
        summarizeAll(sessions: [samples], resolvedDefinitions: resolvedDefinitions)
    }

    /// 複数セッションから全 5 系統分の Tier 2 動的指標サマリーを一括算出します。
    ///
    /// 責務: 1 回の走査基準を共有し、セッション跨ぎ空白を除外して全 5 系統の Tier 2 サマリー辞書を構築します。
    public static func summarizeAll(
        sessions: [[SessionTelemetrySampleInput]], resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> [OBDPIDCategory: CategoryDynamicMetricSummary] {
        Dictionary(uniqueKeysWithValues: OBDPIDCategory.allCases.map {
            ($0, summarize(category: $0, sessions: sessions, resolvedDefinitions: resolvedDefinitions))
        })
    }

    /// サンプル群へ P0 除外境界・3 段分類・Tier 1 除外・値域検証を適用し PID ごとにグループ化します。
    ///
    /// 責務: `resolveOptional` 呼び出し前に未検証・独自定義を確実に弾き、未分類項目を 5 系統へ混入させません。
    private static func collectDynamicSamples(
        samples: [SessionTelemetrySampleInput],
        targetCategory: OBDPIDCategory?,
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> FilteredSamplesBucket {
        var bucket = FilteredSamplesBucket()
        for sample in samples {
            let definition = resolvedDefinitions[sample.request]
            guard isVerifiedOfficialOrCommunity(sample: sample, definition: definition) else {
                bucket.excludedExperimentalOrLocalCount += 1
                continue
            }
            let rawCanonicalKey = normalizeKey(sample.canonicalMetricKey)
                ?? normalizeKey(definition?.canonicalMetricKey)
            guard let resolvedCategory = OBDPIDCategoryResolver.resolveOptional(
                canonicalMetricKey: rawCanonicalKey,
                explicitCategory: definition?.category,
                request: sample.request
            ) else {
                bucket.excludedUnclassifiedCount += 1
                continue
            }
            guard targetCategory == nil || resolvedCategory == targetCategory else { continue }
            guard let validSample = makeValidDynamicSample(
                sample: sample,
                definition: definition,
                rawCanonicalKey: rawCanonicalKey,
                resolvedCategory: resolvedCategory
            ) else {
                continue
            }
            bucket.groupedByRequest[sample.request, default: []].append(validSample)
        }
        return bucket
    }

    /// 検証済み・非廃止かつ公式/コミュニティ昇格済み定義であるかを判定します。
    ///
    /// 責務: `.experimental`・`.localCustom`・廃止定義が分類処理へ入る前に P0 境界で遮断します。
    private static func isVerifiedOfficialOrCommunity(
        sample: SessionTelemetrySampleInput,
        definition: OBDPIDDefinition?
    ) -> Bool {
        guard sample.verificationStatus == .verified,
              sample.originKind != .localCustom else {
            return false
        }
        if let definition {
            return !definition.isDeprecated && definition.verificationStatus == .verified && definition.originKind != .localCustom
        }
        return true
    }

    /// 1 件のサンプルが Tier 1 消費済みでなく有限・有効値域内である場合に正規化済みサンプルを返します。
    ///
    /// 責務: Tier 1 重複排除・デコード可否・NaN/Inf 除外・定義値域チェックを一貫適用します。
    private static func makeValidDynamicSample(
        sample: SessionTelemetrySampleInput,
        definition: OBDPIDDefinition?,
        rawCanonicalKey: String?,
        resolvedCategory: OBDPIDCategory
    ) -> ValidDynamicSample? {
        let canonicalKey = rawCanonicalKey.flatMap(CanonicalMetricKey.init(rawValue:))
        if let canonicalKey, tier1ConsumedCanonicalKeys(for: resolvedCategory).contains(canonicalKey) {
            return nil
        }
        guard !tier1ConsumedRequests(for: resolvedCategory).contains(sample.request),
              sample.isDecodable,
              let value = sample.value,
              value.isFinite,
              sample.observedAt.timeIntervalSinceReferenceDate.isFinite,
              isWithinBounds(value: value, sample: sample, definition: definition) else {
            return nil
        }
        let originKind = definition?.originKind ?? sample.originKind
        return ValidDynamicSample(
            sequence: sample.sequence,
            observedAt: sample.observedAt,
            request: sample.request,
            canonicalMetricKey: canonicalKey,
            category: resolvedCategory,
            nameKey: sample.nameKey,
            unit: sample.unit,
            value: value,
            originKind: originKind
        )
    }

    /// グループ化済みサンプルから決定論的順序で `CategoryDynamicMetricItem` 配列を構築します。
    ///
    /// 責務: 各 PID について統計値とセッション単位ギャップ評価を行い、有効 0 件の PID を出力から除外します。
    private static func buildSortedItems(
        from sessionBuckets: [FilteredSamplesBucket],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> [CategoryDynamicMetricItem] {
        let allRequests = Set(sessionBuckets.flatMap { $0.groupedByRequest.keys })
        let sortedRequests = allRequests.sorted { lhs, rhs in
            (lhs.service, lhs.pid, lhs.header.map(Int.init) ?? -1) < (rhs.service, rhs.pid, rhs.header.map(Int.init) ?? -1)
        }
        return sortedRequests.compactMap { request in
            let sessionSamples = sessionBuckets.map { $0.groupedByRequest[request] ?? [] }
            guard sessionSamples.contains(where: { !$0.isEmpty }) else { return nil }
            return buildItem(request: request, sessionSamples: sessionSamples, definition: resolvedDefinitions[request])
        }
    }

    /// 単一 PID グループから統計値・ギャップ情報・算出根拠を含む項目を生成します。
    ///
    /// 責務: 時系列整列・ロバスト統計・セッション単位適応ギャップ評価・定義メタデータ記録を行います。
    private static func buildItem(
        request: OBDPIDRequest,
        sessionSamples: [[ValidDynamicSample]],
        definition: OBDPIDDefinition?
    ) -> CategoryDynamicMetricItem? {
        let byOrder: (ValidDynamicSample, ValidDynamicSample) -> Bool = {
            $0.observedAt != $1.observedAt ? $0.observedAt < $1.observedAt : $0.sequence < $1.sequence
        }
        let sortedBySession = sessionSamples.map { $0.sorted(by: byOrder) }
        let sorted = sortedBySession.flatMap { $0 }.sorted(by: byOrder)
        guard let stats = TelemetryMetricStatistics.compute(from: sorted.map(\.value)) else { return nil }
        let category = sorted[0].category
        let canonicalKey = sorted.lazy.compactMap(\.canonicalMetricKey).first
        let profile: AdaptiveTelemetryGapPolicy.Profile =
            (category == .thermalManagement || category == .electrical) ? .slowThermalOrState : .highFrequencyControl
        let gapEvaluation = AdaptiveTelemetryGapPolicy.evaluateSessions(
            sessionTimestamps: sortedBySession.map { $0.map(\.observedAt) },
            profile: profile
        )
        let displayName = resolveDisplayName(request: request, samples: sorted, definition: definition)
        let unit = resolveUnit(samples: sorted, definition: definition, canonicalKey: canonicalKey)
        let originKind = definition?.originKind ?? sorted[sorted.count - 1].originKind
        let evidence = makeEvidence(
            request: request, displayName: displayName, sampleCount: stats.sampleCount,
            definition: definition, originKind: originKind, samplingNote: gapEvaluation.samplingNote
        )
        return CategoryDynamicMetricItem(
            id: request.formattedCode, request: request, canonicalMetricKey: canonicalKey, category: category,
            displayName: displayName, unit: unit, sampleCount: stats.sampleCount, minValue: stats.minimum,
            medianValue: stats.median, p95Value: stats.p95, maxValue: stats.maximum, latestValue: stats.latestValue,
            medianGapSeconds: gapEvaluation.medianGapSeconds, definitionRevision: definition?.revision,
            originKind: originKind, evidence: evidence
        )
    }

    /// 算出根拠インスペクター向けの `CalculationEvidenceDescriptor` を構築します。
    ///
    /// 責務: `definitionRevision`・`originKind`・`samplingNote` および除外境界条件を記録します。
    private static func makeEvidence(
        request: OBDPIDRequest,
        displayName: String,
        sampleCount: Int,
        definition: OBDPIDDefinition?,
        originKind: OBDPIDOriginKind,
        samplingNote: String?
    ) -> CalculationEvidenceDescriptor {
        var conditions = [
            "定義由来: \(originKind.rawValue)",
            "非有限値（NaN/Inf）・未校正（experimental）・独自定義（localCustom）を除外"
        ]
        if let revision = definition?.revision {
            conditions.insert("定義リビジョン: rev.\(revision)", at: 1)
        }
        var limitations = [
            "選択区間の実測値統計であり、単体部品の良否断定を行うものではありません。"
        ]
        if let samplingNote {
            limitations.append(samplingNote)
        }
        return CalculationEvidenceDescriptor(
            title: displayName,
            usedPIDs: [
                .init(
                    request: request,
                    label: displayName,
                    definitionRevision: definition?.revision,
                    masterSource: definition?.masterSource
                )
            ],
            usedWeatherMetrics: [],
            extractionConditions: conditions,
            formulaExpression: "min / median / p95 / max / latest (n = \(sampleCount))",
            referenceThresholds: [],
            sampleCount: sampleCount,
            limitations: limitations
        )
    }

    /// 表示名またはローカライズキーを優先順で解決します。
    ///
    /// 責務: 定義の `nameKey` → サンプルの `nameKey` → 汎用 `obd.pid.*` キーの順で確定します。
    private static func resolveDisplayName(
        request: OBDPIDRequest,
        samples: [ValidDynamicSample],
        definition: OBDPIDDefinition?
    ) -> String {
        if let defName = normalizeKey(definition?.nameKey) {
            return defName
        }
        if let sampleName = samples.lazy.compactMap({ normalizeKey($0.nameKey) }).first {
            return sampleName
        }
        let pidHex = request.pid > 0xFF
            ? String(format: "%04X", request.pid)
            : String(format: "%02X", request.pid)
        return String(format: "obd.pid.%02X.%@.name", request.service, pidHex)
    }

    /// 数値の単位文字列を優先順で解決します。
    ///
    /// 責務: サンプル単位 → 定義単位 → 共通指標カタログ単位の順で空でない単位を返します。
    private static func resolveUnit(
        samples: [ValidDynamicSample],
        definition: OBDPIDDefinition?,
        canonicalKey: CanonicalMetricKey?
    ) -> String {
        if let sampleUnit = samples.lazy.compactMap({ normalizeKey($0.unit) }).first {
            return sampleUnit
        }
        if let defUnit = normalizeKey(definition?.unit) {
            return defUnit
        }
        return canonicalKey.map { CanonicalMetricCatalog.descriptor(for: $0).expectedUnit } ?? ""
    }

    /// サンプルおよび定義の上下限範囲内に収まるかを検証します。
    ///
    /// 責務: サンプルまたは定義に有効な上下限が設定されている場合に範囲外の異常値を除外します。
    private static func isWithinBounds(
        value: Double,
        sample: SessionTelemetrySampleInput,
        definition: OBDPIDDefinition?
    ) -> Bool {
        let minBound = sample.minimumValue ?? definition?.minimumValue
        let maxBound = sample.maximumValue ?? definition?.maximumValue
        if let minBound, minBound.isFinite, value < minBound {
            return false
        }
        if let maxBound, maxBound.isFinite, value > maxBound {
            return false
        }
        return true
    }

    /// 前後空白を除去し、空文字を `nil` へ正規化します。
    ///
    /// 責務: 共通指標キーや表示名キーの表記揺れを吸収します。
    private static func normalizeKey(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
