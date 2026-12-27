import Foundation
import ZD8Domain

/// 第 2 層「駆動・ミッション解析（#15）」の Tier 1 拡張診断および Tier 2 動的指標の純粋プレゼンテーションモデルです。
nonisolated struct DrivetrainExtendedAnalysisPresentation: Equatable, Sendable {
    /// トルコン速度比・スリップ回転差結合解析のカード表示モデルです。
    nonisolated struct TorqueConverterSection: Equatable, Sendable {
        /// `turbine_speed` の Capability または観測データに基づく表示可否です。
        let isVisible: Bool
        /// 疎側観測有無・結合成立有無・状態バッジキー（観測完了時は `nil`）・見出しキーです。
        let hasSparseData: Bool
        let hasJoinedData: Bool
        let statusKey: String?
        let titleKey: String
        /// 疎側件数・結合ペア件数・`"n = X"`・許容窓表記です。
        let sparseSampleCount: Int
        let joinedPairCount: Int
        let sampleCountText: String
        let toleranceText: String
        /// 速度比の最小・中央値・p95・最大・最新値表記です。
        let speedRatioMinText: String
        let speedRatioMedianText: String
        let speedRatioP95Text: String
        let speedRatioMaxText: String
        let speedRatioLatestText: String
        /// スリップ回転差の最小・中央値・p95・最大・最新値表記です。
        let slipMinText: String
        let slipMedianText: String
        let slipP95Text: String
        let slipMaxText: String
        let slipLatestText: String
        /// 定義リビジョン・由来キー・補間限界注記・`ⓘ` インスペクターです。
        let definitionRevisionText: String?
        let originKindKey: String?
        let samplingNote: String?
        let inspector: AnalysisCalculationInspectorPresentation?
    }

    /// 離散状態値 1 件分の分布表示行です。
    nonisolated struct DiscreteStateRow: Equatable, Identifiable, Sendable {
        /// 一意識別子・状態ラベル・件数・占有比率・百分率表記です。
        let id: String
        let stateLabel: String
        let sampleCount: Int
        let ratio: Double
        let ratioPercentText: String
    }

    /// ギア段・シフト位置・クラッチ・ロックアップ等の離散状態拡張指標カードです。
    nonisolated struct DiscreteMetricCard: Equatable, Identifiable, Sendable {
        /// 共通指標キー識別子・共通指標キー・見出しキー・PID固有名キー・OBD要求コード・単位です。
        let id: String
        let canonicalMetricKey: CanonicalMetricKey
        let titleKey: String
        let pidLabelKey: String?
        let formattedCode: String?
        let unit: String
        /// 表示可否・データ有無・観測状態バッジキー（観測済み時は `nil`）です。
        let isVisible: Bool
        let hasData: Bool
        let statusKey: String?
        /// 最新・中央値・最小・最大状態表記および状態別サンプル分布一覧です。
        let latestStateText: String
        let medianText: String
        let minText: String
        let maxText: String
        let stateCounts: [DiscreteStateRow]
        /// 0/1 ON 集計保持有無・ON 件数・立ち上がり回数・ON 比率表記です。
        let hasBinaryOnSummary: Bool
        let onSampleCountText: String
        let onTransitionCountText: String
        let onRatioPercentText: String
        /// サンプル件数・`"n = X"`・定義リビジョン・由来キー・補間限界注記・`ⓘ` 根拠です。
        let sampleCount: Int
        let sampleCountText: String
        let definitionRevisionText: String?
        let originKindKey: String?
        let samplingNote: String?
        let inspector: AnalysisCalculationInspectorPresentation?
    }

    /// ライン圧等の連続値駆動拡張指標カードです。
    nonisolated struct ContinuousMetricCard: Equatable, Identifiable, Sendable {
        /// 共通指標キー識別子・共通指標キー・見出しキー・PID固有名キー・OBD要求コード・単位です。
        let id: String
        let canonicalMetricKey: CanonicalMetricKey
        let titleKey: String
        let pidLabelKey: String?
        let formattedCode: String?
        let unit: String
        /// 表示可否・データ有無・観測状態バッジキー（観測済み時は `nil`）です。
        let isVisible: Bool
        let hasData: Bool
        let statusKey: String?
        /// 最小・中央値・p95・最大・最新値表記です。
        let minText: String
        let medianText: String
        let p95Text: String
        let maxText: String
        let latestText: String
        /// サンプル件数・`"n = X"`・定義リビジョン・由来キー・補間限界注記・`ⓘ` 根拠です。
        let sampleCount: Int
        let sampleCountText: String
        let definitionRevisionText: String?
        let originKindKey: String?
        let samplingNote: String?
        let inspector: AnalysisCalculationInspectorPresentation?
    }

    /// 駆動・ミッション系統の Tier 2 汎用動的指標 1 件分の表示項目です。
    nonisolated struct DynamicMetricItem: Equatable, Identifiable, Sendable {
        /// 一意識別子・16 進コード・共通指標キー・見出しキー・単位です。
        let id: String
        let formattedCode: String
        let canonicalMetricKey: String?
        let titleKey: String
        let unit: String
        /// サンプル件数・`"n = X"`・最小/中央/p95/最大/最新表記です。
        let sampleCount: Int
        let sampleCountText: String
        let minText: String
        let medianText: String
        let p95Text: String
        let maxText: String
        let latestText: String
        /// 実測中央間隔・定義リビジョン・由来キー・補間限界注記・`ⓘ` 根拠です。
        let medianGapText: String?
        let definitionRevisionText: String?
        let originKindKey: String?
        let samplingNote: String?
        let inspector: AnalysisCalculationInspectorPresentation
    }

    /// 駆動・ミッション系統の Tier 2 汎用動的指標セクションです。
    nonisolated struct DynamicMetricsSection: Equatable, Sendable {
        /// 残余 Tier 2 指標が 1 件以上存在する場合のみ `true` です。
        let isVisible: Bool
        /// セクション見出しのローカライズキーです。
        let titleKey: String
        /// Tier 1 消費済み・未検証・独自定義を除外した残余指標一覧です。
        let items: [DynamicMetricItem]
        /// 未校正・独自定義および未分類による除外件数です。
        let excludedExperimentalOrLocalCount: Int
        let excludedUnclassifiedCount: Int
    }

    private static let insufficientStatusKey = "analysis.phase4.badge.unobserved"
    private static let unjoinedStatusKey = "analysis.drivetrain.extended.status.unjoined"
    private static let torqueConverterTitleKey = "analysis.phase4.drivetrain.torque_converter.title"
    private static let linePressureTitleKey = "analysis.phase4.drivetrain.line_pressure.title"

    /// 拡張セクション・離散状態見出しキー、トルコン・離散4指標・ライン圧・Tier 2 動的指標です。
    let sectionTitleKey: String
    let discreteStatesTitleKey: String
    let torqueConverterSection: TorqueConverterSection
    /// ギアポジション観察カードです。
    let gearPositionSection: DiscreteMetricCard
    /// シフトレバー位置観察カードです。
    let shiftPositionSection: DiscreteMetricCard
    /// クラッチスイッチ観察カードです。
    let clutchSwitchSection: DiscreteMetricCard
    /// ロックアップクラッチ状態観察カードです。
    let lockupClutchSection: DiscreteMetricCard
    /// トランスミッションライン圧観察カードです。
    let linePressureSection: ContinuousMetricCard
    /// Tier 2 汎用動的指標セクションです。
    let dynamicMetricsSection: DynamicMetricsSection

    /// 全 4 種類の離散状態カードを定義順で返します。
    var discreteMetrics: [DiscreteMetricCard] {
        [gearPositionSection, shiftPositionSection, clutchSwitchSection, lockupClutchSection]
    }

    /// 表示対象（`isVisible == true`）の離散状態カードのみを返します。
    var visibleDiscreteMetrics: [DiscreteMetricCard] {
        discreteMetrics.filter(\.isVisible)
    }

    /// Tier 1 拡張または Tier 2 動的指標のいずれかが表示可能かを示します。
    var hasAnyVisibleSection: Bool {
        torqueConverterSection.isVisible || !visibleDiscreteMetrics.isEmpty
            || linePressureSection.isVisible || dynamicMetricsSection.isVisible
    }

    /// 安全表現検証（`SessionAnalysisSafetyValidator`）対象となるインスペクター本文を収集します。
    ///
    /// 責務: 表示可能なトルコン・離散指標・ライン圧・Tier 2 インスペクターの全テキストを集約します。
    func collectValidationTexts() -> [String] {
        var inspectors: [AnalysisCalculationInspectorPresentation] = []
        if let tcInsp = torqueConverterSection.inspector { inspectors.append(tcInsp) }
        inspectors.append(contentsOf: visibleDiscreteMetrics.compactMap(\.inspector))
        if let lpInsp = linePressureSection.inspector { inspectors.append(lpInsp) }
        inspectors.append(contentsOf: dynamicMetricsSection.items.map(\.inspector))
        return inspectors.flatMap { $0.collectValidationTexts() }
    }

    /// `AnalysisWorkspaceSnapshot` から駆動・ミッション拡張診断プレゼンテーションを構築します。
    ///
    /// 責務: トルコン結合・離散 4 指標・ライン圧・Tier 2 動的指標の Capability 駆動表示と `ⓘ` 根拠を構築します。
    static func build(from snapshot: AnalysisWorkspaceSnapshot) -> DrivetrainExtendedAnalysisPresentation {
        let dt = snapshot.extendedDiagnostics.drivetrainExtended
        return DrivetrainExtendedAnalysisPresentation(
            sectionTitleKey: "analysis.phase4.drivetrain.extended.section.title",
            discreteStatesTitleKey: "analysis.phase4.drivetrain.discrete_states.title",
            torqueConverterSection: buildTorqueConverterSection(dt.torqueConverter, snapshot: snapshot),
            gearPositionSection: buildDiscreteCard(
                dt.gearPosition, key: .gearPosition,
                defaultTitleKey: "analysis.phase4.drivetrain.gear_position.title", snapshot: snapshot
            ),
            shiftPositionSection: buildDiscreteCard(
                dt.shiftPosition, key: .shiftPosition,
                defaultTitleKey: "analysis.phase4.drivetrain.shift_position.title", snapshot: snapshot
            ),
            clutchSwitchSection: buildDiscreteCard(
                dt.clutchSwitch, key: .clutchSwitch,
                defaultTitleKey: "analysis.phase4.drivetrain.clutch_switch.title", snapshot: snapshot
            ),
            lockupClutchSection: buildDiscreteCard(
                dt.lockupClutchState, key: .lockupClutchState,
                defaultTitleKey: "analysis.phase4.drivetrain.lockup_clutch_state.title", snapshot: snapshot
            ),
            linePressureSection: buildLinePressureCard(dt.linePressure, snapshot: snapshot),
            dynamicMetricsSection: buildDynamicMetricsSection(snapshot.extendedDiagnostics, snapshot: snapshot)
        )
    }

    /// トルコン速度比・スリップ回転差セクションを構築します。
    ///
    /// 責務: 疎側未観測かつ Capability 不在時は非表示、未結合時や 0 除算回避時の欠落値は `"--"` とします。
    private static func buildTorqueConverterSection(
        _ tc: DrivetrainExtendedDiagnosticsResult.TorqueConverterAnalysis?,
        snapshot: AnalysisWorkspaceSnapshot
    ) -> TorqueConverterSection {
        let isVisible = (tc != nil && !(tc?.isEmpty ?? true)) || snapshot.supportsCanonicalMetric(.turbineSpeed)
        guard let tc, !tc.isEmpty else {
            return TorqueConverterSection(
                isVisible: isVisible, hasSparseData: false, hasJoinedData: false,
                statusKey: insufficientStatusKey, titleKey: torqueConverterTitleKey,
                sparseSampleCount: 0, joinedPairCount: 0, sampleCountText: "--", toleranceText: "--",
                speedRatioMinText: "--", speedRatioMedianText: "--", speedRatioP95Text: "--",
                speedRatioMaxText: "--", speedRatioLatestText: "--",
                slipMinText: "--", slipMedianText: "--", slipP95Text: "--", slipMaxText: "--", slipLatestText: "--",
                definitionRevisionText: nil, originKindKey: nil, samplingNote: nil, inspector: nil
            )
        }
        let insp = AnalysisCalculationInspectorPresentation.build(from: tc.evidence, definitions: snapshot.resolvedDefinitions)
        let ratio = tc.speedRatioStatistics
        let slip = tc.slipRPMStatistics
        let hasJoined = tc.joinedPairCount > 0
        return TorqueConverterSection(
            isVisible: true, hasSparseData: tc.sparseSampleCount > 0, hasJoinedData: hasJoined,
            statusKey: hasJoined ? nil : unjoinedStatusKey,
            titleKey: torqueConverterTitleKey,
            sparseSampleCount: tc.sparseSampleCount, joinedPairCount: tc.joinedPairCount,
            sampleCountText: hasJoined ? "n = \(tc.joinedPairCount)" : "--",
            toleranceText: "±\(AnalysisMetricFormatter.fixedDecimal(tc.toleranceSeconds, fractionDigits: 2)) s",
            speedRatioMinText: ratio.map { AnalysisMetricFormatter.fixedDecimal($0.minimum, fractionDigits: 3) } ?? "--",
            speedRatioMedianText: ratio.map { AnalysisMetricFormatter.fixedDecimal($0.median, fractionDigits: 3) } ?? "--",
            speedRatioP95Text: ratio.map { AnalysisMetricFormatter.fixedDecimal($0.p95, fractionDigits: 3) } ?? "--",
            speedRatioMaxText: ratio.map { AnalysisMetricFormatter.fixedDecimal($0.maximum, fractionDigits: 3) } ?? "--",
            speedRatioLatestText: ratio?.latestValue.map { AnalysisMetricFormatter.fixedDecimal($0, fractionDigits: 3) } ?? "--",
            slipMinText: AnalysisMetricFormatter.unitTextOrDash(slip?.minimum, unit: "rpm", fractionDigits: 0),
            slipMedianText: AnalysisMetricFormatter.unitTextOrDash(slip?.median, unit: "rpm", fractionDigits: 0),
            slipP95Text: AnalysisMetricFormatter.unitTextOrDash(slip?.p95, unit: "rpm", fractionDigits: 0),
            slipMaxText: AnalysisMetricFormatter.unitTextOrDash(slip?.maximum, unit: "rpm", fractionDigits: 0),
            slipLatestText: AnalysisMetricFormatter.unitTextOrDash(slip?.latestValue, unit: "rpm", fractionDigits: 0),
            definitionRevisionText: insp.pidItems.compactMap(\.revisionText).first,
            originKindKey: insp.pidItems.compactMap(\.originKindKey).first,
            samplingNote: extractSamplingNote(from: tc.evidence), inspector: insp
        )
    }

    /// 離散状態拡張指標カードを構築します。
    ///
    /// 責務: 状態別サンプル分布・0/1 ON 集計・`ⓘ` 根拠を整形し、未観測値は `"--"` とします。
    private static func buildDiscreteCard(
        _ obs: DrivetrainExtendedDiagnosticsResult.DiscreteMetricObservation?,
        key: CanonicalMetricKey,
        defaultTitleKey: String,
        snapshot: AnalysisWorkspaceSnapshot
    ) -> DiscreteMetricCard {
        let isVisible = obs != nil || snapshot.supportsCanonicalMetric(key)
        let expectedUnit = CanonicalMetricCatalog.descriptor(for: key).expectedUnit
        guard let obs else {
            return DiscreteMetricCard(
                id: key.rawValue, canonicalMetricKey: key, titleKey: defaultTitleKey, pidLabelKey: nil,
                formattedCode: nil, unit: expectedUnit, isVisible: isVisible, hasData: false,
                statusKey: insufficientStatusKey, latestStateText: "--", medianText: "--",
                minText: "--", maxText: "--", stateCounts: [], hasBinaryOnSummary: false,
                onSampleCountText: "--", onTransitionCountText: "--", onRatioPercentText: "--",
                sampleCount: 0, sampleCountText: "--", definitionRevisionText: nil,
                originKindKey: nil, samplingNote: nil, inspector: nil
            )
        }
        let insp = AnalysisCalculationInspectorPresentation.build(from: obs.evidence, definitions: snapshot.resolvedDefinitions)
        let rows = obs.stateCounts.map {
            DiscreteStateRow(
                id: "\($0.stateValue):\($0.stateLabel)", stateLabel: $0.stateLabel,
                sampleCount: $0.sampleCount, ratio: $0.ratio,
                ratioPercentText: AnalysisMetricFormatter.percentText($0.ratio, fractionDigits: 1)
            )
        }
        let stats = obs.statistics
        return DiscreteMetricCard(
            id: key.rawValue, canonicalMetricKey: key, titleKey: defaultTitleKey, pidLabelKey: obs.displayName,
            formattedCode: obs.request.formattedCode, unit: obs.unit, isVisible: true, hasData: true,
            statusKey: nil, latestStateText: formatDiscreteValue(stats.latestValue),
            medianText: formatDiscreteValue(stats.median), minText: formatDiscreteValue(stats.minimum),
            maxText: formatDiscreteValue(stats.maximum), stateCounts: rows,
            hasBinaryOnSummary: obs.onSampleCount != nil,
            onSampleCountText: obs.onSampleCount.map(String.init) ?? "--",
            onTransitionCountText: obs.onTransitionCount.map(String.init) ?? "--",
            onRatioPercentText: AnalysisMetricFormatter.percentText(obs.onRatio, fractionDigits: 1),
            sampleCount: stats.sampleCount, sampleCountText: "n = \(stats.sampleCount)",
            definitionRevisionText: insp.pidItems.compactMap(\.revisionText).first,
            originKindKey: insp.pidItems.compactMap(\.originKindKey).first,
            samplingNote: extractSamplingNote(from: obs.evidence), inspector: insp
        )
    }

    /// 連続値拡張指標（ライン圧）カードを構築します。
    ///
    /// 責務: Capability 駆動表示・ロバスト統計整形・`ⓘ` 根拠を保持します。
    private static func buildLinePressureCard(
        _ obs: DrivetrainExtendedDiagnosticsResult.ContinuousMetricObservation?,
        snapshot: AnalysisWorkspaceSnapshot
    ) -> ContinuousMetricCard {
        let key: CanonicalMetricKey = .linePressure
        let isVisible = obs != nil || snapshot.supportsCanonicalMetric(key)
        let expectedUnit = CanonicalMetricCatalog.descriptor(for: key).expectedUnit
        guard let obs else {
            return ContinuousMetricCard(
                id: key.rawValue, canonicalMetricKey: key, titleKey: linePressureTitleKey, pidLabelKey: nil,
                formattedCode: nil, unit: expectedUnit, isVisible: isVisible, hasData: false,
                statusKey: insufficientStatusKey, minText: "--", medianText: "--",
                p95Text: "--", maxText: "--", latestText: "--", sampleCount: 0, sampleCountText: "--",
                definitionRevisionText: nil, originKindKey: nil, samplingNote: nil, inspector: nil
            )
        }
        let insp = AnalysisCalculationInspectorPresentation.build(from: obs.evidence, definitions: snapshot.resolvedDefinitions)
        let s = obs.statistics
        return ContinuousMetricCard(
            id: key.rawValue, canonicalMetricKey: key, titleKey: linePressureTitleKey, pidLabelKey: obs.displayName,
            formattedCode: obs.request.formattedCode, unit: obs.unit, isVisible: true, hasData: true,
            statusKey: nil,
            minText: AnalysisMetricFormatter.unitTextOrDash(s.minimum, unit: obs.unit, fractionDigits: 1),
            medianText: AnalysisMetricFormatter.unitTextOrDash(s.median, unit: obs.unit, fractionDigits: 1),
            p95Text: AnalysisMetricFormatter.unitTextOrDash(s.p95, unit: obs.unit, fractionDigits: 1),
            maxText: AnalysisMetricFormatter.unitTextOrDash(s.maximum, unit: obs.unit, fractionDigits: 1),
            latestText: AnalysisMetricFormatter.unitTextOrDash(s.latestValue, unit: obs.unit, fractionDigits: 1),
            sampleCount: s.sampleCount, sampleCountText: "n = \(s.sampleCount)",
            definitionRevisionText: insp.pidItems.compactMap(\.revisionText).first,
            originKindKey: insp.pidItems.compactMap(\.originKindKey).first,
            samplingNote: extractSamplingNote(from: obs.evidence), inspector: insp
        )
    }

    /// 駆動・ミッション系統の Tier 2 汎用動的指標セクションを構築します。
    ///
    /// 責務: Tier 1 拡張消費済みキー/PID と `.experimental`/`.localCustom` を二重除外し残余指標を整形します。
    private static func buildDynamicMetricsSection(
        _ ext: AnalysisWorkspaceExtendedSnapshot,
        snapshot: AnalysisWorkspaceSnapshot
    ) -> DynamicMetricsSection {
        let summary = ext.dynamicSummary(for: .drivetrain)
        let dt = ext.drivetrainExtended
        let consumedKeys: Set<CanonicalMetricKey> = [
            .turbineSpeed, .gearPosition, .shiftPosition, .clutchSwitch, .lockupClutchState, .linePressure
        ]
        var consumedRequests = Set<OBDPIDRequest>()
        if let turbineReq = dt.torqueConverter?.evidence.usedPIDs.first?.request {
            consumedRequests.insert(turbineReq)
        }
        let discreteList = [dt.gearPosition, dt.shiftPosition, dt.clutchSwitch, dt.lockupClutchState].compactMap { $0 }
        consumedRequests.formUnion(discreteList.map(\.request))
        if let lineReq = dt.linePressure?.request { consumedRequests.insert(lineReq) }
        let items = summary.items.compactMap { item -> DynamicMetricItem? in
            guard isEligibleDynamicItem(
                item, consumedKeys: consumedKeys, consumedRequests: consumedRequests,
                definitions: snapshot.resolvedDefinitions
            ) else { return nil }
            return makeDynamicItem(item, definitions: snapshot.resolvedDefinitions)
        }
        return DynamicMetricsSection(
            isVisible: !items.isEmpty, titleKey: "analysis.phase4.dynamic_section.title",
            items: items, excludedExperimentalOrLocalCount: summary.excludedExperimentalOrLocalCount,
            excludedUnclassifiedCount: summary.excludedUnclassifiedCount
        )
    }

    /// Tier 2 候補項目が Tier 1 消費済み・廃止・実験的・独自定義に該当しないか検証します。
    ///
    /// 責務: 消費済みキー/PID 要求と廃止/`.experimental`/`.localCustom` を除外します。
    private static func isEligibleDynamicItem(
        _ item: CategoryDynamicMetricItem,
        consumedKeys: Set<CanonicalMetricKey>,
        consumedRequests: Set<OBDPIDRequest>,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> Bool {
        if let key = item.canonicalMetricKey, consumedKeys.contains(key) { return false }
        if consumedRequests.contains(item.request) || item.originKind == .localCustom { return false }
        if let def = definitions[item.request],
           def.isDeprecated || def.verificationStatus == .experimental || def.originKind == .localCustom {
            return false
        }
        return true
    }

    /// `CategoryDynamicMetricItem` を Tier 2 表示項目へ変換します。
    ///
    /// 責務: 統計値・定義リビジョン（定義フォールバック含む）・由来・サンプリング注記・`ⓘ` 根拠を整形します。
    private static func makeDynamicItem(
        _ item: CategoryDynamicMetricItem,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> DynamicMetricItem {
        let insp = AnalysisCalculationInspectorPresentation.build(from: item.evidence, definitions: definitions)
        let revisionText = item.definitionRevision.map { "rev.\($0)" }
            ?? insp.pidItems.compactMap(\.revisionText).first
        return DynamicMetricItem(
            id: item.id, formattedCode: item.request.formattedCode,
            canonicalMetricKey: item.canonicalMetricKey?.rawValue,
            titleKey: item.displayName, unit: item.unit,
            sampleCount: item.sampleCount, sampleCountText: "n = \(item.sampleCount)",
            minText: AnalysisMetricFormatter.unitTextOrDash(item.minValue, unit: item.unit, fractionDigits: 2),
            medianText: AnalysisMetricFormatter.unitTextOrDash(item.medianValue, unit: item.unit, fractionDigits: 2),
            p95Text: AnalysisMetricFormatter.unitTextOrDash(item.p95Value, unit: item.unit, fractionDigits: 2),
            maxText: AnalysisMetricFormatter.unitTextOrDash(item.maxValue, unit: item.unit, fractionDigits: 2),
            latestText: AnalysisMetricFormatter.unitTextOrDash(item.latestValue, unit: item.unit, fractionDigits: 2),
            medianGapText: item.medianGapSeconds.map { "\(AnalysisMetricFormatter.fixedDecimal($0, fractionDigits: 1)) s" },
            definitionRevisionText: revisionText,
            originKindKey: originKey(for: item.originKind),
            samplingNote: extractSamplingNote(from: item.evidence), inspector: insp
        )
    }

    /// 離散状態数値を小数誤差を吸収した表示用文字列へ整形します。
    ///
    /// 責務: 整数近似値は整数表記、小数は 2 桁固定表記とし、`nil`・非有限値は `"--"` を返します。
    private static func formatDiscreteValue(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "--" }
        let rounded = value.rounded()
        if abs(value - rounded) < 1e-6, let intVal = Int(exactly: rounded == 0 ? 0.0 : rounded) {
            return String(intVal)
        }
        return AnalysisMetricFormatter.fixedDecimal(value, fractionDigits: 2)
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

    /// `CalculationEvidenceDescriptor` から実測サンプリング間隔に関する補間限界注記を抽出します。
    ///
    /// 責務: 限界事項一覧からサンプリング間隔注記のみを取り出します。
    private static func extractSamplingNote(from evidence: CalculationEvidenceDescriptor?) -> String? {
        evidence?.limitations.first { $0.contains("サンプリング間隔") }
    }
}
