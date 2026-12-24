import Foundation
import ZD8Domain

/// 第 2 層「駆動・ミッション解析（#15）」の iOS / macOS 共通表示データを構築する純粋プレゼンテーションモデルです。
nonisolated struct DrivetrainAnalysisPresentation: Equatable, Sendable {
    /// 有段/CVT 自動判定と手動設定状態セクションです。
    nonisolated struct TransmissionModeSection: Equatable, Sendable {
        /// ユーザーが選択した判定モード（`.auto` / `.stepped` / `.cvt`）です。
        let requestedMode: TransmissionKindSelection
        /// 選択モードのローカライズキーです。
        let requestedModeKey: String
        /// 最終的に解析へ適用された種別（`.stepped` / `.cvt`）です。
        let effectiveKind: TransmissionKindSelection
        /// 適用種別のローカライズキーです。
        let effectiveKindKey: String
        /// 自動判定時に十分な分布根拠が得られたかを示します。
        let isClassificationConfident: Bool
        /// 判定根拠ステータスキーです。
        let classificationStatusKey: String
        /// 手動設定済みのトランスミッション設定です。
        let configuredProfile: TransmissionAnalysisProfile?
        /// 設定ギア比の連結表示（例: `"3.626 / 2.188 / 1.541"`）です。未設定時は `nil`。
        let configuredGearRatiosText: String?
        /// ファイナルギア比の表示文字列です。
        let configuredFinalDriveText: String?
        /// タイヤ外周長の表示文字列です。
        let configuredTireCircumferenceText: String?
        /// 0.5 秒有効走行ウィンドウ件数です。
        let validDrivingWindowCount: Int
        /// 有効走行の総計測時間文字列です。
        let validDrivingDurationText: String
        /// 設定保存中かを示します。
        let isSavingPreferences: Bool
        /// 設定保存失敗エラーキーです。
        let preferencesFailureKey: String?
        /// 算出根拠 `ⓘ` インスペクターです。
        let inspector: AnalysisCalculationInspectorPresentation
    }

    /// 有段ギア段別サマリー 1 段分の表示行モデルです。
    nonisolated struct GearRow: Equatable, Identifiable, Sendable {
        /// `Identifiable` 用のギア段数です。
        let id: Int
        /// ギア段数（1 始まり）です。
        let gearNumber: Int
        /// 段数表示文字列（例: `"1st"`, `"2nd"`, `"3rd"`, `"4th"`）です。
        let gearLabel: String
        /// 基準比または自動クラスタ代表比の文字列です。
        let referenceRatioText: String
        /// ユーザー設定ギア比に基づく表示かを示します。
        let isConfiguredGearRatio: Bool
        /// 累積滞在時間文字列です。
        let durationText: String
        /// 滞在比率（0.0...1.0）です。
        let usageRatio: Double
        /// 滞在比率の百分率文字列です。
        let usagePercentText: String
        /// 平均回転数文字列です。
        let averageRPMText: String
        /// 回転数レンジ文字列（例: `"1400 - 4200 rpm"`）です。
        let rpmRangeText: String
        /// 0.5 秒ウィンドウ件数です。
        let windowCount: Int
    }

    /// 有段ミッション集計セクションです。
    nonisolated struct SteppedSection: Equatable, Sendable {
        /// ギア段割り当て基準（設定ギア比 / 自動クラスタ）です。
        let ratioSource: DrivetrainSteppedAnalysisResult.RatioSource
        /// 割り当て基準のローカライズキーです。
        let ratioSourceKey: String
        /// 検出された確定シフト回数です。
        let totalShiftCount: Int
        /// 1 分あたりシフト回数文字列です。
        let shiftsPerMinuteText: String?
        /// 段数昇順のギア別集計行一覧です。
        let gearRows: [GearRow]
        /// 算出根拠 `ⓘ` インスペクターです。
        let inspector: AnalysisCalculationInspectorPresentation
    }

    /// CVT 定速巡航回転数ドリフト表示モデルです。
    nonisolated struct CruiseDriftView: Equatable, Sendable {
        /// 対象速度帯文字列（例: `"60 - 70 km/h"`）です。
        let speedBandText: String
        /// 定速巡航ウィンドウ数です。
        let sampleCount: Int
        /// 最新セッション中央値回転数文字列です。
        let currentMedianRPMText: String
        /// 過去参照セッション中央値回転数文字列です。
        let previousMedianRPMText: String?
        /// 過去参照セッションとの差分回転数文字列です。
        let previousDeltaRPMText: String?
        /// セッション内後半−前半差分回転数文字列です。
        let intraSessionDeltaRPMText: String?
        /// セッション内経時傾き文字列（rpm/h）です。
        let intraSessionSlopeText: String?
        /// ドリフト観測傾向のローカライズキーです。
        let observationKey: String
    }

    /// CVT 連続レシオ・張り付き・巡航ドリフト集計セクションです。
    nonisolated struct CVTSection: Equatable, Sendable {
        /// 連続レシオの単位種別です。
        let ratioUnitKind: DrivetrainCVTAnalysisResult.RatioUnitKind
        /// レシオ単位ラベルのローカライズキーです。
        let ratioUnitKey: String
        /// 最小レシオ文字列です。
        let minimumRatioText: String
        /// 最大レシオ文字列です。
        let maximumRatioText: String
        /// 中央値レシオ文字列です。
        let medianRatioText: String
        /// レシオ張り付き滞在比率（0.0...1.0）です。
        let ratioStickingRatio: Double
        /// レシオ張り付き滞在比率の百分率文字列です。
        let ratioStickingPercentText: String
        /// レシオ張り付き累積時間文字列です。
        let ratioStickingDurationText: String
        /// 張り付き状態ラベルのローカライズキーです。
        let stickingStatusKey: String
        /// 定速巡航回転数ドリフト表示データです。
        let cruiseDrift: CruiseDriftView?
        /// 算出根拠 `ⓘ` インスペクターです。
        let inspector: AnalysisCalculationInspectorPresentation
    }

    /// 電スロ追従応答セクションです。
    nonisolated struct ThrottleResponseSection: Equatable, Sendable {
        /// ペダル・スロットル PID 対応またはデータ有無による表示可否です。
        let isVisible: Bool
        /// 有効データが 1 件以上存在するかを示します。
        let hasData: Bool
        /// 平均追従遅延文字列（秒）です。
        let averageLagText: String?
        /// 追従比（中央値）文字列です。
        let medianTrackingRatioText: String?
        /// 最大アクセルペダル開度文字列です。
        let peakPedalPercentText: String?
        /// 最大スロットル開度文字列です。
        let peakThrottlePercentText: String?
        /// 踏み込みステップ検出回数です。
        let stepEventCount: Int
        /// 有効ペアサンプル件数です。
        let sampleCount: Int
        /// 算出根拠 `ⓘ` インスペクターです。
        let inspector: AnalysisCalculationInspectorPresentation?
    }

    /// AT 油温（`0x21/0x17`）Capability 駆動セクションです。
    nonisolated struct ATFTemperatureSection: Equatable, Sendable {
        /// `21/17` 対応または実測データ存在時のみ `true` です（非対応車では完全非表示）。
        let isVisible: Bool
        /// 有効サンプルが存在するかを示します。
        let hasData: Bool
        /// 最高 AT 油温文字列です。
        let maxTemperatureText: String?
        /// 平均 AT 油温文字列です。
        let averageTemperatureText: String?
        /// 最低 AT 油温文字列です。
        let minTemperatureText: String?
        /// 高温度帯しきい値文字列です。
        let highThresholdText: String?
        /// 高温度帯滞在時間文字列です。
        let highDurationText: String?
        /// 高温度帯滞在比率（0.0...1.0）です。
        let highTemperatureRatio: Double?
        /// 高温度帯滞在比率の百分率文字列です。
        let highTemperaturePercentText: String?
        /// 実測サンプル件数です。
        let sampleCount: Int
        /// 算出根拠 `ⓘ` インスペクターです。
        let inspector: AnalysisCalculationInspectorPresentation?
    }

    private static let pedalPIDs: [(UInt8, UInt16)] = [(0x01, 0x49), (0x01, 0x5A), (0x01, 0x4A), (0x01, 0x4B)]
    private static let throttlePIDs: [(UInt8, UInt16)] = [(0x01, 0x11), (0x01, 0x45), (0x01, 0x4C), (0x01, 0x47), (0x01, 0x48)]

    /// 解析対象セッション件数です。
    let sessionCount: Int
    /// 有段/CVT 判定と手動設定状態です。
    let transmissionModeSection: TransmissionModeSection
    /// 有段モード結果です（CVT 適用時は `nil`）。
    let steppedSection: SteppedSection?
    /// CVT モード結果です（有段適用時は `nil`）。
    let cvtSection: CVTSection?
    /// 電スロ追従応答セクションです。
    let throttleResponseSection: ThrottleResponseSection
    /// AT 油温 Capability 駆動セクションです。
    let atfTemperatureSection: ATFTemperatureSection
    /// 駆動・ミッション系に厳密分離された整備ケア・履歴セクションです。
    let maintenanceSection: AnalysisMaintenanceCarePresentation.DomainSection

    /// `AnalysisWorkspaceState` から駆動・ミッション詳細表示データを構築します。
    ///
    /// 責務: スナップショット・車両プロフィール・設定保存状態を統合します。
    static func build(from state: AnalysisWorkspaceState) -> DrivetrainAnalysisPresentation? {
        guard let snapshot = state.snapshot else { return nil }
        return build(
            from: snapshot,
            vehicleProfile: state.vehicleProfile,
            isSavingPreferences: state.isSavingPreferences,
            preferencesFailureKey: state.preferencesFailureKey
        )
    }

    /// `AnalysisWorkspaceSnapshot` から駆動・ミッション詳細表示データを構築します。
    ///
    /// 責務: 0.5 秒ギア段/CVT 集計・電スロ・`0x21/0x17` AT 油温 Capability 判定・駆動系整備分離を生成します。
    static func build(
        from snapshot: AnalysisWorkspaceSnapshot,
        vehicleProfile: VehicleProfile?,
        isSavingPreferences: Bool = false,
        preferencesFailureKey: String? = nil
    ) -> DrivetrainAnalysisPresentation {
        let drivetrain = snapshot.drivetrain
        let defs = snapshot.resolvedDefinitions
        let modeSection = buildModeSection(
            drivetrain: drivetrain,
            configuredProfile: vehicleProfile?.analysisPreferences?.transmissionProfile,
            isSavingPreferences: isSavingPreferences,
            preferencesFailureKey: preferencesFailureKey,
            definitions: defs
        )
        let stepped = drivetrain.steppedResult.map { buildSteppedSection(from: $0, definitions: defs) }
        let cvt = drivetrain.cvtResult.map { buildCVTSection(from: $0, definitions: defs) }
        let throttle = buildThrottleSection(drivetrain.throttleResponse, snapshot: snapshot)
        let atf = buildATFSection(drivetrain.atfTemperature, snapshot: snapshot)
        let maintenance = AnalysisMaintenanceCarePresentation.domainSection(
            for: .drivetrain,
            from: snapshot.maintenanceSummary
        )
        return DrivetrainAnalysisPresentation(
            sessionCount: drivetrain.sessionCount,
            transmissionModeSection: modeSection,
            steppedSection: stepped,
            cvtSection: cvt,
            throttleResponseSection: throttle,
            atfTemperatureSection: atf,
            maintenanceSection: maintenance
        )
    }

    /// 有段/CVT 判定および手動設定表示セクションを構築します。
    ///
    /// 責務: 自動判定の確信度と設定ギア比/ファイナル比/タイヤ外周長を整形します。
    private static func buildModeSection(
        drivetrain: DrivetrainAnalysisResult,
        configuredProfile: TransmissionAnalysisProfile?,
        isSavingPreferences: Bool,
        preferencesFailureKey: String?,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> TransmissionModeSection {
        let ratiosText: String? = if let ratios = configuredProfile?.gearRatios, !ratios.isEmpty {
            ratios.map { AnalysisMetricFormatter.fixedDecimal($0, fractionDigits: 3) }.joined(separator: " / ")
        } else {
            nil
        }
        let statusKey = drivetrain.requestedMode != .auto
            ? "analysis.drivetrain.classification.manual_override"
            : (drivetrain.isClassificationConfident
                ? "analysis.drivetrain.classification.auto_confident"
                : "analysis.drivetrain.classification.auto_tentative")
        return TransmissionModeSection(
            requestedMode: drivetrain.requestedMode,
            requestedModeKey: drivetrain.requestedMode.localizationKey,
            effectiveKind: drivetrain.effectiveTransmissionKind,
            effectiveKindKey: drivetrain.effectiveTransmissionKind.localizationKey,
            isClassificationConfident: drivetrain.isClassificationConfident,
            classificationStatusKey: statusKey,
            configuredProfile: configuredProfile,
            configuredGearRatiosText: ratiosText,
            configuredFinalDriveText: configuredProfile?.finalDriveRatio.map {
                AnalysisMetricFormatter.fixedDecimal($0, fractionDigits: 3)
            },
            configuredTireCircumferenceText: AnalysisMetricFormatter.optionalUnitText(
                configuredProfile?.tireCircumferenceMeters,
                unit: "m",
                fractionDigits: 3
            ),
            validDrivingWindowCount: drivetrain.validDrivingWindowCount,
            validDrivingDurationText: AnalysisMetricFormatter.durationText(drivetrain.validDrivingDurationSeconds),
            isSavingPreferences: isSavingPreferences,
            preferencesFailureKey: preferencesFailureKey,
            inspector: AnalysisCalculationInspectorPresentation.build(from: drivetrain.classificationEvidence, definitions: definitions)
        )
    }

    /// 有段トランスミッション集計セクションを構築します。
    ///
    /// 責務: 各ギア段の滞在時間・比率・回転数レンジを段数昇順で整形します。
    private static func buildSteppedSection(
        from result: DrivetrainSteppedAnalysisResult,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> SteppedSection {
        let ratioSourceKey = result.ratioSource == .configuredGearRatios
            ? "analysis.drivetrain.stepped.source.configured"
            : "analysis.drivetrain.stepped.source.clustered"
        let rows = result.gearSummaries.map { summary in
            let minRPM = AnalysisMetricFormatter.fixedDecimal(summary.minimumRPM, fractionDigits: 0)
            let maxRPM = AnalysisMetricFormatter.fixedDecimal(summary.maximumRPM, fractionDigits: 0)
            return GearRow(
                id: summary.gearNumber,
                gearNumber: summary.gearNumber,
                gearLabel: ordinalGearLabel(summary.gearNumber),
                referenceRatioText: AnalysisMetricFormatter.fixedDecimal(summary.referenceRatio, fractionDigits: 2),
                isConfiguredGearRatio: summary.isConfiguredGearRatio,
                durationText: AnalysisMetricFormatter.durationText(summary.durationSeconds),
                usageRatio: summary.usageRatio,
                usagePercentText: AnalysisMetricFormatter.percentText(summary.usageRatio, fractionDigits: 1),
                averageRPMText: AnalysisMetricFormatter.unitTextOrDash(summary.averageRPM, unit: "rpm", fractionDigits: 0),
                rpmRangeText: "\(minRPM) - \(maxRPM) rpm",
                windowCount: summary.windowCount
            )
        }
        return SteppedSection(
            ratioSource: result.ratioSource,
            ratioSourceKey: ratioSourceKey,
            totalShiftCount: result.totalShiftCount,
            shiftsPerMinuteText: AnalysisMetricFormatter.optionalUnitText(result.shiftsPerMinute, unit: "/min", fractionDigits: 1),
            gearRows: rows,
            inspector: AnalysisCalculationInspectorPresentation.build(from: result.evidence, definitions: definitions)
        )
    }

    /// CVT 連続レシオ・張り付き・巡航ドリフトセクションを構築します。
    ///
    /// 責務: 張り付き比率と定速巡航回転数ドリフトの客観的観察指標を整形します。
    private static func buildCVTSection(
        from result: DrivetrainCVTAnalysisResult,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> CVTSection {
        let unitKey = result.ratioUnitKind == .effectiveTransmissionRatio
            ? "analysis.drivetrain.cvt.unit.effective_ratio"
            : "analysis.drivetrain.cvt.unit.speed_per_1000rpm"
        let stickingKey = result.ratioStickingRatio >= 0.25
            ? "analysis.drivetrain.cvt.sticking_elevated"
            : "analysis.drivetrain.cvt.sticking_stable"
        return CVTSection(
            ratioUnitKind: result.ratioUnitKind,
            ratioUnitKey: unitKey,
            minimumRatioText: AnalysisMetricFormatter.fixedDecimal(result.minimumRatio, fractionDigits: 2),
            maximumRatioText: AnalysisMetricFormatter.fixedDecimal(result.maximumRatio, fractionDigits: 2),
            medianRatioText: AnalysisMetricFormatter.fixedDecimal(result.medianRatio, fractionDigits: 2),
            ratioStickingRatio: result.ratioStickingRatio,
            ratioStickingPercentText: AnalysisMetricFormatter.percentText(result.ratioStickingRatio, fractionDigits: 1),
            ratioStickingDurationText: AnalysisMetricFormatter.durationText(result.ratioStickingDurationSeconds),
            stickingStatusKey: stickingKey,
            cruiseDrift: result.cruiseRPMDrift.map(makeCruiseDriftView(from:)),
            inspector: AnalysisCalculationInspectorPresentation.build(from: result.evidence, definitions: definitions)
        )
    }

    /// 巡航回転数ドリフト観測値を表示モデルへ変換します。
    ///
    /// 責務: 同一速度帯での前回比較およびセッション内経時変化を整形します。
    private static func makeCruiseDriftView(from drift: DrivetrainCVTAnalysisResult.CruiseRPMDrift) -> CruiseDriftView {
        let lower = AnalysisMetricFormatter.fixedDecimal(drift.speedBandLowerKmh, fractionDigits: 0)
        let upper = AnalysisMetricFormatter.fixedDecimal(drift.speedBandUpperKmh, fractionDigits: 0)
        let hasNotableDelta = abs(drift.previousComparisonDeltaRPM ?? 0) >= 150.0
            || abs(drift.intraSessionDeltaRPM ?? 0) >= 150.0
        let observationKey = hasNotableDelta
            ? "analysis.drivetrain.cvt.drift_notable"
            : "analysis.drivetrain.cvt.drift_stable"
        return CruiseDriftView(
            speedBandText: "\(lower) - \(upper) km/h",
            sampleCount: drift.sampleCount,
            currentMedianRPMText: AnalysisMetricFormatter.unitTextOrDash(drift.currentMedianRPM, unit: "rpm", fractionDigits: 0),
            previousMedianRPMText: AnalysisMetricFormatter.optionalUnitText(drift.previousMedianRPM, unit: "rpm", fractionDigits: 0),
            previousDeltaRPMText: AnalysisMetricFormatter.signedUnitText(drift.previousComparisonDeltaRPM, unit: "rpm", fractionDigits: 0),
            intraSessionDeltaRPMText: AnalysisMetricFormatter.signedUnitText(drift.intraSessionDeltaRPM, unit: "rpm", fractionDigits: 0),
            intraSessionSlopeText: AnalysisMetricFormatter.signedUnitText(drift.intraSessionSlopeRPMPerHour, unit: "rpm/h", fractionDigits: 1),
            observationKey: observationKey
        )
    }

    /// 電スロ追従応答セクションを構築します。
    ///
    /// 責務: ペダル/スロットル PID 対応時のみ表示し、追従遅延・追従比・ピーク開度を整形します。
    private static func buildThrottleSection(
        _ throttle: ElectronicThrottleResponseSummary?,
        snapshot: AnalysisWorkspaceSnapshot
    ) -> ThrottleResponseSection {
        let supportsPedal = pedalPIDs.contains { snapshot.supportsPID(service: $0.0, pid: $0.1) }
        let supportsThrottle = throttlePIDs.contains { snapshot.supportsPID(service: $0.0, pid: $0.1) }
        let isVisible = throttle != nil || (supportsPedal && supportsThrottle)
        guard let throttle else {
            return ThrottleResponseSection(
                isVisible: isVisible,
                hasData: false,
                averageLagText: nil,
                medianTrackingRatioText: nil,
                peakPedalPercentText: nil,
                peakThrottlePercentText: nil,
                stepEventCount: 0,
                sampleCount: 0,
                inspector: nil
            )
        }
        return ThrottleResponseSection(
            isVisible: true,
            hasData: throttle.sampleCount > 0,
            averageLagText: AnalysisMetricFormatter.optionalUnitText(throttle.averageResponseLagSeconds, unit: "s", fractionDigits: 2),
            medianTrackingRatioText: AnalysisMetricFormatter.optionalUnitText(throttle.medianThrottleToPedalRatio, unit: "x", fractionDigits: 2),
            peakPedalPercentText: AnalysisMetricFormatter.optionalUnitText(throttle.peakPedalPercent, unit: "%", fractionDigits: 1),
            peakThrottlePercentText: AnalysisMetricFormatter.optionalUnitText(throttle.peakThrottlePercent, unit: "%", fractionDigits: 1),
            stepEventCount: throttle.stepEventCount,
            sampleCount: throttle.sampleCount,
            inspector: AnalysisCalculationInspectorPresentation.build(from: throttle.evidence, definitions: snapshot.resolvedDefinitions)
        )
    }

    /// AT 油温（`0x21/0x17`）Capability 駆動セクションを構築します。
    ///
    /// 責務: `21/17` 非対応車両では確実に非表示とし、対応時のみ温度統計を整形します。
    private static func buildATFSection(
        _ atf: ATFTemperatureSummary?,
        snapshot: AnalysisWorkspaceSnapshot
    ) -> ATFTemperatureSection {
        let isVisible = atf != nil
            || snapshot.supportsPID(service: 0x21, pid: 0x17)
            || snapshot.supportsCanonicalMetric(.atFluidTemperature)
        guard let atf else {
            return ATFTemperatureSection(
                isVisible: isVisible,
                hasData: false,
                maxTemperatureText: nil,
                averageTemperatureText: nil,
                minTemperatureText: nil,
                highThresholdText: nil,
                highDurationText: nil,
                highTemperatureRatio: nil,
                highTemperaturePercentText: nil,
                sampleCount: 0,
                inspector: nil
            )
        }
        return ATFTemperatureSection(
            isVisible: true,
            hasData: atf.sampleCount > 0,
            maxTemperatureText: AnalysisMetricFormatter.optionalUnitText(atf.maxTemperatureCelsius, unit: "°C"),
            averageTemperatureText: AnalysisMetricFormatter.optionalUnitText(atf.averageTemperatureCelsius, unit: "°C"),
            minTemperatureText: AnalysisMetricFormatter.optionalUnitText(atf.minimumTemperatureCelsius, unit: "°C"),
            highThresholdText: AnalysisMetricFormatter.optionalUnitText(atf.highTemperatureThresholdCelsius, unit: "°C", fractionDigits: 0),
            highDurationText: AnalysisMetricFormatter.durationText(atf.highTemperatureDurationSeconds),
            highTemperatureRatio: atf.highTemperatureRatio,
            highTemperaturePercentText: AnalysisMetricFormatter.percentText(atf.highTemperatureRatio, fractionDigits: 1),
            sampleCount: atf.sampleCount,
            inspector: AnalysisCalculationInspectorPresentation.build(from: atf.evidence, definitions: snapshot.resolvedDefinitions)
        )
    }

    /// ギア段番号から英語序数表記（`1st`, `2nd`, `3rd`, `4th`...）を生成します。
    ///
    /// 責務: グラフおよびギア別テーブル用の簡潔な段数ラベルを返します。
    private static func ordinalGearLabel(_ gear: Int) -> String {
        switch gear {
        case 1: "1st"
        case 2: "2nd"
        case 3: "3rd"
        default: "\(gear)th"
        }
    }
}
