import Foundation
import ZD8Domain

/// 電装・ヘルス系統（#17）の Tier 1 拡張診断結果を iOS / macOS 共通の表示用値へ変換する純粋プレゼンテーションモデルです。
nonisolated struct ElectricalExtendedAnalysisPresentation: Equatable, Sendable {
    /// バッテリー充放電電流・温度・SOC・オルタネーターデューティ向けの客観統計表示セクションです。
    nonisolated struct ScalarMetricSection: Equatable, Sendable {
        /// 有効データが存在しセクションを表示すべきかを示します（0 件時は `false`）。
        let isVisible: Bool
        /// セクション見出しのローカライズキーです。
        let titleKey: String
        /// 表示単位文字列です。
        let unit: String
        /// 有効サンプル件数です。
        let sampleCount: Int
        /// 等幅表示用のサンプル件数文字列です。
        let sampleCountText: String
        /// 最小値文字列です（欠測時は `"--"`）。
        let minText: String
        /// 中央値文字列です（欠測時は `"--"`）。
        let medianText: String
        /// 95 パーセンタイル値文字列です（欠測時は `"--"`）。
        let p95Text: String
        /// 最大値文字列です（欠測時は `"--"`）。
        let maxText: String
        /// 最新値文字列です（欠測時は `"--"`）。
        let latestText: String
        /// 実測有効サンプリング間隔の中央値（秒）です。
        let medianGapSeconds: TimeInterval?
        /// 実測中央間隔の整形文字列です（算出不能時は `"--"`）。
        let medianGapText: String
        /// 実測中央サンプリング間隔に基づく補間限界注記です。
        let samplingNote: String?
        /// 算出根拠 `ⓘ` インスペクターです（0 件時は `nil`）。
        let inspector: AnalysisCalculationInspectorPresentation?
    }

    /// オドメータの記録範囲推移・増分距離・中央間隔注記の表示セクションです。
    nonisolated struct OdometerSection: Equatable, Sendable {
        /// 有効オドメータデータが存在し表示すべきかを示します（0 件時は `false`）。
        let isVisible: Bool
        /// セクション見出しのローカライズキーです。
        let titleKey: String
        /// 距離単位文字列です（原則 `"km"`）。
        let unit: String
        /// 有効サンプル件数です。
        let sampleCount: Int
        /// 等幅表示用のサンプル件数文字列です。
        let sampleCountText: String
        /// 記録開始オドメータ値文字列です（欠測時は `"--"`）。
        let startKilometersText: String
        /// 記録終了オドメータ値文字列です（欠測時は `"--"`）。
        let endKilometersText: String
        /// 記録範囲内の増分距離文字列です（単調減少検知時または 2 件未満時は `"--"`）。
        let deltaKilometersText: String
        /// 時系列上で値が単調非減少であったかを示します。
        let isMonotonicNonDecreasing: Bool
        /// 単調減少検知または 2 件未満時の客観注記ローカライズキーです。
        let noticeKey: String?
        /// 実測有効サンプリング間隔の中央値（秒）です。
        let medianGapSeconds: TimeInterval?
        /// 実測中央間隔の整形文字列です（算出不能時は `"--"`）。
        let medianGapText: String
        /// 実測中央サンプリング間隔に基づく補間限界注記です。
        let samplingNote: String?
        /// 最初の観測時刻です。
        let firstObservedAt: Date?
        /// 最後の観測時刻です。
        let lastObservedAt: Date?
        /// 算出根拠 `ⓘ` インスペクターです（0 件時は `nil`）。
        let inspector: AnalysisCalculationInspectorPresentation?
    }

    /// 電装拡張診断セクション全体を表示すべきかを示します（全指標 0 件時は `false`）。
    let isVisible: Bool
    /// セクション全体見出しのローカライズキーです。
    let sectionTitleKey: String
    /// 有効観測が得られた拡張指標数（`0...5`）です。
    let observedMetricCount: Int
    /// バッテリー充放電電流セクションです。
    let batteryCurrentSection: ScalarMetricSection
    /// バッテリー温度セクションです。
    let batteryTemperatureSection: ScalarMetricSection
    /// バッテリー充電率（SOC）セクションです。
    let batterySOCSection: ScalarMetricSection
    /// オルタネーター制御デューティセクションです。
    let alternatorDutySection: ScalarMetricSection
    /// オドメータ推移・増分距離セクションです。
    let odometerSection: OdometerSection
    /// 未検証・`.localCustom`・廃止定義により除外されたサンプル件数です。
    let excludedUnverifiedOrLocalCustomCount: Int
    /// 非有限値・値域外・未デコードにより除外されたサンプル件数です。
    let excludedOutOfRangeOrNonFiniteCount: Int

    /// 電装拡張診断（Tier 1）で消費済みの共通指標キー集合です。
    private static let extendedTier1CanonicalKeys: Set<CanonicalMetricKey> = [
        .batteryCurrent,
        .batteryTemperature,
        .batterySOC,
        .alternatorDuty,
        .odometer
    ]

    /// 共通指標キー未設定時にも除外すべき既知の電装拡張オドメータ PID 要求集合です。
    private static let knownExtendedTier1Requests: Set<OBDPIDRequest> = [
        OBDPIDRequest(service: 0x01, pid: 0xA6),
        OBDPIDRequest(service: 0x22, pid: 0x10E5, header: 0x7A2)
    ]

    /// `AnalysisWorkspaceSnapshot` から電装・ヘルス Tier 1 拡張表示データを構築します。
    ///
    /// 責務: スナップショット内の電装拡張診断結果と解決済み PID 定義から安全な表示モデルを生成します。
    static func build(from snapshot: AnalysisWorkspaceSnapshot) -> ElectricalExtendedAnalysisPresentation {
        build(
            from: snapshot.extendedDiagnostics.electricalExtended,
            definitions: snapshot.resolvedDefinitions
        )
    }

    /// `ElectricalExtendedDiagnosticsResult` から電装・ヘルス Tier 1 拡張表示データを構築します。
    ///
    /// 責務: 0 件指標の非表示化、単調減少時のオドメータ増分 `"--"` 保持、安全表現（劣化・寿命・健康度・交換時期なし）を徹底します。
    static func build(
        from result: ElectricalExtendedDiagnosticsResult,
        definitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> ElectricalExtendedAnalysisPresentation {
        let batteryCurrent = buildScalarSection(
            result.batteryCurrent,
            titleKey: "analysis.electrical.extended.battery_current.title",
            fallbackUnit: CanonicalMetricUnit.amperes,
            isSigned: true,
            definitions: definitions
        )
        let batteryTemp = buildScalarSection(
            result.batteryTemperature,
            titleKey: "analysis.electrical.extended.battery_temperature.title",
            fallbackUnit: CanonicalMetricUnit.celsius,
            isSigned: false,
            definitions: definitions
        )
        let batterySOC = buildScalarSection(
            result.batterySOC,
            titleKey: "analysis.electrical.extended.battery_soc.title",
            fallbackUnit: CanonicalMetricUnit.percent,
            isSigned: false,
            definitions: definitions
        )
        let alternatorDuty = buildScalarSection(
            result.alternatorDuty,
            titleKey: "analysis.electrical.extended.alternator_duty.title",
            fallbackUnit: CanonicalMetricUnit.percent,
            isSigned: false,
            definitions: definitions
        )
        let odometer = buildOdometerSection(result.odometer, definitions: definitions)

        let visibleSections = [
            batteryCurrent.isVisible,
            batteryTemp.isVisible,
            batterySOC.isVisible,
            alternatorDuty.isVisible,
            odometer.isVisible
        ]
        let observedCount = visibleSections.filter { $0 }.count

        return ElectricalExtendedAnalysisPresentation(
            isVisible: observedCount > 0,
            sectionTitleKey: "analysis.phase4.electrical.extended.section.title",
            observedMetricCount: observedCount,
            batteryCurrentSection: batteryCurrent,
            batteryTemperatureSection: batteryTemp,
            batterySOCSection: batterySOC,
            alternatorDutySection: alternatorDuty,
            odometerSection: odometer,
            excludedUnverifiedOrLocalCustomCount: max(0, result.excludedUnverifiedOrLocalCustomCount),
            excludedOutOfRangeOrNonFiniteCount: max(0, result.excludedOutOfRangeOrNonFiniteCount)
        )
    }

    /// 電装・ヘルス系統（#17）の Tier 1 消費済み指標を除外した Tier 2 汎用動的指標表示モデルを構築します。
    ///
    /// 責務: レガシー Tier 1・Tier 1 電装拡張 5 指標・消費済み PID・`.experimental`/`.localCustom` を二重除外し残余指標のみを返します。
    static func buildDynamicMetricsPresentation(from snapshot: AnalysisWorkspaceSnapshot) -> AnalysisDynamicCategoryPresentation {
        let summary = snapshot.extendedDiagnostics.dynamicSummary(for: .electrical)
        let consumedKeys = CategoryDynamicMetricCatalogPolicy.tier1ConsumedCanonicalKeys(for: .electrical)
            .union(extendedTier1CanonicalKeys)
        let consumedRequests = collectConsumedRequests(from: snapshot, consumedKeys: consumedKeys)
        let filteredItems = summary.items.filter { item in
            isEligibleDynamicItem(item, consumedKeys: consumedKeys, consumedRequests: consumedRequests, definitions: snapshot.resolvedDefinitions)
        }
        let filteredSummary = CategoryDynamicMetricSummary(
            category: summary.category,
            items: filteredItems,
            excludedExperimentalOrLocalCount: summary.excludedExperimentalOrLocalCount,
            excludedUnclassifiedCount: summary.excludedUnclassifiedCount
        )
        return AnalysisDynamicCategoryPresentation.build(
            from: filteredSummary,
            definitions: snapshot.resolvedDefinitions
        )
    }

    /// Tier 1 電装解析（レガシー＋Phase 4 拡張 5 指標）で消費済みの OBD 要求集合を収集します。
    ///
    /// 責務: カタログ正本・拡張結果 `usedPIDs`・解決済み定義の共通キーおよび既知オドメータ PID を統合します。
    private static func collectConsumedRequests(
        from snapshot: AnalysisWorkspaceSnapshot,
        consumedKeys: Set<CanonicalMetricKey>
    ) -> Set<OBDPIDRequest> {
        var requests = CategoryDynamicMetricCatalogPolicy.tier1ConsumedRequests(for: .electrical)
            .union(knownExtendedTier1Requests)
        let electrical = snapshot.extendedDiagnostics.electricalExtended
        let scalarMetrics = [
            electrical.batteryCurrent, electrical.batteryTemperature,
            electrical.batterySOC, electrical.alternatorDuty
        ].compactMap { $0 }
        for metric in scalarMetrics {
            requests.formUnion(metric.usedPIDs.map(\.request))
        }
        if let odometer = electrical.odometer {
            requests.formUnion(odometer.usedPIDs.map(\.request))
        }
        for (request, definition) in snapshot.resolvedDefinitions {
            if let rawKey = definition.canonicalMetricKey,
               let key = CanonicalMetricKey(rawValue: rawKey),
               consumedKeys.contains(key) {
                requests.insert(request)
            }
        }
        return requests
    }

    /// Tier 2 動的指標項目が電装 Tier 1 と重複せず有効・検証済み定義に属するかを判定します。
    ///
    /// 責務: 消費済みキー・消費済み PID 要求・廃止定義・非 `.verified`・`.localCustom` の混入を遮断します。
    private static func isEligibleDynamicItem(
        _ item: CategoryDynamicMetricItem,
        consumedKeys: Set<CanonicalMetricKey>,
        consumedRequests: Set<OBDPIDRequest>,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> Bool {
        if let key = item.canonicalMetricKey, consumedKeys.contains(key) {
            return false
        }
        if consumedRequests.contains(item.request) || item.originKind == .localCustom {
            return false
        }
        if let definition = definitions[item.request],
           definition.isDeprecated
               || definition.verificationStatus != .verified
               || definition.originKind == .localCustom {
            return false
        }
        return true
    }

    /// 安全表現検証（`SessionAnalysisSafetyValidator`）対象となる注記・インスペクター文言を収集します。
    ///
    /// 責務: 全指標の補間限界注記および `ⓘ` 根拠文言に禁止表現が含まれないことを検証可能にします。
    func collectValidationTexts() -> [String] {
        var texts: [String] = []
        let sections = [
            batteryCurrentSection,
            batteryTemperatureSection,
            batterySOCSection,
            alternatorDutySection
        ]
        for section in sections {
            if let note = section.samplingNote {
                texts.append(note)
            }
            if let inspector = section.inspector {
                texts.append(contentsOf: inspector.collectValidationTexts())
            }
        }
        if let odometerNote = odometerSection.samplingNote {
            texts.append(odometerNote)
        }
        if let odometerInspector = odometerSection.inspector {
            texts.append(contentsOf: odometerInspector.collectValidationTexts())
        }
        return texts
    }

    /// スカラー電装拡張指標（充放電電流・温度・SOC・オルタネーターデューティ）の表示セクションを構築します。
    ///
    /// 責務: 0 件時は `isVisible == false`・全数値 `"--"` とし、観測時は最小・中央・p95・最大・最新・中央間隔・`ⓘ` を整形します。
    private static func buildScalarSection(
        _ summary: ElectricalExtendedDiagnosticsResult.MetricSummary?,
        titleKey: String,
        fallbackUnit: String,
        isSigned: Bool,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> ScalarMetricSection {
        guard let summary, summary.statistics.sampleCount > 0 else {
            return ScalarMetricSection(
                isVisible: false, titleKey: titleKey, unit: fallbackUnit,
                sampleCount: 0, sampleCountText: "0", minText: "--", medianText: "--",
                p95Text: "--", maxText: "--", latestText: "--",
                medianGapSeconds: nil, medianGapText: "--", samplingNote: nil, inspector: nil
            )
        }
        let stats = summary.statistics
        let unit = resolvedUnit(summary.unit, fallback: fallbackUnit)
        return ScalarMetricSection(
            isVisible: true,
            titleKey: titleKey,
            unit: unit,
            sampleCount: stats.sampleCount,
            sampleCountText: "\(stats.sampleCount)",
            minText: formatMetricValue(stats.minimum, unit: unit, isSigned: isSigned),
            medianText: formatMetricValue(stats.median, unit: unit, isSigned: isSigned),
            p95Text: formatMetricValue(stats.p95, unit: unit, isSigned: isSigned),
            maxText: formatMetricValue(stats.maximum, unit: unit, isSigned: isSigned),
            latestText: formatMetricValue(stats.latestValue, unit: unit, isSigned: isSigned),
            medianGapSeconds: summary.medianGapSeconds,
            medianGapText: formatMedianGap(summary.medianGapSeconds),
            samplingNote: summary.samplingNote,
            inspector: AnalysisCalculationInspectorPresentation.build(from: summary.evidence, definitions: definitions)
        )
    }

    /// オドメータ観察結果から表示セクションを構築します。
    ///
    /// 責務: 0 件時は `isVisible == false`、単調減少検知時または 2 件未満時は増分距離を `"--"` として中央間隔注記と根拠を保持します。
    private static func buildOdometerSection(
        _ observation: ElectricalExtendedDiagnosticsResult.OdometerObservation?,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> OdometerSection {
        let titleKey = "analysis.electrical.extended.odometer.title"
        guard let observation, observation.sampleCount > 0 else {
            return OdometerSection(
                isVisible: false, titleKey: titleKey, unit: CanonicalMetricUnit.kilometers,
                sampleCount: 0, sampleCountText: "0", startKilometersText: "--", endKilometersText: "--",
                deltaKilometersText: "--", isMonotonicNonDecreasing: true, noticeKey: nil,
                medianGapSeconds: nil, medianGapText: "--", samplingNote: nil,
                firstObservedAt: nil, lastObservedAt: nil, inspector: nil
            )
        }
        let unit = resolvedUnit(observation.unit, fallback: CanonicalMetricUnit.kilometers)
        let safeDelta: Double? = (observation.isMonotonicNonDecreasing && observation.sampleCount >= 2)
            ? observation.deltaKilometers
            : nil
        let noticeKey = resolveOdometerNoticeKey(
            isMonotonic: observation.isMonotonicNonDecreasing,
            sampleCount: observation.sampleCount
        )
        return OdometerSection(
            isVisible: true,
            titleKey: titleKey,
            unit: unit,
            sampleCount: observation.sampleCount,
            sampleCountText: "\(observation.sampleCount)",
            startKilometersText: AnalysisMetricFormatter.unitTextOrDash(observation.startKilometers, unit: unit, fractionDigits: 1),
            endKilometersText: AnalysisMetricFormatter.unitTextOrDash(observation.endKilometers, unit: unit, fractionDigits: 1),
            deltaKilometersText: AnalysisMetricFormatter.unitTextOrDash(safeDelta, unit: unit, fractionDigits: 1),
            isMonotonicNonDecreasing: observation.isMonotonicNonDecreasing,
            noticeKey: noticeKey,
            medianGapSeconds: observation.medianGapSeconds,
            medianGapText: formatMedianGap(observation.medianGapSeconds),
            samplingNote: observation.samplingNote,
            firstObservedAt: observation.firstObservedAt,
            lastObservedAt: observation.lastObservedAt,
            inspector: AnalysisCalculationInspectorPresentation.build(from: observation.evidence, definitions: definitions)
        )
    }

    /// 符号有無に応じて計測値をフォーマットします（欠測時は `"--"`）。
    ///
    /// 責務: 充放電電流の正負表記とその他指標の標準表記を一貫して生成します。
    private static func formatMetricValue(_ value: Double?, unit: String, isSigned: Bool) -> String {
        if isSigned {
            return AnalysisMetricFormatter.signedUnitText(value, unit: unit, fractionDigits: 1) ?? "--"
        }
        return AnalysisMetricFormatter.unitTextOrDash(value, unit: unit, fractionDigits: 1)
    }

    /// オドメータの単調性・観測点数に応じた客観注記キーを返します。
    ///
    /// 責務: 単調減少または 2 点未満で増分距離が非算出となる理由を安全表現のキーで通知します。
    private static func resolveOdometerNoticeKey(isMonotonic: Bool, sampleCount: Int) -> String? {
        if !isMonotonic {
            return "analysis.phase4.electrical.odometer.non_monotonic"
        }
        if sampleCount < 2 {
            return "analysis.phase4.electrical.odometer.insufficient_points"
        }
        return nil
    }

    /// 実測中央サンプリング間隔を精度統一された文字列へ整形します。
    ///
    /// 責務: `nil`・負値・非有限時は `"--"`、10 秒未満は小数 2 桁、60 秒未満は小数 1 桁、60 秒以上は継続時間表記を返します。
    private static func formatMedianGap(_ seconds: TimeInterval?) -> String {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return "--" }
        if seconds < 10.0 {
            return "\(AnalysisMetricFormatter.fixedDecimal(seconds, fractionDigits: 2)) s"
        }
        if seconds < 60.0 {
            return "\(AnalysisMetricFormatter.fixedDecimal(seconds, fractionDigits: 1)) s"
        }
        return AnalysisMetricFormatter.durationText(seconds)
    }

    /// 空白除去後の有効単位またはフォールバック単位を返します。
    ///
    /// 責務: 空文字単位を安全なカタログ既定単位へ補完します。
    private static func resolvedUnit(_ rawUnit: String, fallback: String) -> String {
        let trimmed = rawUnit.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : trimmed
    }
}
