import Foundation

/// 熱マネジメント系統（#14）の Tier 1 拡張診断 5 指標を集計するドメインポリシーです。
///
/// 触媒温度（B1S1）・MT/デフ油温・インタークーラー出口温度・DPF 温度・冷却ファンデューティを対象とし、
/// AT 油温（`atFluidTemperature` および旧 `21/17`）は駆動・ミッション系統（#15）正本として厳格に除外します。
nonisolated public struct ThermalExtendedDiagnosticsPolicy: Sendable {
    /// 熱マネジメント系統の Tier 1 拡張診断対象となる 5 指標種別です。
    nonisolated public enum MetricKind: String, CaseIterable, Codable, Equatable, Sendable {
        /// 触媒温度 バンク 1 センサー 1（`°C`）です。
        case catalystTemperatureB1S1
        /// MT / デファレンシャル油温（`°C`）です。
        case mtDifferentialOilTemperature
        /// インタークーラー出口温度（`°C`）です。
        case intercoolerOutletTemperature
        /// DPF 温度（`°C`）です。
        case dieselParticulateFilterTemperature
        /// 冷却ファンデューティ（`%`）です。
        case coolingFanDuty

        /// 対応する `CanonicalMetricCatalog` の正本キーです。
        public var canonicalMetricKey: CanonicalMetricKey {
            switch self {
            case .catalystTemperatureB1S1: .catalystTemperatureB1S1
            case .mtDifferentialOilTemperature: .mtDifferentialOilTemperature
            case .intercoolerOutletTemperature: .intercoolerOutletTemperature
            case .dieselParticulateFilterTemperature: .dieselParticulateFilterTemperature
            case .coolingFanDuty: .coolingFanDuty
            }
        }

        /// `CanonicalMetricCatalog` に定義された期待単位文字列です。
        public var expectedUnit: String {
            CanonicalMetricCatalog.descriptor(for: canonicalMetricKey).expectedUnit
        }

        /// 解析カードおよび算出根拠インスペクターで用いるタイトルローカライズキーです。
        public var titleKey: String {
            switch self {
            case .catalystTemperatureB1S1: "analysis.thermal.extended.catalyst_temp_b1s1.title"
            case .mtDifferentialOilTemperature: "analysis.thermal.extended.mt_diff_oil_temp.title"
            case .intercoolerOutletTemperature: "analysis.thermal.extended.intercooler_outlet_temp.title"
            case .dieselParticulateFilterTemperature: "analysis.thermal.extended.dpf_temp.title"
            case .coolingFanDuty: "analysis.thermal.extended.cooling_fan_duty.title"
            }
        }
    }

    /// 単一拡張指標の客観統計・適応ギャップ・算出根拠を保持する観察結果です。
    nonisolated public struct MetricObservation: Equatable, Sendable, Identifiable {
        /// 一意識別子です（共通指標キーの rawValue を使用します）。
        public var id: String { canonicalMetricKey.rawValue }
        /// 対象指標の種別です。
        public let kind: MetricKind
        /// `CanonicalMetricCatalog` に対応する共通指標キーです。
        public let canonicalMetricKey: CanonicalMetricKey
        /// タイトル表示用ローカライズキーです。
        public let titleKey: String
        /// 採用された数値単位です。
        public let unit: String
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
        /// 有効間隔（`dt > 0`）の実測中央値（秒）です。算出不能時は `nil` です。
        public let medianGapSeconds: TimeInterval?
        /// 実測中央サンプリング間隔に基づく補間限界の日本語注記です。
        public let samplingNote: String?
        /// 透明性インスペクター用の算出根拠記述モデルです。
        public let evidence: CalculationEvidenceDescriptor

        /// 単一拡張指標の観察結果を生成します。
        ///
        /// 責務: 客観統計値・実測中央間隔・補間限界注記・算出根拠を不変値として保持します。
        public init(
            kind: MetricKind,
            canonicalMetricKey: CanonicalMetricKey,
            titleKey: String,
            unit: String,
            sampleCount: Int,
            minValue: Double,
            medianValue: Double,
            p95Value: Double,
            maxValue: Double,
            latestValue: Double?,
            medianGapSeconds: TimeInterval?,
            samplingNote: String?,
            evidence: CalculationEvidenceDescriptor
        ) {
            self.kind = kind
            self.canonicalMetricKey = canonicalMetricKey
            self.titleKey = titleKey
            self.unit = unit
            self.sampleCount = max(0, sampleCount)
            self.minValue = minValue
            self.medianValue = medianValue
            self.p95Value = p95Value
            self.maxValue = maxValue
            self.latestValue = latestValue
            self.medianGapSeconds = medianGapSeconds
            self.samplingNote = samplingNote
            self.evidence = evidence
        }
    }

    /// 熱マネジメント Tier 1 拡張診断 5 指標の統合解析結果です。
    nonisolated public struct Result: Equatable, Sendable {
        /// 解析対象となったセッション数です。
        public let analyzedSessionCount: Int
        /// 触媒温度（B1S1）の観察結果です。有効サンプル 0 件時は `nil` です。
        public let catalystTemperatureB1S1: MetricObservation?
        /// MT / デフ油温の観察結果です。有効サンプル 0 件時は `nil` です。
        public let mtDifferentialOilTemperature: MetricObservation?
        /// インタークーラー出口温度の観察結果です。有効サンプル 0 件時は `nil` です。
        public let intercoolerOutletTemperature: MetricObservation?
        /// DPF 温度の観察結果です。有効サンプル 0 件時は `nil` です。
        public let dieselParticulateFilterTemperature: MetricObservation?
        /// 冷却ファンデューティの観察結果です。有効サンプル 0 件時は `nil` です。
        public let coolingFanDuty: MetricObservation?

        /// 観測された拡張指標を定義順で返します（全指標未観測時は空配列）。
        public var observations: [MetricObservation] {
            [
                catalystTemperatureB1S1,
                mtDifferentialOilTemperature,
                intercoolerOutletTemperature,
                dieselParticulateFilterTemperature,
                coolingFanDuty
            ].compactMap { $0 }
        }

        /// いずれの拡張指標も観測されなかった場合に `true` を返します。
        public var isEmpty: Bool {
            observations.isEmpty
        }

        /// 熱マネジメント Tier 1 拡張診断結果を生成します。
        ///
        /// 責務: 5 指標ごとの観察結果（未観測時は `nil`）と対象セッション数を保持します。
        public init(
            analyzedSessionCount: Int,
            catalystTemperatureB1S1: MetricObservation?,
            mtDifferentialOilTemperature: MetricObservation?,
            intercoolerOutletTemperature: MetricObservation?,
            dieselParticulateFilterTemperature: MetricObservation?,
            coolingFanDuty: MetricObservation?
        ) {
            self.analyzedSessionCount = max(0, analyzedSessionCount)
            self.catalystTemperatureB1S1 = catalystTemperatureB1S1
            self.mtDifferentialOilTemperature = mtDifferentialOilTemperature
            self.intercoolerOutletTemperature = intercoolerOutletTemperature
            self.dieselParticulateFilterTemperature = dieselParticulateFilterTemperature
            self.coolingFanDuty = coolingFanDuty
        }
    }

    /// 検証・分類を通過した 1 サンプルの内部表現です。
    private struct ValidPoint {
        let sessionIndex: Int
        let sequence: Int64
        let observedAt: Date
        let request: OBDPIDRequest
        let nameKey: String?
        let unit: String?
        let value: Double
    }

    /// 文字列の共通指標キーから対象 `MetricKind` への O(1) 逆引き辞書です。
    private static let metricKindsByRawKey: [String: MetricKind] = Dictionary(
        uniqueKeysWithValues: MetricKind.allCases.map { ($0.canonicalMetricKey.rawValue, $0) }
    )

    /// 共通指標キー未付与の標準 Service 01 ログ向け最小限フォールバック対応表です。
    private static let standardFallbackKinds: [OBDPIDRequest: MetricKind] = [
        OBDPIDRequest(service: 0x01, pid: 0x3C): .catalystTemperatureB1S1,
        OBDPIDRequest(service: 0x01, pid: 0x7C): .dieselParticulateFilterTemperature
    ]

    /// ポリシーを初期化します。
    ///
    /// 責務: ステートレスな熱マネジメント Tier 1 拡張診断ポリシーを生成します。
    public init() {}

    /// 単一セッションのサンプル列から熱マネジメント Tier 1 拡張診断を実行します。
    ///
    /// 責務: 1 セッション入力を `analyze(sessions:resolvedDefinitions:)` へ委譲し、5 指標の客観統計を返します。
    /// - Parameters:
    ///   - samples: デコード済み PID サンプル入力配列。
    ///   - resolvedDefinitions: 解決済みの PID 定義辞書（任意）。
    /// - Returns: 5 指標ごとの観察結果（0 件指標は `nil`）を含む診断結果。
    public func analyze(
        samples: [SessionTelemetrySampleInput],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> Result {
        let startedAt = samples.map(\.observedAt).min() ?? Date(timeIntervalSince1970: 0)
        return analyze(
            sessions: [ThermalManagementSessionInput(startedAt: startedAt, samples: samples)],
            resolvedDefinitions: resolvedDefinitions
        )
    }

    /// 複数セッションのテレメトリから熱マネジメント Tier 1 拡張診断を実行します。
    ///
    /// 責務: 未校正・独自定義・AT 油温（`atFluidTemperature` / `21 17`）・非有限値を除外し、5 指標の統計と根拠を算出します。
    /// - Parameters:
    ///   - sessions: 対象車両の熱マネジメントセッション入力配列。
    ///   - resolvedDefinitions: 解決済みの PID 定義辞書（任意）。
    /// - Returns: 5 指標ごとの観察結果（0 件指標は `nil`）を含む診断結果。
    public func analyze(
        sessions: [ThermalManagementSessionInput],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> Result {
        let sortedSessions = sessions.sorted { lhs, rhs in
            if lhs.startedAt != rhs.startedAt { return lhs.startedAt < rhs.startedAt }
            return (lhs.sessionID?.rawValue.uuidString ?? "") < (rhs.sessionID?.rawValue.uuidString ?? "")
        }
        var grouped: [MetricKind: [ValidPoint]] = [:]
        for (sessionIndex, session) in sortedSessions.enumerated() {
            for sample in session.samples {
                let definition = resolvedDefinitions[sample.request]
                guard isValidSample(sample, definition: definition),
                      let kind = resolveMetricKind(for: sample, definition: definition),
                      let value = sample.value else {
                    continue
                }
                let point = ValidPoint(
                    sessionIndex: sessionIndex, sequence: sample.sequence, observedAt: sample.observedAt,
                    request: sample.request, nameKey: sample.nameKey, unit: sample.unit, value: value
                )
                grouped[kind, default: []].append(point)
            }
        }
        let obs: (MetricKind) -> MetricObservation? = { kind in
            buildObservation(for: kind, points: grouped[kind] ?? [], resolvedDefinitions: resolvedDefinitions)
        }
        return Result(
            analyzedSessionCount: sortedSessions.count,
            catalystTemperatureB1S1: obs(.catalystTemperatureB1S1),
            mtDifferentialOilTemperature: obs(.mtDifferentialOilTemperature),
            intercoolerOutletTemperature: obs(.intercoolerOutletTemperature),
            dieselParticulateFilterTemperature: obs(.dieselParticulateFilterTemperature),
            coolingFanDuty: obs(.coolingFanDuty)
        )
    }

    /// 1 件のサンプルが検証済み由来・デコード可能・有限値・有効値域内・非 AT 油温であるかを判定します。
    ///
    /// 責務: `.verified` かつ非 `.localCustom`、有限値・有限時刻、範囲内、および旧 `21/17` 除外を保証します。
    private func isValidSample(
        _ sample: SessionTelemetrySampleInput,
        definition: OBDPIDDefinition?
    ) -> Bool {
        guard !isLegacyATFRequest(sample.request),
              isVerifiedOrigin(sample: sample, definition: definition),
              sample.isDecodable,
              let value = sample.value,
              value.isFinite,
              sample.observedAt.timeIntervalSinceReferenceDate.isFinite else {
            return false
        }
        return isWithinBounds(value: value, sample: sample, definition: definition)
    }

    /// 旧未移行 AT 油温要求（`21/17`）であるかを判定します。
    ///
    /// 責務: #15 正本である旧 AT 油温要求をヘッダー有無を問わず除外対象として識別します。
    private func isLegacyATFRequest(_ request: OBDPIDRequest) -> Bool {
        request.service == 0x21 && request.pid == 0x17
    }

    /// サンプルおよび解決済み定義が検証済みかつ `.localCustom` 以外かを判定します。
    ///
    /// 責務: 未校正（`.experimental`）および端末独自定義（`.localCustom`）を二重に遮断します。
    private func isVerifiedOrigin(
        sample: SessionTelemetrySampleInput,
        definition: OBDPIDDefinition?
    ) -> Bool {
        guard sample.isVerifiedOfficialOrCommunity else {
            return false
        }
        guard let definition else {
            return true
        }
        return definition.verificationStatus == .verified && definition.originKind != .localCustom
    }

    /// サンプルおよび定義に設定された上下限範囲内であるかを検査します。
    ///
    /// 責務: 有限な最小・最大境界が設定されている場合に異常な範囲外数値を除外します。
    private func isWithinBounds(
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

    /// サンプルの共通指標キーまたは既知標準要求から拡張 5 指標種別を解決します。
    ///
    /// 責務: `atFluidTemperature` を含む対象外キーを確実に除外し、対象 5 指標のみを返します。
    private func resolveMetricKind(
        for sample: SessionTelemetrySampleInput,
        definition: OBDPIDDefinition?
    ) -> MetricKind? {
        if let rawKey = normalizeKey(sample.canonicalMetricKey) ?? normalizeKey(definition?.canonicalMetricKey) {
            guard rawKey != CanonicalMetricKey.atFluidTemperature.rawValue else {
                return nil
            }
            return Self.metricKindsByRawKey[rawKey]
        }
        return Self.standardFallbackKinds[sample.request]
    }

    /// 単一拡張指標の有効サンプル群から統計・ギャップ評価・算出根拠を生成します。
    ///
    /// 責務: 0 件時は `nil` を返し、1 件以上時は時系列整列・ロバスト統計・`.slowThermalOrState` 評価を実行します。
    private func buildObservation(
        for kind: MetricKind,
        points: [ValidPoint],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> MetricObservation? {
        guard !points.isEmpty else {
            return nil
        }
        let sortedPoints = points.sorted { lhs, rhs in
            if lhs.observedAt != rhs.observedAt { return lhs.observedAt < rhs.observedAt }
            if lhs.sessionIndex != rhs.sessionIndex { return lhs.sessionIndex < rhs.sessionIndex }
            return lhs.sequence < rhs.sequence
        }
        guard let stats = TelemetryMetricStatistics.compute(from: sortedPoints.map(\.value)) else {
            return nil
        }
        let gapEvaluation = evaluateGap(for: sortedPoints)
        let unit = resolveUnit(for: kind, points: sortedPoints, resolvedDefinitions: resolvedDefinitions)
        let usedPIDs = buildUsedPIDs(from: sortedPoints, resolvedDefinitions: resolvedDefinitions)
        let evidence = buildEvidence(
            kind: kind,
            sampleCount: stats.sampleCount,
            usedPIDs: usedPIDs,
            samplingNote: gapEvaluation.samplingNote
        )
        return MetricObservation(
            kind: kind,
            canonicalMetricKey: kind.canonicalMetricKey,
            titleKey: kind.titleKey,
            unit: unit,
            sampleCount: stats.sampleCount,
            minValue: stats.minimum,
            medianValue: stats.median,
            p95Value: stats.p95,
            maxValue: stats.maximum,
            latestValue: stats.latestValue,
            medianGapSeconds: gapEvaluation.medianGapSeconds,
            samplingNote: gapEvaluation.samplingNote,
            evidence: evidence
        )
    }

    /// セッション内タイムスタンプ群から `.slowThermalOrState` プロファイルでギャップを評価します。
    ///
    /// 責務: セッション間の非走行空白を中央間隔へ混入させず、`AdaptiveTelemetryGapPolicy` により実測間隔と注記を得ます。
    private func evaluateGap(for sortedPoints: [ValidPoint]) -> AdaptiveTelemetryGapPolicy.Evaluation {
        let groupedBySession = Dictionary(grouping: sortedPoints, by: \.sessionIndex)
        let sessionEvaluations = groupedBySession.keys.sorted().compactMap { sessionIndex -> AdaptiveTelemetryGapPolicy.Evaluation? in
            let timestamps = (groupedBySession[sessionIndex] ?? []).map(\.observedAt)
            let evaluation = AdaptiveTelemetryGapPolicy.evaluate(
                timestamps: timestamps,
                profile: .slowThermalOrState
            )
            return evaluation.medianGapSeconds != nil ? evaluation : nil
        }
        if let conservative = sessionEvaluations.max(by: {
            ($0.medianGapSeconds ?? 0) < ($1.medianGapSeconds ?? 0)
        }) {
            return conservative
        }
        return AdaptiveTelemetryGapPolicy.evaluate(timestamps: [], profile: .slowThermalOrState)
    }

    /// 観測サンプル群に実在した OBD-II PID 参照を決定論的順序で組み立てます。
    ///
    /// 責務: 重複を排除した採用 PID リストに名称キーと定義メタデータを紐付けます。
    private func buildUsedPIDs(
        from points: [ValidPoint],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> [CalculationEvidenceDescriptor.PIDReference] {
        var byRequest: [OBDPIDRequest: ValidPoint] = [:]
        for point in points where byRequest[point.request] == nil {
            byRequest[point.request] = point
        }
        let sortedRequests = byRequest.keys.sorted { lhs, rhs in
            (lhs.service, lhs.pid, lhs.header.map(Int.init) ?? -1)
                < (rhs.service, rhs.pid, rhs.header.map(Int.init) ?? -1)
        }
        return sortedRequests.map { request in
            let definition = resolvedDefinitions[request]
            let pidHex = request.pid > 0xFF
                ? String(format: "%04X", request.pid)
                : String(format: "%02X", request.pid)
            let fallbackLabel = String(format: "obd.pid.%02X.%@.name", request.service, pidHex)
            let label = normalizeKey(definition?.nameKey)
                ?? normalizeKey(byRequest[request]?.nameKey)
                ?? fallbackLabel
            return CalculationEvidenceDescriptor.PIDReference(
                request: request,
                label: label,
                definitionRevision: definition?.revision,
                masterSource: definition?.masterSource
            )
        }
    }

    /// 指標の単位文字列を優先順で解決します。
    ///
    /// 責務: サンプル単位・定義単位・`CanonicalMetricCatalog` の期待単位の順で空でない単位を返します。
    private func resolveUnit(
        for kind: MetricKind,
        points: [ValidPoint],
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> String {
        if let sampleUnit = points.lazy.compactMap({ normalizeKey($0.unit) }).first {
            return sampleUnit
        }
        for point in points {
            if let defUnit = normalizeKey(resolvedDefinitions[point.request]?.unit) {
                return defUnit
            }
        }
        return kind.expectedUnit
    }

    /// 安全表現ガイドライン準拠の `CalculationEvidenceDescriptor` を構築します。
    ///
    /// 責務: 抽出条件・算出式・サンプル数・補間限界注記を構造化し、故障断定や修理処方を排除します。
    private func buildEvidence(
        kind: MetricKind,
        sampleCount: Int,
        usedPIDs: [CalculationEvidenceDescriptor.PIDReference],
        samplingNote: String?
    ) -> CalculationEvidenceDescriptor {
        var limitations = [
            "選択区間の実測値統計であり、走行環境・車両仕様により観測範囲は変動します。"
        ]
        if let samplingNote {
            limitations.append(samplingNote)
        }
        return CalculationEvidenceDescriptor(
            title: kind.titleKey,
            usedPIDs: usedPIDs,
            usedWeatherMetrics: [],
            extractionConditions: [
                "検証済み（verified）かつ公式／コミュニティ由来（localCustom 除外）の有限サンプルのみ採用",
                "共通指標キー: \(kind.canonicalMetricKey.rawValue)",
                "未デコード・定義値域外・AT油温系指標（at_fluid_temperature / 21 17）を除外"
            ],
            formulaExpression: "min / median / p95 / max / latest (n = \(sampleCount))",
            referenceThresholds: [],
            sampleCount: sampleCount,
            limitations: limitations
        )
    }

    /// 文字列の前後空白を除去し、空文字を `nil` へ正規化します。
    ///
    /// 責務: 共通指標キー・単位・名称キーの表記揺れを吸収します。
    private func normalizeKey(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
