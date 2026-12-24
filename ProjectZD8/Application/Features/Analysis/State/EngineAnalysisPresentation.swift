import Foundation
import ZD8Domain

/// 第 2 層「エンジン解析（#13）」の iOS / macOS 共通表示データを構築する純粋プレゼンテーションモデルです。
nonisolated struct EngineAnalysisPresentation: Equatable, Sendable {
    /// 湿り空気密度補正 LTFT 切り分けカードの純粋表示モデルです。
    nonisolated struct LTFTSection: Equatable, Sendable {
        /// Capability または実測データによりカードを表示するかを示します。
        let isVisible: Bool
        /// 有効な LTFT データが存在するかを示します。
        let hasData: Bool
        /// ワークスペースの気象補正トグルが有効かを示します。
        let isWeatherCorrectionEnabled: Bool
        /// 全サンプルへ湿り空気密度補正を適用できたかを示します。
        let isWeatherCorrected: Bool
        /// 実測 LTFT 平均値（例: `"+3.2 %"`）です。
        let rawLTFTText: String?
        /// Bank 1 LTFT 平均値です。
        let bank1LTFTText: String?
        /// Bank 2 LTFT 平均値です（V型・水平対向の 2 バンク取得時のみ非 `nil`）。
        let bank2LTFTText: String?
        /// Bank 2 行を表示すべきかを示します。
        var shouldShowBank2: Bool { bank2LTFTText != nil }
        /// 湿り空気密度代表値（例: `"1.185 kg/m³"`）です。
        let airDensityText: String?
        /// 気象理論補正成分（例: `"-2.4 %"`）です。
        let weatherCorrectionText: String?
        /// 補正後 LTFT 偏位（例: `"+5.6 %"`）です。
        let correctedLTFTText: String?
        /// 客観的傾向区分です。
        let tendency: EngineCombustionAnalysisResult.LTFTAttributionTendency
        /// 傾向バッジのローカライズキーです。
        let tendencyBadgeKey: String
        /// 傾向説明のローカライズキーです。
        let tendencyDetailKey: String
        /// 気象補正適用済みサンプル数です。
        let weatherCorrectedSampleCount: Int
        /// 気象データ欠損フォールバックサンプル数です。
        let uncorrectedSampleCount: Int
        /// 算出根拠 `ⓘ` インスペクターです。
        let inspector: AnalysisCalculationInspectorPresentation
    }

    /// 暖気後アイドリング定点観察カードの純粋表示モデルです。
    nonisolated struct WarmIdleSection: Equatable, Sendable {
        /// Capability または実測データによりカードを表示するかを示します。
        let isVisible: Bool
        /// 定常アイドルサンプルが存在するかを示します。
        let hasData: Bool
        /// 平均アイドル回転数文字列です。
        let averageRPMText: String?
        /// アイドル回転数標準偏差（回転ブレ）文字列です。
        let rpmStdDevText: String?
        /// 平均吸気負圧（MAP）文字列です。
        let averageMAPText: String?
        /// 定常アイドル時 LTFT 文字列です。
        let averageLTFTText: String?
        /// 定常アイドル時 STFT 文字列です。
        let averageSTFTText: String?
        /// 定常アイドル時点火進角文字列です。
        let averageTimingAdvanceText: String?
        /// サンプル件数です。
        let sampleCount: Int
        /// 算出根拠 `ⓘ` インスペクターです。
        let inspector: AnalysisCalculationInspectorPresentation
    }

    /// 減速負圧観察カードの純粋表示モデルです。
    nonisolated struct DecelerationVacuumSection: Equatable, Sendable {
        /// MAP PID 対応または実測データにより表示するかを示します。
        let isVisible: Bool
        /// 減速負圧サンプルが存在するかを示します。
        let hasData: Bool
        /// 最大負圧側（最小 MAP）文字列です。
        let minimumMAPText: String?
        /// 減速平均 MAP 文字列です。
        let averageMAPText: String?
        /// サンプル件数です。
        let sampleCount: Int
        /// 算出根拠 `ⓘ` インスペクターです。
        let inspector: AnalysisCalculationInspectorPresentation
    }

    /// 高負荷点火時期マージン観察カードの純粋表示モデルです。
    nonisolated struct IgnitionMarginSection: Equatable, Sendable {
        /// 点火時期 PID 対応または実測データにより表示するかを示します。
        let isVisible: Bool
        /// 高負荷点火サンプルが存在するかを示します。
        let hasData: Bool
        /// 平均点火進角文字列です。
        let averageAdvanceText: String?
        /// 最小進角（最遅角側）文字列です。
        let minimumAdvanceText: String?
        /// 最大進角文字列です。
        let maximumAdvanceText: String?
        /// サンプル件数です。
        let sampleCount: Int
        /// 算出根拠 `ⓘ` インスペクターです。
        let inspector: AnalysisCalculationInspectorPresentation
    }

    /// 上流・下流 O2 センサー揺らぎ比カードの純粋表示モデルです。
    nonisolated struct OxygenSensorSection: Equatable, Sendable {
        /// 上下流両 O2 センサーが揃っている場合のみ `true` です。
        let isVisible: Bool
        /// 信号種別ローカライズキーです。
        let signalKindKey: String?
        /// 上流センサー標準偏差文字列です。
        let upstreamStdDevText: String?
        /// 下流センサー標準偏差文字列です。
        let downstreamStdDevText: String?
        /// 下流 ÷ 上流 揺らぎ比文字列です。
        let fluctuationRatioText: String?
        /// 上流サンプル件数です。
        let upstreamSampleCount: Int
        /// 下流サンプル件数です。
        let downstreamSampleCount: Int
        /// 算出根拠 `ⓘ` インスペクターです。
        let inspector: AnalysisCalculationInspectorPresentation?
    }

    /// 車両名称です。
    let vehicleName: String
    /// 入力済みエンジン型式です（未入力時は `nil` として UI 非表示）。
    let engineModelDisplay: String?
    /// エンジン型式を表示すべきかを示します。
    var shouldShowEngineModel: Bool { engineModelDisplay != nil }
    /// 解析対象セッション件数です。
    let analyzedSessionCount: Int
    /// 湿り空気密度補正 LTFT セクションです。
    let ltftSection: LTFTSection
    /// 暖気後アイドリング定点セクションです。
    let warmIdleSection: WarmIdleSection
    /// 減速負圧セクションです。
    let decelerationVacuumSection: DecelerationVacuumSection
    /// 高負荷点火時期マージンセクションです。
    let ignitionMarginSection: IgnitionMarginSection
    /// 上下流 O2 センサー揺らぎ比セクションです。
    let oxygenSensorSection: OxygenSensorSection
    /// エンジン系に厳密分離された整備ケア・履歴セクションです。
    let maintenanceSection: AnalysisMaintenanceCarePresentation.DomainSection
    /// いずれかのテレメトリ解析カードが表示可能かを示します。
    var hasAnyVisibleTelemetrySection: Bool {
        ltftSection.isVisible || warmIdleSection.isVisible || decelerationVacuumSection.isVisible
            || ignitionMarginSection.isVisible || oxygenSensorSection.isVisible
    }

    /// `AnalysisWorkspaceSnapshot` と車両プロフィールからエンジン解析表示データを構築します。
    ///
    /// 責務: Capability 駆動表示判定・未入力エンジン型式非表示・5 サブ指標・`ⓘ` 根拠・エンジン整備分離を一括生成します。
    /// - Parameters:
    ///   - snapshot: 統合解析スナップショット。
    ///   - vehicleProfile: 対象車両プロフィール。
    /// - Returns: エンジン詳細画面用の純粋プレゼンテーションモデル。
    static func build(
        from snapshot: AnalysisWorkspaceSnapshot,
        vehicleProfile: VehicleProfile?
    ) -> EngineAnalysisPresentation {
        let result = snapshot.engineCombustion
        let engineModel = normalizedNonEmpty(vehicleProfile?.engineModel)
        let defs = snapshot.resolvedDefinitions
        let ltft = buildLTFTSection(
            result.ltftAirDensity,
            snapshot: snapshot,
            isWeatherCorrectionEnabled: snapshot.appliedFilter.isWeatherCorrectionEnabled
        )
        let warmIdle = buildWarmIdleSection(result.warmIdle, snapshot: snapshot)
        let decel = buildDecelSection(result.decelerationVacuum, snapshot: snapshot)
        let ignition = buildIgnitionSection(result.ignitionMargin, snapshot: snapshot)
        let o2 = buildOxygenSection(result.oxygenSensorFluctuation, definitions: defs)
        let maintenance = AnalysisMaintenanceCarePresentation.domainSection(
            for: .engine,
            from: snapshot.maintenanceSummary
        )
        return EngineAnalysisPresentation(
            vehicleName: vehicleProfile?.name ?? "",
            engineModelDisplay: engineModel,
            analyzedSessionCount: result.analyzedSessionCount,
            ltftSection: ltft,
            warmIdleSection: warmIdle,
            decelerationVacuumSection: decel,
            ignitionMarginSection: ignition,
            oxygenSensorSection: o2,
            maintenanceSection: maintenance
        )
    }

    /// 湿り空気密度補正 LTFT セクションを構築します。
    ///
    /// 責務: `01/07`・`01/09` の対応有無と実測値有無で表示可否を判定し、傾向キーと数値を整形します。
    private static func buildLTFTSection(
        _ ltft: EngineCombustionAnalysisResult.LTFTAirDensityAnalysis,
        snapshot: AnalysisWorkspaceSnapshot,
        isWeatherCorrectionEnabled: Bool
    ) -> LTFTSection {
        let sampleTotal = ltft.weatherCorrectedSampleCount + ltft.uncorrectedSampleCount
        let hasData = sampleTotal > 0 && ltft.rawLTFTPercent != nil
        let isVisible = hasData
            || snapshot.supportsPID(service: 0x01, pid: 0x07)
            || snapshot.supportsPID(service: 0x01, pid: 0x09)
        return LTFTSection(
            isVisible: isVisible,
            hasData: hasData,
            isWeatherCorrectionEnabled: isWeatherCorrectionEnabled,
            isWeatherCorrected: ltft.isWeatherCorrected,
            rawLTFTText: AnalysisMetricFormatter.signedPercentText(ltft.rawLTFTPercent),
            bank1LTFTText: AnalysisMetricFormatter.signedPercentText(ltft.bank1LTFTPercent),
            bank2LTFTText: AnalysisMetricFormatter.signedPercentText(ltft.bank2LTFTPercent),
            airDensityText: AnalysisMetricFormatter.optionalUnitText(
                ltft.airDensityKilogramsPerCubicMeter,
                unit: "kg/m³",
                fractionDigits: 3
            ),
            weatherCorrectionText: AnalysisMetricFormatter.signedPercentText(ltft.weatherCorrectionPercent),
            correctedLTFTText: AnalysisMetricFormatter.signedPercentText(ltft.correctedLTFTDeviationPercent),
            tendency: ltft.tendency,
            tendencyBadgeKey: "analysis.engine.ltft.tendency.\(ltft.tendency.rawValue).badge",
            tendencyDetailKey: "analysis.engine.ltft.tendency.\(ltft.tendency.rawValue).detail",
            weatherCorrectedSampleCount: ltft.weatherCorrectedSampleCount,
            uncorrectedSampleCount: ltft.uncorrectedSampleCount,
            inspector: AnalysisCalculationInspectorPresentation.build(from: ltft.evidence, definitions: snapshot.resolvedDefinitions)
        )
    }

    /// 暖気後アイドリング定点観察セクションを構築します。
    ///
    /// 責務: `01/0C` 等の Capability 判定と 6 項目の任意計測値整形を行います。
    private static func buildWarmIdleSection(
        _ warmIdle: EngineCombustionAnalysisResult.WarmIdleObservation,
        snapshot: AnalysisWorkspaceSnapshot
    ) -> WarmIdleSection {
        let hasData = warmIdle.sampleCount > 0
        let isVisible = hasData || snapshot.supportsPID(service: 0x01, pid: 0x0C)
        return WarmIdleSection(
            isVisible: isVisible,
            hasData: hasData,
            averageRPMText: AnalysisMetricFormatter.optionalUnitText(warmIdle.averageEngineSpeedRPM, unit: "rpm", fractionDigits: 0),
            rpmStdDevText: AnalysisMetricFormatter.optionalUnitText(warmIdle.engineSpeedStandardDeviationRPM, unit: "rpm", fractionDigits: 1),
            averageMAPText: AnalysisMetricFormatter.optionalUnitText(warmIdle.averageIntakeManifoldPressureKPa, unit: "kPa", fractionDigits: 1),
            averageLTFTText: AnalysisMetricFormatter.signedPercentText(warmIdle.averageLTFTPercent),
            averageSTFTText: AnalysisMetricFormatter.signedPercentText(warmIdle.averageSTFTPercent),
            averageTimingAdvanceText: AnalysisMetricFormatter.optionalUnitText(warmIdle.averageTimingAdvanceDegrees, unit: "°", fractionDigits: 1),
            sampleCount: warmIdle.sampleCount,
            inspector: AnalysisCalculationInspectorPresentation.build(from: warmIdle.evidence, definitions: snapshot.resolvedDefinitions)
        )
    }

    /// 減速負圧観察セクションを構築します。
    ///
    /// 責務: `01/0B`（MAP）未対応車両では非表示とし、対応時は最小・平均負圧を整形します。
    private static func buildDecelSection(
        _ decel: EngineCombustionAnalysisResult.DecelerationVacuumObservation,
        snapshot: AnalysisWorkspaceSnapshot
    ) -> DecelerationVacuumSection {
        let hasData = decel.sampleCount > 0
        let isVisible = hasData || snapshot.supportsPID(service: 0x01, pid: 0x0B)
        return DecelerationVacuumSection(
            isVisible: isVisible,
            hasData: hasData,
            minimumMAPText: AnalysisMetricFormatter.optionalUnitText(decel.minimumIntakeManifoldPressureKPa, unit: "kPa", fractionDigits: 1),
            averageMAPText: AnalysisMetricFormatter.optionalUnitText(decel.averageIntakeManifoldPressureKPa, unit: "kPa", fractionDigits: 1),
            sampleCount: decel.sampleCount,
            inspector: AnalysisCalculationInspectorPresentation.build(from: decel.evidence, definitions: snapshot.resolvedDefinitions)
        )
    }

    /// 高負荷点火時期マージンセクションを構築します。
    ///
    /// 責務: `01/0E` 対応または実測有無で表示可否を判定し、平均・最小・最大進角を整形します。
    private static func buildIgnitionSection(
        _ ignition: EngineCombustionAnalysisResult.IgnitionTimingMarginObservation,
        snapshot: AnalysisWorkspaceSnapshot
    ) -> IgnitionMarginSection {
        let hasData = ignition.sampleCount > 0
        let isVisible = hasData || snapshot.supportsPID(service: 0x01, pid: 0x0E)
        return IgnitionMarginSection(
            isVisible: isVisible,
            hasData: hasData,
            averageAdvanceText: AnalysisMetricFormatter.optionalUnitText(ignition.averageTimingAdvanceDegrees, unit: "°", fractionDigits: 1),
            minimumAdvanceText: AnalysisMetricFormatter.optionalUnitText(ignition.minimumTimingAdvanceDegrees, unit: "°", fractionDigits: 1),
            maximumAdvanceText: AnalysisMetricFormatter.optionalUnitText(ignition.maximumTimingAdvanceDegrees, unit: "°", fractionDigits: 1),
            sampleCount: ignition.sampleCount,
            inspector: AnalysisCalculationInspectorPresentation.build(from: ignition.evidence, definitions: snapshot.resolvedDefinitions)
        )
    }

    /// 上下流 O2 センサー揺らぎ比セクションを構築します。
    ///
    /// 責務: 上流・下流のいずれか未取得時は非表示とし、揃った場合のみ揺らぎ比と算出根拠を提示します。
    private static func buildOxygenSection(
        _ o2: EngineCombustionAnalysisResult.OxygenSensorFluctuationObservation?,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> OxygenSensorSection {
        guard let o2 else {
            return OxygenSensorSection(
                isVisible: false,
                signalKindKey: nil,
                upstreamStdDevText: nil,
                downstreamStdDevText: nil,
                fluctuationRatioText: nil,
                upstreamSampleCount: 0,
                downstreamSampleCount: 0,
                inspector: nil
            )
        }
        let unit = o2.signalKind == .voltage ? "V" : "λ"
        let signalKey = o2.signalKind == .voltage
            ? "analysis.engine.o2.signal.voltage"
            : "analysis.engine.o2.signal.equivalence_ratio"
        return OxygenSensorSection(
            isVisible: true,
            signalKindKey: signalKey,
            upstreamStdDevText: AnalysisMetricFormatter.optionalUnitText(o2.upstreamStandardDeviation, unit: unit, fractionDigits: 3),
            downstreamStdDevText: AnalysisMetricFormatter.optionalUnitText(o2.downstreamStandardDeviation, unit: unit, fractionDigits: 3),
            fluctuationRatioText: AnalysisMetricFormatter.fixedDecimal(o2.fluctuationRatio, fractionDigits: 2),
            upstreamSampleCount: o2.upstreamSampleCount,
            downstreamSampleCount: o2.downstreamSampleCount,
            inspector: AnalysisCalculationInspectorPresentation.build(from: o2.evidence, definitions: definitions)
        )
    }

    /// 空文字および空白のみを `nil` へ正規化します。
    ///
    /// 責務: 未入力エンジン型式を確実に非表示とします。
    private static func normalizedNonEmpty(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
