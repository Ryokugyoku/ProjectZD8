import Foundation
import ZD8Domain

/// 第 2 層「熱マネジメント解析（#14）」の Tier 1 拡張診断 5 指標および Tier 2 動的指標の純粋プレゼンテーションモデルです。
///
/// AT 油温（#15 正本）は対象外とし、触媒・MT/デフ油温・インタークーラー・DPF・冷却ファンと残余 Tier 2 指標のみを保持します。
nonisolated struct ThermalExtendedAnalysisPresentation: Equatable, Sendable {
    /// 熱マネジメント Tier 1 拡張指標 1 件分のカード表示モデルです。
    nonisolated struct ExtendedMetricCard: Equatable, Identifiable, Sendable {
        /// 一意識別子です。
        let id: String
        /// 拡張指標の種別です。
        let kind: ThermalExtendedDiagnosticsPolicy.MetricKind
        /// 対応する共通指標キーです。
        let canonicalMetricKey: CanonicalMetricKey
        /// 指標見出しのローカライズキーです。
        let titleKey: String
        /// 数値の単位です。
        let unit: String
        /// Capability または観測データの存在に基づく表示可否です。
        let isVisible: Bool
        /// 有効サンプルが 1 件以上観測されたかを示します。
        let hasData: Bool
        /// 観測状態バッジのローカライズキーです（観測済み時は `nil`）。
        let statusKey: String?
        /// 最小値表記です（未観測時は `"--"`）。
        let minText: String
        /// 中央値表記です（未観測時は `"--"`）。
        let medianText: String
        /// 95 パーセンタイル表記です（未観測時は `"--"`）。
        let p95Text: String
        /// 最大値表記です（未観測時は `"--"`）。
        let maxText: String
        /// 最新値表記です（未観測時は `"--"`）。
        let latestText: String
        /// 有効サンプル件数です。
        let sampleCount: Int
        /// `"n = 12"` または `"--"` 表記です。
        let sampleCountText: String
        /// 実測中央サンプリング間隔表記です（算出不能時は `nil`）。
        let medianGapText: String?
        /// 適用定義リビジョン表記です（未解決時は `nil`）。
        let definitionRevisionText: String?
        /// 定義由来ローカライズキーです（未解決時は `nil`）。
        let originKindKey: String?
        /// 実測中央サンプリング間隔に基づく補間限界注記です。
        let samplingNote: String?
        /// 算出根拠 `ⓘ` インスペクターです。
        let inspector: AnalysisCalculationInspectorPresentation?
    }

    /// 熱マネジメント系統の Tier 2 汎用動的指標 1 件分の表示項目です。
    nonisolated struct DynamicMetricItem: Equatable, Identifiable, Sendable {
        /// 一意識別子です。
        let id: String
        /// 16 進 OBD 要求コード表記です。
        let formattedCode: String
        /// 共通指標キー文字列です（未設定時は `nil`）。
        let canonicalMetricKey: String?
        /// 表示名称またはローカライズキーです。
        let titleKey: String
        /// 数値の単位です。
        let unit: String
        /// 有効サンプル件数です。
        let sampleCount: Int
        /// `"n = 12"` 形式のサンプル件数表記です。
        let sampleCountText: String
        /// 最小値表記です（欠落時は `"--"`）。
        let minText: String
        /// 中央値表記です（欠落時は `"--"`）。
        let medianText: String
        /// p95 値表記です（欠落時は `"--"`）。
        let p95Text: String
        /// 最大値表記です（欠落時は `"--"`）。
        let maxText: String
        /// 最新値表記です（欠落時は `"--"`）。
        let latestText: String
        /// 実測中央サンプリング間隔表記です（算出不能時は `nil`）。
        let medianGapText: String?
        /// 適用定義リビジョン表記です。
        let definitionRevisionText: String?
        /// 定義由来ローカライズキーです。
        let originKindKey: String?
        /// 補間限界注記です。
        let samplingNote: String?
        /// 算出根拠 `ⓘ` インスペクターです。
        let inspector: AnalysisCalculationInspectorPresentation
    }

    /// 熱マネジメント系統の Tier 2 汎用動的指標セクションです。
    nonisolated struct DynamicMetricsSection: Equatable, Sendable {
        /// 残余 Tier 2 指標が 1 件以上存在する場合のみ `true` です。
        let isVisible: Bool
        /// セクション見出しのローカライズキーです。
        let titleKey: String
        /// Tier 1 消費済み・AT 油温系・未検証・独自定義を除外した残余指標一覧です。
        let items: [DynamicMetricItem]
        /// 未校正・独自定義により除外された件数です。
        let excludedExperimentalOrLocalCount: Int
        /// 未分類により除外された件数です。
        let excludedUnclassifiedCount: Int
    }

    private static let insufficientStatusKey = "analysis.phase4.badge.unobserved"
    private static let dynamicSectionTitleKey = "analysis.phase4.dynamic_section.title"

    /// 解析対象となったセッション件数およびセクション見出しキーです。
    let analyzedSessionCount: Int
    let sectionTitleKey: String
    /// Tier 1 拡張 5 指標カード一覧です。
    let metrics: [ExtendedMetricCard]
    /// Tier 2 汎用動的指標セクションです。
    let dynamicMetricsSection: DynamicMetricsSection

    /// 表示対象（`isVisible == true`）の Tier 1 拡張指標カード一覧を返します。
    var visibleMetrics: [ExtendedMetricCard] { metrics.filter(\.isVisible) }

    /// Tier 1 拡張または Tier 2 動的指標のいずれかが表示可能かを示します。
    var hasAnyVisibleSection: Bool { !visibleMetrics.isEmpty || dynamicMetricsSection.isVisible }

    /// 指定種別の Tier 1 拡張指標カードを返します。
    ///
    /// 責務: 指標種別に対応する表示モデルを返します。
    func metric(for kind: ThermalExtendedDiagnosticsPolicy.MetricKind) -> ExtendedMetricCard? {
        metrics.first { $0.kind == kind }
    }

    /// 安全表現検証（`SessionAnalysisSafetyValidator`）対象となるインスペクター本文を収集します。
    ///
    /// 責務: 表示可能な Tier 1 拡張・Tier 2 動的指標インスペクターの全テキストを集約します。
    func collectValidationTexts() -> [String] {
        let tier1Texts = visibleMetrics.compactMap(\.inspector).flatMap { $0.collectValidationTexts() }
        let tier2Texts = dynamicMetricsSection.items.flatMap { $0.inspector.collectValidationTexts() }
        return tier1Texts + tier2Texts
    }

    /// `AnalysisWorkspaceSnapshot` から熱マネジメント拡張診断プレゼンテーションを構築します。
    ///
    /// 責務: 5 拡張指標の Capability 駆動表示・AT 油温除外・Tier 2 動的指標・`ⓘ` 根拠を構築します。
    static func build(from snapshot: AnalysisWorkspaceSnapshot) -> ThermalExtendedAnalysisPresentation {
        let thermalExtended = snapshot.extendedDiagnostics.thermalExtended
        let observationByKind = Dictionary(
            uniqueKeysWithValues: thermalExtended.observations.map { ($0.kind, $0) }
        )
        let cards = ThermalExtendedDiagnosticsPolicy.MetricKind.allCases.map { kind in
            buildExtendedCard(
                kind: kind,
                observation: observationByKind[kind],
                snapshot: snapshot
            )
        }
        let dynamicSection = buildDynamicMetricsSection(
            snapshot.extendedDiagnostics,
            snapshot: snapshot
        )
        return ThermalExtendedAnalysisPresentation(
            analyzedSessionCount: thermalExtended.analyzedSessionCount,
            sectionTitleKey: "analysis.phase4.thermal.extended.section.title",
            metrics: cards,
            dynamicMetricsSection: dynamicSection
        )
    }

    /// 単一の Tier 1 熱拡張指標カードを構築します。
    ///
    /// 責務: データ 0 件かつ Capability 不在時は `isVisible == false` とし、数値欠落は `"--"` で表現します。
    private static func buildExtendedCard(
        kind: ThermalExtendedDiagnosticsPolicy.MetricKind,
        observation: ThermalExtendedDiagnosticsPolicy.MetricObservation?,
        snapshot: AnalysisWorkspaceSnapshot
    ) -> ExtendedMetricCard {
        let isVisible = observation != nil || supportsExtendedMetric(kind, snapshot: snapshot)
        guard let observation else {
            return ExtendedMetricCard(
                id: kind.canonicalMetricKey.rawValue,
                kind: kind,
                canonicalMetricKey: kind.canonicalMetricKey,
                titleKey: kind.titleKey,
                unit: kind.expectedUnit,
                isVisible: isVisible,
                hasData: false,
                statusKey: insufficientStatusKey,
                minText: "--",
                medianText: "--",
                p95Text: "--",
                maxText: "--",
                latestText: "--",
                sampleCount: 0,
                sampleCountText: "--",
                medianGapText: nil,
                definitionRevisionText: nil,
                originKindKey: nil,
                samplingNote: nil,
                inspector: nil
            )
        }
        let inspector = AnalysisCalculationInspectorPresentation.build(
            from: observation.evidence,
            definitions: snapshot.resolvedDefinitions
        )
        return ExtendedMetricCard(
            id: observation.id,
            kind: kind,
            canonicalMetricKey: observation.canonicalMetricKey,
            titleKey: observation.titleKey,
            unit: observation.unit,
            isVisible: true,
            hasData: observation.sampleCount > 0,
            statusKey: observation.sampleCount > 0 ? nil : insufficientStatusKey,
            minText: AnalysisMetricFormatter.unitTextOrDash(observation.minValue, unit: observation.unit, fractionDigits: 1),
            medianText: AnalysisMetricFormatter.unitTextOrDash(observation.medianValue, unit: observation.unit, fractionDigits: 1),
            p95Text: AnalysisMetricFormatter.unitTextOrDash(observation.p95Value, unit: observation.unit, fractionDigits: 1),
            maxText: AnalysisMetricFormatter.unitTextOrDash(observation.maxValue, unit: observation.unit, fractionDigits: 1),
            latestText: AnalysisMetricFormatter.unitTextOrDash(observation.latestValue, unit: observation.unit, fractionDigits: 1),
            sampleCount: observation.sampleCount,
            sampleCountText: observation.sampleCount > 0 ? "n = \(observation.sampleCount)" : "--",
            medianGapText: observation.medianGapSeconds.map {
                "\(AnalysisMetricFormatter.fixedDecimal($0, fractionDigits: 1)) s"
            },
            definitionRevisionText: inspector.pidItems.compactMap(\.revisionText).first,
            originKindKey: inspector.pidItems.compactMap(\.originKindKey).first,
            samplingNote: observation.samplingNote,
            inspector: inspector
        )
    }

    /// 車両が指定熱拡張指標の Capability を保持するか判定します。
    ///
    /// 責務: 共通指標キーおよび既知標準 PID（`01/3C`・`01/7C`）の Capability 対応有無を返します。
    private static func supportsExtendedMetric(
        _ kind: ThermalExtendedDiagnosticsPolicy.MetricKind,
        snapshot: AnalysisWorkspaceSnapshot
    ) -> Bool {
        if snapshot.supportsCanonicalMetric(kind.canonicalMetricKey) {
            return true
        }
        switch kind {
        case .catalystTemperatureB1S1:
            return snapshot.supportsPID(service: 0x01, pid: 0x3C)
        case .dieselParticulateFilterTemperature:
            return snapshot.supportsPID(service: 0x01, pid: 0x7C)
        case .mtDifferentialOilTemperature, .intercoolerOutletTemperature, .coolingFanDuty:
            return false
        }
    }

    /// 熱マネジメント系統の Tier 2 汎用動的指標セクションを構築します。
    ///
    /// 責務: Tier 1 拡張 5 指標・AT 油温系（#15 正本）・未検証・独自定義を確実に除外し残余指標を整形します。
    private static func buildDynamicMetricsSection(
        _ ext: AnalysisWorkspaceExtendedSnapshot,
        snapshot: AnalysisWorkspaceSnapshot
    ) -> DynamicMetricsSection {
        let summary = ext.dynamicSummary(for: .thermalManagement)
        let excludedKeys = Set(
            ThermalExtendedDiagnosticsPolicy.MetricKind.allCases.map(\.canonicalMetricKey)
                + [.atFluidTemperature]
        )
        let excludedRequests = Set<OBDPIDRequest>([
            OBDPIDRequest(service: 0x01, pid: 0x3C),
            OBDPIDRequest(service: 0x01, pid: 0x7C)
        ]).union(ext.thermalExtended.observations.flatMap { $0.evidence.usedPIDs.map(\.request) })

        let items = summary.items.compactMap { item -> DynamicMetricItem? in
            guard isEligibleTier2Item(
                item,
                excludedKeys: excludedKeys,
                excludedRequests: excludedRequests,
                definitions: snapshot.resolvedDefinitions
            ) else {
                return nil
            }
            return makeDynamicItem(item, definitions: snapshot.resolvedDefinitions)
        }
        return DynamicMetricsSection(
            isVisible: !items.isEmpty,
            titleKey: dynamicSectionTitleKey,
            items: items,
            excludedExperimentalOrLocalCount: summary.excludedExperimentalOrLocalCount,
            excludedUnclassifiedCount: summary.excludedUnclassifiedCount
        )
    }

    /// Tier 2 候補項目が二重表示・AT 油温混入・未検証/独自定義に該当しないか検証します。
    ///
    /// 責務: #14 への AT 油温混入（旧 `21/17` 全ヘッダー含む）と Tier 1 拡張二重表示・P0 境界違反を防御します。
    private static func isEligibleTier2Item(
        _ item: CategoryDynamicMetricItem,
        excludedKeys: Set<CanonicalMetricKey>,
        excludedRequests: Set<OBDPIDRequest>,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> Bool {
        if item.request.service == 0x21 && item.request.pid == 0x17 {
            return false
        }
        if let key = item.canonicalMetricKey, excludedKeys.contains(key) {
            return false
        }
        if excludedRequests.contains(item.request) || item.originKind == .localCustom {
            return false
        }
        guard let def = definitions[item.request] else { return true }
        return isEligibleTier2Definition(def)
    }

    /// 解決済み PID 定義が Tier 2 表示対象（非 AT 油温・現役・検証済み・非独自）か検証します。
    ///
    /// 責務: 定義側の AT 油温混入・廃止定義・非 `.verified`・`.localCustom` を遮断します。
    private static func isEligibleTier2Definition(_ def: OBDPIDDefinition) -> Bool {
        let defKey = def.canonicalMetricKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        if defKey == CanonicalMetricKey.atFluidTemperature.rawValue {
            return false
        }
        return !def.isDeprecated && def.verificationStatus == .verified && def.originKind != .localCustom
    }

    /// `CategoryDynamicMetricItem` を Tier 2 表示項目へ変換します。
    ///
    /// 責務: 統計値・定義リビジョン（定義フォールバック含む）・由来・サンプリング注記・`ⓘ` 根拠を整形します。
    private static func makeDynamicItem(
        _ item: CategoryDynamicMetricItem,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> DynamicMetricItem {
        let inspector = AnalysisCalculationInspectorPresentation.build(
            from: item.evidence,
            definitions: definitions
        )
        let revisionText = item.definitionRevision.map { "rev.\($0)" }
            ?? inspector.pidItems.compactMap(\.revisionText).first
        return DynamicMetricItem(
            id: item.id,
            formattedCode: item.request.formattedCode,
            canonicalMetricKey: item.canonicalMetricKey?.rawValue,
            titleKey: item.displayName,
            unit: item.unit,
            sampleCount: item.sampleCount,
            sampleCountText: "n = \(item.sampleCount)",
            minText: AnalysisMetricFormatter.unitTextOrDash(item.minValue, unit: item.unit, fractionDigits: 2),
            medianText: AnalysisMetricFormatter.unitTextOrDash(item.medianValue, unit: item.unit, fractionDigits: 2),
            p95Text: AnalysisMetricFormatter.unitTextOrDash(item.p95Value, unit: item.unit, fractionDigits: 2),
            maxText: AnalysisMetricFormatter.unitTextOrDash(item.maxValue, unit: item.unit, fractionDigits: 2),
            latestText: AnalysisMetricFormatter.unitTextOrDash(item.latestValue, unit: item.unit, fractionDigits: 2),
            medianGapText: item.medianGapSeconds.map {
                "\(AnalysisMetricFormatter.fixedDecimal($0, fractionDigits: 1)) s"
            },
            definitionRevisionText: revisionText,
            originKindKey: originKey(for: item.originKind),
            samplingNote: item.evidence.limitations.first { $0.contains("サンプリング間隔") },
            inspector: inspector
        )
    }

    /// 定義由来区分に対応するローカライズキーを返します。
    ///
    /// 責務: 公式・コミュニティ承認済みをキー変換し、独自定義は `nil` とします。
    private static func originKey(for originKind: OBDPIDOriginKind) -> String? {
        switch originKind {
        case .officialAdmin: "analysis.inspector.origin.official_admin"
        case .communityApproved: "analysis.inspector.origin.community_approved"
        case .localCustom: nil
        }
    }
}
