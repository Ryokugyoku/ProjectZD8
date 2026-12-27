import Foundation
import ZD8Domain

/// 第 2 層「エンジン解析（#13）」の Tier 1 拡張診断および Tier 2 動的指標の純粋プレゼンテーションモデルです。
nonisolated struct EngineExtendedAnalysisPresentation: Equatable, Sendable {
    /// 単一指標のロバスト統計・定義メタデータ・`ⓘ` 算出根拠を束ねる共通表示モデルです。
    nonisolated struct MetricStats: Equatable, Sendable {
        /// 最小・中央・p95・最大・最新値表記です（未観測時は `"--"`）。
        let minText: String
        let medianText: String
        let p95Text: String
        let maxText: String
        let latestText: String
        /// 有効サンプル件数および `"n = X"` 表記です（未観測時は `0` / `"--"`）。
        let sampleCount: Int
        let sampleCountText: String
        /// 実測中央サンプリング間隔表記・適用定義リビジョン・由来キー・補間限界注記・`ⓘ` 根拠です。
        let medianGapText: String?
        let definitionRevisionText: String?
        let originKindKey: String?
        let samplingNote: String?
        let inspector: AnalysisCalculationInspectorPresentation?

        /// 未観測・欠落時の空統計スナップショットです。
        static let empty = MetricStats(
            minText: "--", medianText: "--", p95Text: "--", maxText: "--", latestText: "--", sampleCount: 0,
            sampleCountText: "--", medianGapText: nil, definitionRevisionText: nil, originKindKey: nil, samplingNote: nil, inspector: nil)
    }

    /// Tier 2 動的指標 1 件分の表示項目です。
    nonisolated struct DynamicMetricItem: Equatable, Identifiable, Sendable {
        /// 一意識別子・16 進要求コード・共通指標キー・見出しキー・単位・統計メタデータです。
        let id: String
        let formattedCode: String
        let canonicalMetricKey: String?
        let titleKey: String
        let unit: String
        let stats: MetricStats
    }

    /// エンジン系統の Tier 2 汎用動的指標セクションです。
    nonisolated struct DynamicMetricsSection: Equatable, Sendable {
        /// 残余指標 1 件以上で `true`・見出しキー・残余指標一覧・除外件数です。
        let isVisible: Bool
        let titleKey: String
        let items: [DynamicMetricItem]
        let excludedExperimentalOrLocalCount: Int
        let excludedUnclassifiedCount: Int
    }

    /// VVT（可変バルブタイミング）単一チャネルの純粋表示行です。
    nonisolated struct VVTChannelRow: Equatable, Identifiable, Sendable {
        /// チャネル識別子・種別・見出しキー・可視性・観測有無・状態バッジキーです。
        let id: String
        let channel: EngineVVTAndKnockDiagnosticsPolicy.ChannelKind
        let titleKey: String
        let isVisible: Bool
        let hasData: Bool
        let statusKey: String?
        /// 実進角・目標角の統計と根拠メタデータです。
        let actualStats: MetricStats
        let targetStats: MetricStats
        /// 結合偏差有無および偏差統計（平均絶対・p95・最大・符号付き平均・許容窓・ペア数・根拠）です。
        let hasDeviation: Bool
        let deviationMeanAbsText: String
        let deviationP95AbsText: String
        let deviationMaxAbsText: String
        let deviationSignedMeanText: String
        let joinToleranceText: String?
        let pairedSampleCount: Int
        let deviationSamplingNote: String?
        let deviationInspector: AnalysisCalculationInspectorPresentation?

        /// 代表サンプル件数・件数表記・定義メタデータ・代表 `ⓘ` インスペクターです。
        var sampleCount: Int { max(actualStats.sampleCount, targetStats.sampleCount) }
        var sampleCountText: String { sampleCount > 0 ? "n = \(sampleCount)" : "--" }
        var definitionRevisionText: String? { actualStats.definitionRevisionText ?? targetStats.definitionRevisionText }
        var originKindKey: String? { actualStats.originKindKey ?? targetStats.originKindKey }
        var samplingNote: String? { deviationSamplingNote ?? actualStats.samplingNote ?? targetStats.samplingNote }
        var primaryInspector: AnalysisCalculationInspectorPresentation? { deviationInspector ?? actualStats.inspector ?? targetStats.inspector }
    }

    /// VVT 目標/実角偏差カード全体の表示モデルです。
    nonisolated struct VVTSection: Equatable, Sendable {
        /// 表示可否・データ有無・見出しキー・全 4 チャネル行です。
        let isVisible: Bool
        let hasData: Bool
        let titleKey: String
        let channels: [VVTChannelRow]
        /// 表示対象（`isVisible == true`）チャネルのみを返します。
        var visibleChannels: [VVTChannelRow] { channels.filter(\.isVisible) }
    }

    /// ノック関連 1 指標（ノック補正またはノック遅角）の表示項目です。
    nonisolated struct KnockMetricItem: Equatable, Identifiable, Sendable {
        /// キー識別子・見出し・可視性・データ有無・状態バッジ・イベント件数・統計です。
        let id: String
        let canonicalMetricKey: CanonicalMetricKey
        let titleKey: String
        let isVisible: Bool
        let hasData: Bool
        let statusKey: String?
        let hasObservedEvent: Bool
        let nonZeroSampleCount: Int
        let nonZeroSampleCountText: String
        let stats: MetricStats
    }

    /// ノック補正・遅角カードの表示モデルです。
    nonisolated struct KnockSection: Equatable, Sendable {
        /// 可視性・データ有無・イベント有無・見出しキー・補正・遅角項目です。
        let isVisible: Bool
        let hasData: Bool
        let hasAnyKnockEvent: Bool
        let titleKey: String
        let correction: KnockMetricItem
        let retard: KnockMetricItem
        /// 表示対象のノック項目一覧を返します。
        var visibleItems: [KnockMetricItem] { [correction, retard].filter(\.isVisible) }
    }

    /// 単一気筒のラフネス統計表示行です。
    nonisolated struct CylinderRoughnessRow: Equatable, Identifiable, Sendable {
        /// 気筒番号・見出し・可視性・データ有無・状態バッジ・最大気筒フラグ・統計です。
        let id: Int
        let cylinder: EngineCylinderRoughnessDiagnosticsPolicy.CylinderNumber
        let titleKey: String
        let isVisible: Bool
        let hasData: Bool
        let statusKey: String?
        let isPeakCylinder: Bool
        let stats: MetricStats
    }

    /// 気筒別ラフネス・気筒間ばらつきカードの表示モデルです。
    nonisolated struct CylinderRoughnessSection: Equatable, Sendable {
        /// 可視性・データ有無・見出し・各気筒・ピーク情報・気筒間レンジ・横断インスペクターです。
        let isVisible: Bool
        let hasData: Bool
        let titleKey: String
        let cylinders: [CylinderRoughnessRow]
        let peakCylinderNumber: Int?
        let peakValueText: String
        let interCylinderMedianRangeText: String
        let interCylinderMaximumRangeText: String
        let interCylinderLatestRangeText: String
        let summaryInspector: AnalysisCalculationInspectorPresentation?
        /// 表示対象（`isVisible == true`）の気筒行一覧を返します。
        var visibleCylinders: [CylinderRoughnessRow] { cylinders.filter(\.isVisible) }
    }

    /// 単一気筒の失火カウンタ表示行です。
    nonisolated struct CylinderMisfireRow: Equatable, Identifiable, Sendable {
        /// 気筒番号・見出し・可視性・データ有無・状態バッジ・発生フラグ・増分/初期値・統計です。
        let id: Int
        let cylinder: EngineCylinderRoughnessDiagnosticsPolicy.CylinderNumber
        let titleKey: String
        let isVisible: Bool
        let hasData: Bool
        let statusKey: String?
        let hasMisfireOccurrence: Bool
        let sessionIncrementText: String
        let initialValueText: String
        let stats: MetricStats
    }

    /// 気筒別失火カウンタカードの表示モデルです。
    nonisolated struct MisfireSection: Equatable, Sendable {
        /// 可視性・データ有無・見出し・各気筒・合計増分・発生気筒群・横断インスペクターです。
        let isVisible: Bool
        let hasData: Bool
        let titleKey: String
        let cylinders: [CylinderMisfireRow]
        let totalSessionIncrementText: String
        let occurredCylinderNumbers: [Int]
        let incrementedCylinderNumbers: [Int]
        let summaryInspector: AnalysisCalculationInspectorPresentation?
        /// 表示対象（`isVisible == true`）の気筒行一覧を返します。
        var visibleCylinders: [CylinderMisfireRow] { cylinders.filter(\.isVisible) }
    }

    /// 燃圧・トルク・燃料消費率・EGR の単一指標表示項目です。
    nonisolated struct FuelTorqueMetricItem: Equatable, Identifiable, Sendable {
        /// 指標種別・共通指標キー・見出し・単位・可視性・データ有無・状態バッジ・統計です。
        let id: String
        let kind: EngineFuelTorqueDiagnosticsPolicy.MetricKind
        let canonicalMetricKey: CanonicalMetricKey
        let titleKey: String
        let unit: String
        let isVisible: Bool
        let hasData: Bool
        let statusKey: String?
        let stats: MetricStats
    }

    /// 燃圧・トルク・燃料消費率・EGR カード全体の表示モデルです。
    nonisolated struct FuelTorqueSection: Equatable, Sendable {
        /// 可視性・データ有無・見出し・全 7 指標一覧です。
        let isVisible: Bool
        let hasData: Bool
        let titleKey: String
        let metrics: [FuelTorqueMetricItem]
        /// 表示対象（`isVisible == true`）の指標項目一覧を返します。
        var visibleMetrics: [FuelTorqueMetricItem] { metrics.filter(\.isVisible) }
    }

    private static let insufficientKey = "analysis.phase4.badge.unobserved"
    private static let vvtKnockTitleKey = "analysis.phase4.engine.vvt_knock.section.title"

    private typealias FuelTorqueSpec = (
        kind: EngineFuelTorqueDiagnosticsPolicy.MetricKind, key: CanonicalMetricKey,
        standardPID: UInt16, titleKey: String, digits: Int
    )

    private static let fuelTorqueSpecs: [FuelTorqueSpec] = [
        (.fuelRailPressureRelative, .fuelRailPressureRelative, 0x22, "analysis.engine.fuel_rail_pressure_relative.title", 1),
        (.fuelRailGaugePressure, .fuelRailGaugePressure, 0x23, "analysis.engine.fuel_rail_gauge_pressure.title", 1),
        (.fuelRailAbsolutePressure, .fuelRailAbsolutePressure, 0x59, "analysis.engine.fuel_rail_absolute_pressure.title", 1),
        (.actualEngineTorque, .actualEngineTorque, 0x62, "analysis.engine.actual_engine_torque.title", 1),
        (.engineReferenceTorque, .engineReferenceTorque, 0x63, "analysis.engine.engine_reference_torque.title", 0),
        (.engineFuelRate, .engineFuelRate, 0x5E, "analysis.engine.fuel_rate.title", 2),
        (.commandedEGR, .commandedEGR, 0x2C, "analysis.engine.commanded_egr.title", 1)
    ]

    private static let tier1ExtendedKeys: Set<CanonicalMetricKey> = [
        .vvtIntakeAngleBank1, .vvtIntakeTargetBank1, .vvtExhaustAngleBank1, .vvtExhaustTargetBank1, .vvtIntakeAngleBank2,
        .vvtExhaustAngleBank2, .knockCorrection, .knockRetard, .cylinderRoughnessCyl1, .cylinderRoughnessCyl2,
        .cylinderRoughnessCyl3, .cylinderRoughnessCyl4, .misfireCountCyl1, .misfireCountCyl2, .misfireCountCyl3,
        .misfireCountCyl4, .fuelRailPressureRelative, .fuelRailGaugePressure, .fuelRailAbsolutePressure,
        .actualEngineTorque, .engineReferenceTorque, .engineFuelRate, .commandedEGR]

    private static let roughnessKeys: [EngineCylinderRoughnessDiagnosticsPolicy.CylinderNumber: CanonicalMetricKey] = [
        .cylinder1: .cylinderRoughnessCyl1, .cylinder2: .cylinderRoughnessCyl2,
        .cylinder3: .cylinderRoughnessCyl3, .cylinder4: .cylinderRoughnessCyl4]
    private static let misfireKeys: [EngineCylinderRoughnessDiagnosticsPolicy.CylinderNumber: CanonicalMetricKey] = [
        .cylinder1: .misfireCountCyl1, .cylinder2: .misfireCountCyl2,
        .cylinder3: .misfireCountCyl3, .cylinder4: .misfireCountCyl4]

    /// ラフネス・失火統合セクション見出しキーと各サブセクション・P0 除外件数です。
    let roughnessMisfireSectionTitleKey: String
    let vvtSection: VVTSection
    let knockSection: KnockSection
    let roughnessSection: CylinderRoughnessSection
    let misfireSection: MisfireSection
    let fuelTorqueSection: FuelTorqueSection
    let dynamicMetricsSection: DynamicMetricsSection
    let excludedUnverifiedOrLocalCount: Int

    /// Tier 1 拡張または Tier 2 動的指標のいずれかが表示可能かを示します。
    var hasAnyVisibleSection: Bool {
        vvtSection.isVisible || knockSection.isVisible || roughnessSection.isVisible
            || misfireSection.isVisible || fuelTorqueSection.isVisible || dynamicMetricsSection.isVisible
    }

    /// 安全表現検証（`SessionAnalysisSafetyValidator`）対象となるインスペクター本文を収集します。
    ///
    /// 責務: 表示可能な全拡張セクションおよび Tier 2 動的指標インスペクターのテキストを集約します。
    func collectValidationTexts() -> [String] {
        let vvtInsps = vvtSection.visibleChannels.flatMap { [$0.actualStats.inspector, $0.targetStats.inspector, $0.deviationInspector] }
        let all: [AnalysisCalculationInspectorPresentation?] = vvtInsps
            + knockSection.visibleItems.map(\.stats.inspector)
            + roughnessSection.visibleCylinders.map(\.stats.inspector) + [roughnessSection.summaryInspector]
            + misfireSection.visibleCylinders.map(\.stats.inspector) + [misfireSection.summaryInspector]
            + fuelTorqueSection.visibleMetrics.map(\.stats.inspector) + dynamicMetricsSection.items.map(\.stats.inspector)
        return all.compactMap { $0 }.flatMap { $0.collectValidationTexts() }
    }

    /// `AnalysisWorkspaceSnapshot` からエンジン拡張診断プレゼンテーションを構築します。
    ///
    /// 責務: Capability 駆動表示・未観測 `"--"`・Tier 1/2 重複除外・`ⓘ` 根拠を統合生成します。
    static func build(from snapshot: AnalysisWorkspaceSnapshot) -> EngineExtendedAnalysisPresentation {
        let ext = snapshot.extendedDiagnostics
        return EngineExtendedAnalysisPresentation(
            roughnessMisfireSectionTitleKey: "analysis.phase4.engine.roughness_misfire.section.title",
            vvtSection: buildVVTSection(ext.engineVVTAndKnock, snapshot: snapshot),
            knockSection: buildKnockSection(ext.engineVVTAndKnock.knock, snapshot: snapshot),
            roughnessSection: buildRoughnessSection(ext.engineCylinderRoughness.roughness, snapshot: snapshot),
            misfireSection: buildMisfireSection(ext.engineCylinderRoughness.misfire, snapshot: snapshot),
            fuelTorqueSection: buildFuelTorqueSection(ext.engineFuelTorque, snapshot: snapshot),
            dynamicMetricsSection: buildDynamicMetricsSection(ext, snapshot: snapshot),
            excludedUnverifiedOrLocalCount: ext.engineVVTAndKnock.excludedUnverifiedOrLocalCount
                + ext.engineCylinderRoughness.excludedUnverifiedOrLocalCount + ext.engineFuelTorque.excludedUnverifiedOrLocalCount)
    }

    /// VVT 全 4 チャネルセクションを構築します。
    ///
    /// 責務: バンク 1/2・吸排気チャネルを定義順で構築し、実角・目標角・偏差と `ⓘ` 根拠を保持します。
    private static func buildVVTSection(_ result: EngineVVTAndKnockDiagnosticsPolicy.Result, snapshot: AnalysisWorkspaceSnapshot) -> VVTSection {
        let defs = snapshot.resolvedDefinitions
        let rows = result.allChannels.map { obs -> VVTChannelRow in
            let meta = vvtMeta(for: obs.channel)
            let isVisible = obs.isObserved || snapshot.supportsCanonicalMetric(meta.actualKey)
                || (meta.targetKey.map { snapshot.supportsCanonicalMetric($0) } ?? false)
            let dev = obs.deviation
            return VVTChannelRow(
                id: obs.channel.rawValue, channel: obs.channel, titleKey: meta.titleKey, isVisible: isVisible,
                hasData: obs.isObserved, statusKey: obs.isObserved ? nil : insufficientKey,
                actualStats: obs.actual.map { statsFromVVT($0, defs: defs) } ?? .empty,
                targetStats: obs.target.map { statsFromVVT($0, defs: defs) } ?? .empty, hasDeviation: dev != nil,
                deviationMeanAbsText: unitOrDash(dev?.meanAbsoluteDeviationDegrees, unit: "°"),
                deviationP95AbsText: unitOrDash(dev?.p95AbsoluteDeviationDegrees, unit: "°"),
                deviationMaxAbsText: unitOrDash(dev?.maximumAbsoluteDeviationDegrees, unit: "°"),
                deviationSignedMeanText: dev.flatMap { AnalysisMetricFormatter.signedUnitText($0.meanSignedDeviationDegrees, unit: "°") } ?? "--",
                joinToleranceText: dev.map { "±\(AnalysisMetricFormatter.fixedDecimal($0.joinToleranceSeconds, fractionDigits: 2)) s" },
                pairedSampleCount: dev?.pairedSampleCount ?? 0,
                deviationSamplingNote: dev?.evidence.limitations.first { $0.contains("サンプリング間隔") },
                deviationInspector: dev.map { .build(from: $0.evidence, definitions: defs) })
        }
        return VVTSection(isVisible: rows.contains(where: \.isVisible), hasData: rows.contains(where: \.hasData),
                          titleKey: vvtKnockTitleKey, channels: rows)
    }

    /// ノック補正・遅角セクションを構築します。
    ///
    /// 責務: `knock_correction`・`knock_retard` の Capability と観測値を整形します。
    private static func buildKnockSection(
        _ knock: EngineVVTAndKnockDiagnosticsPolicy.KnockDiagnosticsObservation, snapshot: AnalysisWorkspaceSnapshot
    ) -> KnockSection {
        let corr = buildKnockItem(knock.correction, key: .knockCorrection, titleKey: "analysis.engine.knock.correction.title", snapshot: snapshot)
        let ret = buildKnockItem(knock.retard, key: .knockRetard, titleKey: "analysis.engine.knock.retard.title", snapshot: snapshot)
        return KnockSection(isVisible: corr.isVisible || ret.isVisible, hasData: corr.hasData || ret.hasData,
                            hasAnyKnockEvent: knock.hasAnyKnockEvent, titleKey: vvtKnockTitleKey, correction: corr, retard: ret)
    }

    /// ノック関連 1 指標の表示項目を構築します。
    ///
    /// 責務: 未観測・Capability 不在時は `isVisible == false`、数値欠落は `"--"` とします。
    private static func buildKnockItem(
        _ obs: EngineVVTAndKnockDiagnosticsPolicy.KnockMetricObservation?,
        key: CanonicalMetricKey, titleKey: String, snapshot: AnalysisWorkspaceSnapshot
    ) -> KnockMetricItem {
        KnockMetricItem(
            id: key.rawValue, canonicalMetricKey: key, titleKey: titleKey, isVisible: obs != nil || snapshot.supportsCanonicalMetric(key),
            hasData: obs != nil, statusKey: obs != nil ? nil : insufficientKey, hasObservedEvent: obs?.hasObservedEvent ?? false,
            nonZeroSampleCount: obs?.nonZeroSampleCount ?? 0, nonZeroSampleCountText: obs.map { "\($0.nonZeroSampleCount)" } ?? "--",
            stats: obs.map { statsFromVVT($0.summary, defs: snapshot.resolvedDefinitions) } ?? .empty)
    }

    /// 気筒別ラフネスセクションを構築します。
    ///
    /// 責務: 各気筒 1〜4 の表示行と 2 気筒以上観測時の気筒間ばらつきレンジを整形します。
    private static func buildRoughnessSection(
        _ summary: EngineCylinderRoughnessDiagnosticsPolicy.RoughnessSummary, snapshot: AnalysisWorkspaceSnapshot
    ) -> CylinderRoughnessSection {
        let rows = EngineCylinderRoughnessDiagnosticsPolicy.CylinderNumber.allCases.map { cyl in
            let obs = summary.observation(for: cyl)
            let stats = obs.map {
                makeStats(values: ($0.minimum, $0.median, $0.p95, $0.maximum, $0.latestValue), unit: $0.unit, digits: 2,
                          count: $0.sampleCount, gap: $0.medianGapSeconds, revision: $0.definitionRevision,
                          origin: $0.originKind, evidence: $0.evidence, defs: snapshot.resolvedDefinitions)
            } ?? .empty
            return CylinderRoughnessRow(
                id: cyl.rawValue, cylinder: cyl, titleKey: "analysis.engine.roughness.cyl\(cyl.rawValue).title",
                isVisible: obs != nil || snapshot.supportsCanonicalMetric(roughnessKeys[cyl] ?? .cylinderRoughnessCyl1),
                hasData: obs != nil, statusKey: obs != nil ? nil : insufficientKey,
                isPeakCylinder: summary.peakCylinder == cyl, stats: stats)
        }
        let unit = summary.cylinders.first?.unit ?? CanonicalMetricUnit.count
        return CylinderRoughnessSection(
            isVisible: rows.contains(where: \.isVisible), hasData: rows.contains(where: \.hasData), titleKey: "analysis.engine.roughness.summary.title",
            cylinders: rows, peakCylinderNumber: summary.peakCylinder?.rawValue, peakValueText: unitOrDash(summary.peakValue, unit: unit, digits: 2),
            interCylinderMedianRangeText: unitOrDash(summary.interCylinderMedianRange, unit: unit, digits: 2),
            interCylinderMaximumRangeText: unitOrDash(summary.interCylinderMaximumRange, unit: unit, digits: 2),
            interCylinderLatestRangeText: unitOrDash(summary.interCylinderLatestRange, unit: unit, digits: 2),
            summaryInspector: summary.evidence.map { .build(from: $0, definitions: snapshot.resolvedDefinitions) })
    }

    /// 気筒別失火カウンタセクションを構築します。
    ///
    /// 責務: 気筒 1〜4 のカウンタ統計（未算出の median/p95 は `"--"`）・増分合計・発生気筒一覧を整形します。
    private static func buildMisfireSection(
        _ summary: EngineCylinderRoughnessDiagnosticsPolicy.MisfireSummary, snapshot: AnalysisWorkspaceSnapshot
    ) -> MisfireSection {
        let rows = EngineCylinderRoughnessDiagnosticsPolicy.CylinderNumber.allCases.map { cyl -> CylinderMisfireRow in
            let obs = summary.observation(for: cyl)
            let stats = obs.map {
                makeStats(values: ($0.minimumValue, nil, nil, $0.maximumValue, $0.latestValue), unit: $0.unit, digits: 0,
                          count: $0.sampleCount, gap: $0.medianGapSeconds, revision: $0.definitionRevision,
                          origin: $0.originKind, evidence: $0.evidence, defs: snapshot.resolvedDefinitions)
            } ?? .empty
            return CylinderMisfireRow(
                id: cyl.rawValue, cylinder: cyl, titleKey: "analysis.engine.misfire.cyl\(cyl.rawValue).title",
                isVisible: obs != nil || snapshot.supportsCanonicalMetric(misfireKeys[cyl] ?? .misfireCountCyl1),
                hasData: obs != nil, statusKey: obs != nil ? nil : insufficientKey, hasMisfireOccurrence: obs?.hasMisfireOccurrence ?? false,
                sessionIncrementText: unitOrDash(obs?.sessionIncrement, unit: obs?.unit ?? CanonicalMetricUnit.count, digits: 0),
                initialValueText: unitOrDash(obs?.initialValue, unit: obs?.unit ?? CanonicalMetricUnit.count, digits: 0), stats: stats)
        }
        let unit = summary.cylinders.first?.unit ?? CanonicalMetricUnit.count
        return MisfireSection(
            isVisible: rows.contains(where: \.isVisible), hasData: rows.contains(where: \.hasData), titleKey: "analysis.engine.misfire.summary.title",
            cylinders: rows, totalSessionIncrementText: unitOrDash(summary.totalSessionIncrement, unit: unit, digits: 0),
            occurredCylinderNumbers: summary.occurredCylinders.map(\.rawValue), incrementedCylinderNumbers: summary.incrementedCylinders.map(\.rawValue),
            summaryInspector: summary.evidence.map { .build(from: $0, definitions: snapshot.resolvedDefinitions) })
    }

    /// 燃圧・トルク・燃料消費率・EGR セクションを構築します。
    ///
    /// 責務: 7 指標の Capability 駆動表示判定と統計値整形を行います。
    private static func buildFuelTorqueSection(_ result: EngineFuelTorqueDiagnosticsPolicy.Result, snapshot: AnalysisWorkspaceSnapshot) -> FuelTorqueSection {
        let items = fuelTorqueSpecs.map { spec -> FuelTorqueMetricItem in
            let obs = result.observation(for: spec.kind)
            let supports = snapshot.supportsCanonicalMetric(spec.key) || snapshot.supportsPID(service: 0x01, pid: spec.standardPID)
            let stats = obs.map {
                makeStats(values: ($0.minValue, $0.medianValue, $0.p95Value, $0.maxValue, $0.latestValue), unit: $0.unit, digits: spec.digits,
                          count: $0.sampleCount, gap: $0.medianGapSeconds, revision: $0.definitionRevision,
                          origin: $0.originKind, evidence: $0.evidence, defs: snapshot.resolvedDefinitions)
            } ?? .empty
            return FuelTorqueMetricItem(
                id: spec.kind.rawValue, kind: spec.kind, canonicalMetricKey: spec.key, titleKey: spec.titleKey,
                unit: obs?.unit ?? CanonicalMetricCatalog.descriptor(for: spec.key).expectedUnit,
                isVisible: obs != nil || supports, hasData: obs != nil, statusKey: obs != nil ? nil : insufficientKey, stats: stats)
        }
        return FuelTorqueSection(isVisible: items.contains(where: \.isVisible), hasData: items.contains(where: \.hasData),
                                 titleKey: "analysis.phase4.engine.fuel_torque.section.title", metrics: items)
    }

    /// エンジン系統の Tier 2 汎用動的指標セクションを構築します。
    ///
    /// 責務: Tier 1 拡張（ノック含む）で消費済みの指標と `.experimental`/`.localCustom` を二重除外し残余指標のみを返します。
    private static func buildDynamicMetricsSection(
        _ ext: AnalysisWorkspaceExtendedSnapshot, snapshot: AnalysisWorkspaceSnapshot
    ) -> DynamicMetricsSection {
        let summary = ext.dynamicSummary(for: .engine)
        let vvtReqs = ext.engineVVTAndKnock.allChannels.flatMap {
            ($0.actual?.evidence.usedPIDs.map(\.request) ?? []) + ($0.target?.evidence.usedPIDs.map(\.request) ?? [])
        }
        let knockReqs = [ext.engineVVTAndKnock.knock.correction, ext.engineVVTAndKnock.knock.retard]
            .compactMap { $0 }.flatMap { $0.summary.evidence.usedPIDs.map(\.request) }
        let consumedRequests = Set(
            fuelTorqueSpecs.map { OBDPIDRequest(service: 0x01, pid: $0.standardPID) } + vvtReqs + knockReqs
                + ext.engineCylinderRoughness.roughness.cylinders.flatMap { $0.evidence.usedPIDs.map(\.request) }
                + ext.engineCylinderRoughness.misfire.cylinders.flatMap { $0.evidence.usedPIDs.map(\.request) }
                + ext.engineFuelTorque.allObservedMetrics.flatMap { $0.evidence.usedPIDs.map(\.request) })
        let items = summary.items.compactMap { item -> DynamicMetricItem? in
            if let key = item.canonicalMetricKey, tier1ExtendedKeys.contains(key) { return nil }
            if consumedRequests.contains(item.request) || item.originKind == .localCustom { return nil }
            if let def = snapshot.resolvedDefinitions[item.request],
               def.isDeprecated || def.verificationStatus == .experimental || def.originKind == .localCustom { return nil }
            let stats = makeStats(values: (item.minValue, item.medianValue, item.p95Value, item.maxValue, item.latestValue), unit: item.unit, digits: 2,
                                  count: item.sampleCount, gap: item.medianGapSeconds, revision: item.definitionRevision, origin: item.originKind,
                                  evidence: item.evidence, defs: snapshot.resolvedDefinitions)
            return DynamicMetricItem(id: item.id, formattedCode: item.request.formattedCode, canonicalMetricKey: item.canonicalMetricKey?.rawValue,
                                     titleKey: item.displayName, unit: item.unit, stats: stats)
        }
        return DynamicMetricsSection(
            isVisible: !items.isEmpty, titleKey: "analysis.phase4.dynamic_section.title", items: items,
            excludedExperimentalOrLocalCount: summary.excludedExperimentalOrLocalCount, excludedUnclassifiedCount: summary.excludedUnclassifiedCount)
    }

    /// 共通統計・定義メタデータ・`ⓘ` 根拠スナップショットを生成します。
    ///
    /// 責務: ロバスト統計フォーマットと定義リビジョン（定義フォールバック含む）・由来・補間限界注記を一元化します。
    private static func makeStats(
        values: (min: Double?, median: Double?, p95: Double?, max: Double?, latest: Double?),
        unit: String, digits: Int, count: Int, gap: TimeInterval?, revision: Int?,
        origin: OBDPIDOriginKind, evidence: CalculationEvidenceDescriptor, defs: [OBDPIDRequest: OBDPIDDefinition]
    ) -> MetricStats {
        let insp = AnalysisCalculationInspectorPresentation.build(from: evidence, definitions: defs)
        let originKey: String? = origin == .officialAdmin ? "analysis.inspector.origin.official_admin"
            : (origin == .communityApproved ? "analysis.inspector.origin.community_approved" : nil)
        let revText = revision.map { "rev.\($0)" } ?? insp.pidItems.compactMap(\.revisionText).first
        return MetricStats(
            minText: unitOrDash(values.min, unit: unit, digits: digits), medianText: unitOrDash(values.median, unit: unit, digits: digits),
            p95Text: unitOrDash(values.p95, unit: unit, digits: digits), maxText: unitOrDash(values.max, unit: unit, digits: digits),
            latestText: unitOrDash(values.latest, unit: unit, digits: digits), sampleCount: count, sampleCountText: count > 0 ? "n = \(count)" : "--",
            medianGapText: gap.map { "\(AnalysisMetricFormatter.fixedDecimal($0, fractionDigits: 1)) s" },
            definitionRevisionText: revText, originKindKey: originKey,
            samplingNote: evidence.limitations.first { $0.contains("サンプリング間隔") }, inspector: insp)
    }

    /// VVT・ノック共通の `MetricSummary` から `MetricStats` を構築します。
    ///
    /// 責務: `EngineVVTAndKnockDiagnosticsPolicy.MetricSummary` を `makeStats` へ変換します。
    private static func statsFromVVT(_ s: EngineVVTAndKnockDiagnosticsPolicy.MetricSummary, defs: [OBDPIDRequest: OBDPIDDefinition]) -> MetricStats {
        makeStats(values: (s.minimum, s.median, s.p95, s.maximum, s.latestValue), unit: s.unit, digits: 1,
                  count: s.sampleCount, gap: s.medianGapSeconds, revision: s.definitionRevision, origin: s.originKind, evidence: s.evidence, defs: defs)
    }

    /// VVT チャネル種別に対応する共通指標キーとタイトルキーを返します。
    ///
    /// 責務: チャネルごとの実角・目標角キーおよび表示タイトルキーを解決します。
    private static func vvtMeta(
        for channel: EngineVVTAndKnockDiagnosticsPolicy.ChannelKind
    ) -> (actualKey: CanonicalMetricKey, targetKey: CanonicalMetricKey?, titleKey: String) {
        switch channel {
        case .intakeBank1: (.vvtIntakeAngleBank1, .vvtIntakeTargetBank1, "analysis.engine.vvt.intake_bank1.title")
        case .exhaustBank1: (.vvtExhaustAngleBank1, .vvtExhaustTargetBank1, "analysis.engine.vvt.exhaust_bank1.title")
        case .intakeBank2: (.vvtIntakeAngleBank2, nil, "analysis.engine.vvt.intake_bank2.title")
        case .exhaustBank2: (.vvtExhaustAngleBank2, nil, "analysis.engine.vvt.exhaust_bank2.title")
        }
    }

    /// 数値へ単位を付与し、欠落時は `"--"` を返します。
    ///
    /// 責務: `AnalysisMetricFormatter.unitTextOrDash` の呼び出しを簡潔化します。
    private static func unitOrDash(_ value: Double?, unit: String, digits: Int = 1) -> String {
        AnalysisMetricFormatter.unitTextOrDash(value, unit: unit, fractionDigits: digits)
    }
}
