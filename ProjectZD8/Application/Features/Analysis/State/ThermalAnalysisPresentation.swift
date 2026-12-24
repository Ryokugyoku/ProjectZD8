import Foundation
import ZD8Domain

/// 第 2 層「熱マネジメント解析（#14）」の iOS / macOS 共通表示データを構築する純粋プレゼンテーションモデルです。
nonisolated struct ThermalAnalysisPresentation: Equatable, Sendable {
    /// オイル耐熱プリセット解決結果および手動設定の表示モデルです。
    nonisolated struct OilThresholdConfiguration: Equatable, Sendable {
        /// しきい値の解決元（手動上書き / 整備記録自動解決 / 標準既定）です。
        let source: OilThermalPresetResolver.ResolutionSource
        /// 解決元バッジのローカライズキーです。
        let sourceBadgeKey: String
        /// 適用されたプリセット種別です。
        let presetKind: OilThermalPresetKind
        /// プリセット名のローカライズキーです。
        let presetNameKey: String
        /// 参照した整備記録のオイル粘度文字列です（存在時）。
        let matchedViscosity: String?
        /// 参照した整備記録のオイル規格文字列です（存在時）。
        let matchedStandard: String?
        /// 注意帯下限温度（°C）です。
        let warningTemperatureCelsius: Double
        /// 高負荷帯下限温度（°C）です。
        let severeTemperatureCelsius: Double
        /// 未暖気上限温度（°C）です。
        let coldRunThresholdCelsius: Double
        /// 注意帯下限温度の整形文字列です。
        let warningThresholdText: String
        /// 高負荷帯下限温度の整形文字列です。
        let severeThresholdText: String
        /// 未暖気上限温度の整形文字列です。
        let coldRunThresholdText: String
        /// ユーザー手動設定で上書き中かを示します。
        let isManualOverride: Bool
        /// 設定保存中かを示します。
        let isSavingPreferences: Bool
        /// 設定保存失敗時のエラーローカライズキーです。
        let preferencesFailureKey: String?
    }

    /// 油温（`01/5C`）帯別熱負荷カードの純粋表示モデルです。
    nonisolated struct OilThermalLoadSection: Equatable, Sendable {
        /// `01/5C` 対応または実測データ存在時のみ `true` です。
        let isVisible: Bool
        /// 有効な `01/5C` サンプルが存在するかを示します。
        let hasData: Bool
        /// 累積熱負荷指数（0...100）です。
        let cumulativeHeatLoadIndex: Double?
        /// 累積熱負荷指数の数値文字列（例: `"38.4"`）です。
        let formattedHeatLoadValue: String
        /// 累積熱負荷指数のスケール表記（`"/ 100"`）です。
        let heatLoadScaleText: String
        /// 最高油温文字列です。
        let maximumOilTemperatureText: String?
        /// 平均油温文字列です。
        let averageOilTemperatureText: String?
        /// 通常帯の滞在時間文字列です。
        let normalDurationText: String
        /// 注意帯の滞在時間文字列です。
        let warningDurationText: String
        /// 高負荷帯の滞在時間文字列です。
        let severeDurationText: String
        /// 通常帯比率（0...1）です。
        let normalRatio: Double
        /// 注意帯比率（0...1）です。
        let warningRatio: Double
        /// 高負荷帯比率（0...1）です。
        let severeRatio: Double
        /// 通常帯比率の百分率文字列です。
        let normalRatioPercentText: String
        /// 注意帯比率の百分率文字列です。
        let warningRatioPercentText: String
        /// 高負荷帯比率の百分率文字列です。
        let severeRatioPercentText: String
        /// 実測サンプル件数です。
        let sampleCount: Int
        /// 算出根拠 `ⓘ` インスペクターです。
        let inspector: AnalysisCalculationInspectorPresentation?
    }

    /// 未暖気高回転／高負荷観察カードの純粋表示モデルです。
    nonisolated struct ColdRunStressSection: Equatable, Sendable {
        /// 温度および回転数／負荷の Capability またはデータ有無に基づく表示可否です。
        let isVisible: Bool
        /// 評価可能なサンプルが存在するかを示します。
        let hasData: Bool
        /// 未暖気高回転／高負荷イベント回数です。
        let eventCount: Int
        /// 累積継続時間文字列です。
        let totalDurationText: String
        /// 最大回転数文字列です。
        let maximumRPMText: String?
        /// 最大計算エンジン負荷文字列です。
        let maximumLoadText: String?
        /// 適用された未暖気上限温度文字列です。
        let thresholdText: String
        /// 評価総サンプル数です。
        let sampleCount: Int
        /// 該当サンプル数です。
        let matchedSampleCount: Int
        /// 算出根拠 `ⓘ` インスペクターです。
        let inspector: AnalysisCalculationInspectorPresentation
    }

    /// 冷却リカバリー観察カードの純粋表示モデルです。
    nonisolated struct CoolingRecoverySection: Equatable, Sendable {
        /// 冷却水温 PID 対応または実測有無による表示可否です。
        let isVisible: Bool
        /// 冷却リカバリー区間が 1 件以上抽出されたかを示します。
        let hasEpisodes: Bool
        /// 抽出された有効冷却リカバリー区間数です。
        let recoveryEpisodeCount: Int
        /// 水温平均降下速度文字列（°C/min）です。
        let averageCoolantDropRateText: String?
        /// 水温最大降下速度文字列（°C/min）です。
        let maximumCoolantDropRateText: String?
        /// 油温平均降下速度文字列（°C/min、`01/5C` 取得時のみ）です。
        let averageOilDropRateText: String?
        /// 油温最大降下速度文字列（°C/min、`01/5C` 取得時のみ）です。
        let maximumOilDropRateText: String?
        /// 観察サンプル数です。
        let sampleCount: Int
        /// 算出根拠 `ⓘ` インスペクターです。
        let inspector: AnalysisCalculationInspectorPresentation
    }

    /// 巡航時水温安定帯（サーモスタット／冷却循環傾向）カードの純粋表示モデルです。
    nonisolated struct CruiseCoolantSection: Equatable, Sendable {
        /// 冷却水温 PID 対応または実測有無による表示可否です。
        let isVisible: Bool
        /// 巡航水温データが存在するかを示します。
        let hasData: Bool
        /// 平均水温文字列です。
        let averageCoolantText: String?
        /// 標準偏差文字列です。
        let standardDeviationText: String?
        /// 最小水温文字列です。
        let minimumCoolantText: String?
        /// 最大水温文字列です。
        let maximumCoolantText: String?
        /// 巡航水温の客観的傾向区分です。
        let tendency: ThermalManagementAnalysisResult.CruiseCoolantTendency
        /// 傾向バッジのローカライズキーです。
        let tendencyBadgeKey: String
        /// 傾向詳細のローカライズキーです。
        let tendencyDetailKey: String
        /// 巡航サンプル件数です。
        let sampleCount: Int
        /// 算出根拠 `ⓘ` インスペクターです。
        let inspector: AnalysisCalculationInspectorPresentation
    }

    /// 解析対象セッション件数です。
    let analyzedSessionCount: Int
    /// オイル耐熱プリセット解決表示および手動設定状態です。
    let oilThresholdConfiguration: OilThresholdConfiguration
    /// 油温（`01/5C`）帯別熱負荷セクションです。
    let oilThermalLoadSection: OilThermalLoadSection
    /// 未暖気高回転／高負荷セクションです。
    let coldRunStressSection: ColdRunStressSection
    /// 冷却リカバリーセクションです。
    let coolingRecoverySection: CoolingRecoverySection
    /// 巡航水温安定帯セクションです。
    let cruiseCoolantSection: CruiseCoolantSection
    /// 熱マネジメント系に厳密分離された整備ケア・履歴セクションです。
    let maintenanceSection: AnalysisMaintenanceCarePresentation.DomainSection
    /// いずれかのテレメトリカードが表示可能かを示します。
    var hasAnyVisibleTelemetrySection: Bool {
        oilThermalLoadSection.isVisible || coldRunStressSection.isVisible
            || coolingRecoverySection.isVisible || cruiseCoolantSection.isVisible
    }

    /// `AnalysisWorkspaceState` から熱マネジメント詳細表示データを構築します。
    ///
    /// 責務: スナップショットと設定保存状態（保存中・失敗エラーキー）を統合して表示モデルを返します。
    static func build(from state: AnalysisWorkspaceState) -> ThermalAnalysisPresentation? {
        guard let snapshot = state.snapshot else { return nil }
        return build(
            from: snapshot,
            isSavingPreferences: state.isSavingPreferences,
            preferencesFailureKey: state.preferencesFailureKey
        )
    }

    /// `AnalysisWorkspaceSnapshot` から熱マネジメント詳細表示データを構築します。
    ///
    /// 責務: `01/5C` Capability 判定・プリセット解決表示・4 サブ指標・熱系整備分離を一貫生成します。
    static func build(
        from snapshot: AnalysisWorkspaceSnapshot,
        isSavingPreferences: Bool = false,
        preferencesFailureKey: String? = nil
    ) -> ThermalAnalysisPresentation {
        let thermal = snapshot.thermalManagement
        let supportsOil = thermal.oilThermalLoad != nil || snapshot.supportsPID(service: 0x01, pid: 0x5C)
        let supportsCoolant = thermal.cruiseCoolantStability.sampleCount > 0
            || thermal.coolingRecovery.sampleCount > 0
            || snapshot.supportsPID(service: 0x01, pid: 0x05)

        let config = buildThresholdConfiguration(
            resolution: snapshot.oilThermalResolution,
            isSavingPreferences: isSavingPreferences,
            preferencesFailureKey: preferencesFailureKey
        )
        let defs = snapshot.resolvedDefinitions
        let oilSection = buildOilThermalLoadSection(
            thermal.oilThermalLoad,
            appliedProfile: snapshot.oilThermalResolution.profile,
            isVisible: supportsOil,
            definitions: defs
        )
        let coldSection = buildColdRunSection(
            thermal.coldRunStress,
            isVisible: thermal.coldRunStress.sampleCount > 0 || supportsOil || supportsCoolant,
            definitions: defs
        )
        let recoverySection = buildCoolingRecoverySection(
            thermal.coolingRecovery,
            isVisible: thermal.coolingRecovery.sampleCount > 0 || supportsCoolant,
            definitions: defs
        )
        let cruiseSection = buildCruiseCoolantSection(
            thermal.cruiseCoolantStability,
            isVisible: thermal.cruiseCoolantStability.sampleCount > 0 || supportsCoolant,
            definitions: defs
        )
        let maintenance = AnalysisMaintenanceCarePresentation.domainSection(
            for: .thermalManagement,
            from: snapshot.maintenanceSummary
        )

        return ThermalAnalysisPresentation(
            analyzedSessionCount: thermal.analyzedSessionCount,
            oilThresholdConfiguration: config,
            oilThermalLoadSection: oilSection,
            coldRunStressSection: coldSection,
            coolingRecoverySection: recoverySection,
            cruiseCoolantSection: cruiseSection,
            maintenanceSection: maintenance
        )
    }

    /// オイル耐熱プリセット解決表示セクションを構築します。
    ///
    /// 責務: 整備記録由来・手動上書き・標準既定の解決元と各温度しきい値を整形します。
    private static func buildThresholdConfiguration(
        resolution: OilThermalPresetResolver.Resolution,
        isSavingPreferences: Bool,
        preferencesFailureKey: String?
    ) -> OilThresholdConfiguration {
        let appliedProfile = resolution.profile
        let sourceKey = switch resolution.source {
        case .userOverride: "analysis.thermal.threshold_source.user_override"
        case .maintenanceRecord: "analysis.thermal.threshold_source.maintenance_record"
        case .defaultStandard: "analysis.thermal.threshold_source.default_standard"
        }
        return OilThresholdConfiguration(
            source: resolution.source,
            sourceBadgeKey: sourceKey,
            presetKind: appliedProfile.sourcePresetKind,
            presetNameKey: appliedProfile.sourcePresetKind.localizationKey,
            matchedViscosity: resolution.matchedViscosity,
            matchedStandard: resolution.matchedStandard,
            warningTemperatureCelsius: appliedProfile.warningTemperatureCelsius,
            severeTemperatureCelsius: appliedProfile.severeTemperatureCelsius,
            coldRunThresholdCelsius: appliedProfile.coldRunThresholdCelsius,
            warningThresholdText: AnalysisMetricFormatter.unitTextOrDash(appliedProfile.warningTemperatureCelsius, unit: "°C"),
            severeThresholdText: AnalysisMetricFormatter.unitTextOrDash(appliedProfile.severeTemperatureCelsius, unit: "°C"),
            coldRunThresholdText: AnalysisMetricFormatter.unitTextOrDash(appliedProfile.coldRunThresholdCelsius, unit: "°C"),
            isManualOverride: resolution.source == .userOverride,
            isSavingPreferences: isSavingPreferences,
            preferencesFailureKey: preferencesFailureKey
        )
    }

    /// 油温帯別熱負荷セクションを構築します。
    ///
    /// 責務: `01/5C` 非対応車両では非表示とし、対応時は帯別滞在比率・時間・熱負荷指数を整形します。
    private static func buildOilThermalLoadSection(
        _ oil: ThermalManagementAnalysisResult.OilThermalLoadObservation?,
        appliedProfile: OilThermalThresholdProfile,
        isVisible: Bool,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> OilThermalLoadSection {
        guard isVisible else {
            return OilThermalLoadSection(
                isVisible: false,
                hasData: false,
                cumulativeHeatLoadIndex: nil,
                formattedHeatLoadValue: "--",
                heatLoadScaleText: "/ 100",
                maximumOilTemperatureText: nil,
                averageOilTemperatureText: nil,
                normalDurationText: "0 s",
                warningDurationText: "0 s",
                severeDurationText: "0 s",
                normalRatio: 0,
                warningRatio: 0,
                severeRatio: 0,
                normalRatioPercentText: "--",
                warningRatioPercentText: "--",
                severeRatioPercentText: "--",
                sampleCount: 0,
                inspector: nil
            )
        }
        guard let oil else {
            let fallbackEvidence = ThermalManagementEvidence.oilThermalLoadDescriptor(
                profile: appliedProfile,
                sampleCount: 0
            )
            return OilThermalLoadSection(
                isVisible: true,
                hasData: false,
                cumulativeHeatLoadIndex: nil,
                formattedHeatLoadValue: "--",
                heatLoadScaleText: "/ 100",
                maximumOilTemperatureText: nil,
                averageOilTemperatureText: nil,
                normalDurationText: "0 s",
                warningDurationText: "0 s",
                severeDurationText: "0 s",
                normalRatio: 0,
                warningRatio: 0,
                severeRatio: 0,
                normalRatioPercentText: "--",
                warningRatioPercentText: "--",
                severeRatioPercentText: "--",
                sampleCount: 0,
                inspector: AnalysisCalculationInspectorPresentation.build(from: fallbackEvidence, definitions: definitions)
            )
        }
        return OilThermalLoadSection(
            isVisible: true,
            hasData: oil.sampleCount > 0,
            cumulativeHeatLoadIndex: oil.cumulativeHeatLoadIndex,
            formattedHeatLoadValue: AnalysisMetricFormatter.scoreText(oil.cumulativeHeatLoadIndex, fractionDigits: 1),
            heatLoadScaleText: "/ 100",
            maximumOilTemperatureText: AnalysisMetricFormatter.optionalUnitText(oil.maximumOilTemperatureCelsius, unit: "°C"),
            averageOilTemperatureText: AnalysisMetricFormatter.optionalUnitText(oil.averageOilTemperatureCelsius, unit: "°C"),
            normalDurationText: AnalysisMetricFormatter.durationText(oil.normalDurationSeconds),
            warningDurationText: AnalysisMetricFormatter.durationText(oil.warningDurationSeconds),
            severeDurationText: AnalysisMetricFormatter.durationText(oil.severeDurationSeconds),
            normalRatio: oil.normalRatio,
            warningRatio: oil.warningRatio,
            severeRatio: oil.severeRatio,
            normalRatioPercentText: AnalysisMetricFormatter.percentText(oil.normalRatio, fractionDigits: 1),
            warningRatioPercentText: AnalysisMetricFormatter.percentText(oil.warningRatio, fractionDigits: 1),
            severeRatioPercentText: AnalysisMetricFormatter.percentText(oil.severeRatio, fractionDigits: 1),
            sampleCount: oil.sampleCount,
            inspector: AnalysisCalculationInspectorPresentation.build(from: oil.evidence, definitions: definitions)
        )
    }

    /// 未暖気高回転／高負荷セクションを構築します。
    ///
    /// 責務: 発生回数・累積継続時間・最大回転数/負荷・しきい値を整形します。
    private static func buildColdRunSection(
        _ coldRun: ThermalManagementAnalysisResult.ColdRunStressObservation,
        isVisible: Bool,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> ColdRunStressSection {
        ColdRunStressSection(
            isVisible: isVisible,
            hasData: coldRun.sampleCount > 0,
            eventCount: coldRun.eventCount,
            totalDurationText: AnalysisMetricFormatter.durationText(coldRun.totalDurationSeconds),
            maximumRPMText: AnalysisMetricFormatter.optionalUnitText(coldRun.maximumEngineSpeedRPM, unit: "rpm", fractionDigits: 0),
            maximumLoadText: AnalysisMetricFormatter.optionalUnitText(coldRun.maximumEngineLoadPercent, unit: "%", fractionDigits: 1),
            thresholdText: AnalysisMetricFormatter.unitTextOrDash(coldRun.coldRunThresholdCelsius, unit: "°C"),
            sampleCount: coldRun.sampleCount,
            matchedSampleCount: coldRun.matchedSampleCount,
            inspector: AnalysisCalculationInspectorPresentation.build(from: coldRun.evidence, definitions: definitions)
        )
    }

    /// 冷却リカバリー観察セクションを構築します。
    ///
    /// 責務: 水温・油温の降下速度とエピソード数を整形します。
    private static func buildCoolingRecoverySection(
        _ recovery: ThermalManagementAnalysisResult.CoolingRecoveryObservation,
        isVisible: Bool,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> CoolingRecoverySection {
        CoolingRecoverySection(
            isVisible: isVisible,
            hasEpisodes: recovery.recoveryEpisodeCount > 0,
            recoveryEpisodeCount: recovery.recoveryEpisodeCount,
            averageCoolantDropRateText: AnalysisMetricFormatter.optionalUnitText(
                recovery.averageCoolantDropRateCelsiusPerMinute,
                unit: "°C/min",
                fractionDigits: 1
            ),
            maximumCoolantDropRateText: AnalysisMetricFormatter.optionalUnitText(
                recovery.maximumCoolantDropRateCelsiusPerMinute,
                unit: "°C/min",
                fractionDigits: 1
            ),
            averageOilDropRateText: AnalysisMetricFormatter.optionalUnitText(
                recovery.averageOilDropRateCelsiusPerMinute,
                unit: "°C/min",
                fractionDigits: 1
            ),
            maximumOilDropRateText: AnalysisMetricFormatter.optionalUnitText(
                recovery.maximumOilDropRateCelsiusPerMinute,
                unit: "°C/min",
                fractionDigits: 1
            ),
            sampleCount: recovery.sampleCount,
            inspector: AnalysisCalculationInspectorPresentation.build(from: recovery.evidence, definitions: definitions)
        )
    }

    /// 巡航時水温安定帯セクションを構築します。
    ///
    /// 責務: サーモ/WP 傾向に対応する客観的観察バッジ・詳細キーと統計値を整形します。
    private static func buildCruiseCoolantSection(
        _ cruise: ThermalManagementAnalysisResult.CruiseCoolantStabilityObservation,
        isVisible: Bool,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> CruiseCoolantSection {
        let tendencySnake = switch cruise.tendency {
        case .insufficientData: "insufficient_data"
        case .overcoolingTendency: "overcooling_tendency"
        case .stableBand: "stable_band"
        case .elevatedTemperatureTendency: "elevated_temperature_tendency"
        case .wideFluctuation: "wide_fluctuation"
        }
        return CruiseCoolantSection(
            isVisible: isVisible,
            hasData: cruise.sampleCount > 0,
            averageCoolantText: AnalysisMetricFormatter.optionalUnitText(cruise.averageCoolantCelsius, unit: "°C"),
            standardDeviationText: AnalysisMetricFormatter.optionalUnitText(cruise.standardDeviationCoolantCelsius, unit: "°C"),
            minimumCoolantText: AnalysisMetricFormatter.optionalUnitText(cruise.minimumCoolantCelsius, unit: "°C"),
            maximumCoolantText: AnalysisMetricFormatter.optionalUnitText(cruise.maximumCoolantCelsius, unit: "°C"),
            tendency: cruise.tendency,
            tendencyBadgeKey: "analysis.thermal.cruise_tendency.\(tendencySnake).badge",
            tendencyDetailKey: "analysis.thermal.cruise_tendency.\(tendencySnake).detail",
            sampleCount: cruise.sampleCount,
            inspector: AnalysisCalculationInspectorPresentation.build(from: cruise.evidence, definitions: definitions)
        )
    }
}
