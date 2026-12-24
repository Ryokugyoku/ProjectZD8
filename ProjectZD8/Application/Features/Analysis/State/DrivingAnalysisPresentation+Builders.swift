import Foundation
import ZD8Domain

/// `DrivingAnalysisPresentation` の各セクション構築ヘルパーです。
extension DrivingAnalysisPresentation {
    /// 共通天候フィルタと WeatherKit 環境集計サマリーを構築します。
    ///
    /// 責務: 全 8 項目の気象集約値とフィルタ一致件数を整形します。
    static func buildWeatherContext(
        filter: AnalysisWorkspaceFilter,
        environment: AnalysisEnvironmentAggregate
    ) -> WeatherContextSummary {
        let humidityText = AnalysisMetricFormatter.percentText(environment.averageHumidityRatio)
        return WeatherContextSummary(
            appliedPeriod: filter.period,
            appliedPeriodKey: filter.period.localizationKey,
            appliedWeatherFilter: filter.weather,
            appliedWeatherFilterKey: filter.weather.localizationKey,
            matchedSessionCount: environment.matchedSessionCount,
            totalSnapshotCount: environment.totalSnapshotCount,
            averageTemperatureText: AnalysisMetricFormatter.optionalUnitText(environment.averageTemperatureCelsius, unit: "°C"),
            averageHumidityText: humidityText == "--" ? nil : humidityText,
            averagePressureText: AnalysisMetricFormatter.optionalUnitText(environment.averagePressureHectopascals, unit: "hPa", fractionDigits: 0),
            maxWindSpeedText: AnalysisMetricFormatter.optionalUnitText(environment.maximumWindSpeedMetersPerSecond, unit: "m/s"),
            maxPrecipitationText: AnalysisMetricFormatter.optionalUnitText(
                environment.maximumPrecipitationIntensityMillimetersPerHour,
                unit: "mm/h"
            ),
            precipitationSessionCount: environment.precipitationSessionCount,
            dominantConditionSymbolName: environment.dominantSymbolName
        )
    }

    /// シビアコンディション 5 観点の項目別定量分解セクションを構築します。
    ///
    /// 責務: 各項目の比率と補足を生成し、欠損項目（標高・気象不在等）は未取得として明示します。
    static func buildSevereConditionSection(
        _ breakdown: SevereConditionBreakdown,
        definitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> SevereConditionSection {
        let items: [SevereConditionItem] = [
            SevereConditionItem(
                id: .shortTrip,
                titleKey: "analysis.driving.severe.short_trip",
                ratio: breakdown.shortTripRatio,
                percentText: AnalysisMetricFormatter.percentText(breakdown.shortTripRatio, fractionDigits: 1),
                isAvailable: breakdown.shortTripRatio != nil,
                detailText: breakdown.eligibleDistanceSessionCount > 0
                    ? "\(breakdown.shortTripCount) / \(breakdown.eligibleDistanceSessionCount)"
                    : nil
            ),
            SevereConditionItem(
                id: .lowSpeed,
                titleKey: "analysis.driving.severe.low_speed",
                ratio: breakdown.lowSpeedRatio,
                percentText: AnalysisMetricFormatter.percentText(breakdown.lowSpeedRatio, fractionDigits: 1),
                isAvailable: breakdown.lowSpeedRatio != nil,
                detailText: breakdown.lowSpeedRatio != nil ? AnalysisMetricFormatter.durationText(breakdown.lowSpeedDurationSeconds) : nil
            ),
            SevereConditionItem(
                id: .highRPMOrLoad,
                titleKey: "analysis.driving.severe.high_rpm_or_load",
                ratio: breakdown.highRPMOrLoadRatio,
                percentText: AnalysisMetricFormatter.percentText(breakdown.highRPMOrLoadRatio, fractionDigits: 1),
                isAvailable: breakdown.highRPMOrLoadRatio != nil,
                detailText: nil
            ),
            SevereConditionItem(
                id: .uphillMountain,
                titleKey: "analysis.driving.severe.uphill_mountain",
                ratio: breakdown.uphillMountainRatio,
                percentText: AnalysisMetricFormatter.percentText(breakdown.uphillMountainRatio, fractionDigits: 1),
                isAvailable: breakdown.uphillMountainRatio != nil,
                detailText: breakdown.uphillMountainRatio != nil
                    ? AnalysisMetricFormatter.unitTextOrDash(breakdown.totalElevationGainMeters, unit: "m", fractionDigits: 0)
                    : nil
            ),
            SevereConditionItem(
                id: .adverseWeatherOrExtremeTemp,
                titleKey: "analysis.driving.severe.adverse_weather",
                ratio: breakdown.adverseWeatherOrExtremeTempRatio,
                percentText: AnalysisMetricFormatter.percentText(breakdown.adverseWeatherOrExtremeTempRatio, fractionDigits: 1),
                isAvailable: breakdown.adverseWeatherOrExtremeTempRatio != nil,
                detailText: severeWeatherDetailText(for: breakdown)
            )
        ]
        return SevereConditionSection(
            compositeRatio: breakdown.compositeSevereConditionRatio,
            compositePercentText: AnalysisMetricFormatter.percentText(breakdown.compositeSevereConditionRatio, fractionDigits: 1),
            totalElevationGainText: AnalysisMetricFormatter.unitTextOrDash(breakdown.totalElevationGainMeters, unit: "m", fractionDigits: 0),
            items: items,
            inspector: AnalysisCalculationInspectorPresentation.build(from: breakdown.evidence, definitions: definitions)
        )
    }

    /// 悪天候・極端気温の和集合該当件数と対象セッション数から補足テキストを生成します。
    ///
    /// 責務: 悪天候と極端気温が同一セッションで重複しても分子が母数を超えないよう和集合比率から件数を算出します。
    private static func severeWeatherDetailText(for breakdown: SevereConditionBreakdown) -> String? {
        let eligible = breakdown.eligibleWeatherSessionCount
        guard eligible > 0 else { return nil }
        let matched: Int
        if let ratio = breakdown.adverseWeatherOrExtremeTempRatio, ratio.isFinite {
            let derived = Int((ratio * Double(eligible)).rounded())
            matched = min(max(derived, 0), eligible)
        } else {
            matched = min(breakdown.adverseWeatherSessionCount + breakdown.extremeTemperatureSessionCount, eligible)
        }
        return "\(matched) / \(eligible)"
    }

    /// 理論燃費（`MAF × λ`）ウォーターフォールセクションを構築します。
    ///
    /// 責務: `01/10` MAF・`01/5E` 燃料流量非対応車では非表示とし、対応時は各負荷差分ステップを整形します。
    static func buildFuelWaterfallSection(
        _ waterfall: FuelEconomyWaterfallResult?,
        snapshot: AnalysisWorkspaceSnapshot
    ) -> FuelWaterfallSection {
        let supportsFuelPIDs = snapshot.supportsPID(service: 0x01, pid: 0x10)
            || snapshot.supportsPID(service: 0x01, pid: 0x5E)
        let isVisible = waterfall != nil || supportsFuelPIDs
        guard let waterfall else {
            return FuelWaterfallSection(
                isVisible: isVisible,
                hasData: false,
                baseTheoreticalText: nil,
                actualTheoreticalText: nil,
                steps: [],
                totalDistanceText: nil,
                totalFuelText: nil,
                usedMeasuredEquivalenceRatio: false,
                usedElevationData: false,
                usedWeatherData: false,
                assumptionNoticeKeys: [],
                inspector: nil
            )
        }
        let steps: [WaterfallStep] = [
            makeWaterfallStep(kind: .base, value: waterfall.baseTheoreticalKmPerL, isDelta: false),
            makeWaterfallStep(kind: .gradeImpact, value: waterfall.gradeImpactKmPerL, isDelta: true),
            makeWaterfallStep(kind: .weatherAeroImpact, value: waterfall.weatherAeroImpactKmPerL, isDelta: true),
            makeWaterfallStep(kind: .coldAndIdleImpact, value: waterfall.coldAndIdleImpactKmPerL, isDelta: true),
            makeWaterfallStep(kind: .actual, value: waterfall.actualTheoreticalKmPerL, isDelta: false)
        ]
        var notices: [String] = []
        if !waterfall.usedMeasuredEquivalenceRatio {
            notices.append("analysis.driving.fuel_waterfall.notice.lambda_assumed")
        }
        if !waterfall.usedElevationData {
            notices.append("analysis.driving.fuel_waterfall.notice.no_elevation")
        }
        if !waterfall.usedWeatherData {
            notices.append("analysis.driving.fuel_waterfall.notice.no_weather")
        }
        return FuelWaterfallSection(
            isVisible: true,
            hasData: true,
            baseTheoreticalText: AnalysisMetricFormatter.unitTextOrDash(waterfall.baseTheoreticalKmPerL, unit: "km/L"),
            actualTheoreticalText: AnalysisMetricFormatter.unitTextOrDash(waterfall.actualTheoreticalKmPerL, unit: "km/L"),
            steps: steps,
            totalDistanceText: AnalysisMetricFormatter.unitTextOrDash(waterfall.totalDistanceKilometers, unit: "km"),
            totalFuelText: AnalysisMetricFormatter.unitTextOrDash(waterfall.totalFuelConsumedLiters, unit: "L"),
            usedMeasuredEquivalenceRatio: waterfall.usedMeasuredEquivalenceRatio,
            usedElevationData: waterfall.usedElevationData,
            usedWeatherData: waterfall.usedWeatherData,
            assumptionNoticeKeys: notices,
            inspector: AnalysisCalculationInspectorPresentation.build(from: waterfall.evidence, definitions: snapshot.resolvedDefinitions)
        )
    }

    /// ウォーターフォール 1 ステップ分の表示項目を生成します。
    ///
    /// 責務: 絶対値（ベース/実測）と符号付き差分値（負荷項目）を切り分けて整形します。
    private static func makeWaterfallStep(
        kind: WaterfallStep.Kind,
        value: Double,
        isDelta: Bool
    ) -> WaterfallStep {
        let titleKey = "analysis.driving.fuel_waterfall.step.\(kind.rawValue)"
        let formatted = isDelta
            ? (AnalysisMetricFormatter.signedUnitText(value, unit: "km/L") ?? "--")
            : AnalysisMetricFormatter.unitTextOrDash(value, unit: "km/L")
        return WaterfallStep(
            id: kind,
            titleKey: titleKey,
            valueKmPerL: value,
            formattedValueText: formatted,
            isPositiveOrNeutral: value >= 0
        )
    }

    /// 運転スタイルセクションを構築します。
    ///
    /// 責務: 急加減速・定速巡航・高回転多用度・アイドリング・車速統計と `ⓘ` 根拠を整形します。
    static func buildDrivingStyleSection(
        _ style: DrivingStyleProfile,
        definitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> DrivingStyleSection {
        DrivingStyleSection(
            harshAccelerationCount: style.harshAccelerationCount,
            harshBrakingCount: style.harshBrakingCount,
            harshAccelerationPer100KmText: AnalysisMetricFormatter.optionalUnitText(style.harshAccelerationPer100Km, unit: "/100km"),
            harshBrakingPer100KmText: AnalysisMetricFormatter.optionalUnitText(style.harshBrakingPer100Km, unit: "/100km"),
            steadyCruiseRatio: style.steadyCruiseRatio,
            steadyCruisePercentText: AnalysisMetricFormatter.percentText(style.steadyCruiseRatio, fractionDigits: 1),
            steadyCruiseDurationText: AnalysisMetricFormatter.durationText(style.steadyCruiseDurationSeconds),
            highRPMUsageRatio: style.highRPMUsageRatio,
            highRPMPercentText: AnalysisMetricFormatter.percentText(style.highRPMUsageRatio, fractionDigits: 1),
            averageDrivingRPMText: AnalysisMetricFormatter.optionalUnitText(style.averageDrivingRPM, unit: "rpm", fractionDigits: 0),
            p95DrivingRPMText: AnalysisMetricFormatter.optionalUnitText(style.p95DrivingRPM, unit: "rpm", fractionDigits: 0),
            idleDurationText: AnalysisMetricFormatter.durationText(style.idleDurationSeconds),
            idleRatio: style.idleRatio,
            idlePercentText: AnalysisMetricFormatter.percentText(style.idleRatio, fractionDigits: 1),
            averageSpeedText: AnalysisMetricFormatter.optionalUnitText(style.averageSpeedKilometersPerHour, unit: "km/h"),
            maximumSpeedText: AnalysisMetricFormatter.optionalUnitText(style.maximumSpeedKilometersPerHour, unit: "km/h"),
            inspector: AnalysisCalculationInspectorPresentation.build(from: style.evidence, definitions: definitions)
        )
    }

    /// 交通規制横断集計セクションと算出根拠 `ⓘ` インスペクターを構築します。
    ///
    /// 責務: 制限速度順守率・一時停止集計・`.removed` セッション除外注記を整形します。
    static func buildRoadRegulationSection(
        _ summary: AnalysisRoadRegulationSummary,
        definitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> RoadRegulationSection {
        let excludedNoticeKey = summary.excludedRemovedSessionCount > 0
            ? "analysis.driving.road_regulation.excluded_removed_notice"
            : nil
        var limitations = [
            "GPS 測位精度・地図データセットの収録範囲および取得時点の交通規制情報に基づく客観的照合集計です。"
        ]
        if summary.excludedRemovedSessionCount > 0 {
            limitations.append("ローカル Raw ログが未保持（.removed）の \(summary.excludedRemovedSessionCount) セッションは車速未取得のため集計から除外されています。")
        }
        let descriptor = CalculationEvidenceDescriptor(
            title: "analysis.driving.road_regulation.evidence.title",
            usedPIDs: [
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x0D), label: "obd.pid.01.0D.name")
            ],
            usedWeatherMetrics: [],
            extractionConditions: [
                "有効な交通規制データセットと走行 GPS 軌跡・車速 (01/0D) が揃ったセッションのみ集計",
                "ローカル Raw 未保持（.removed）セッションおよび軌跡なしセッションは母数から除外"
            ],
            formulaExpression: "compliance_rate = compliant_count / (compliant_count + exceeded_count)",
            referenceThresholds: [
                .init(label: "対象照合済みセッション数", valueText: "\(summary.evaluatedSessionCount) 件")
            ],
            sampleCount: summary.speedLimitTotalCount + summary.stopTotalCount + summary.oneWayTotalCount,
            limitations: limitations
        )
        return RoadRegulationSection(
            hasActiveDatasets: summary.hasActiveDatasets,
            evaluatedSessionCount: summary.evaluatedSessionCount,
            excludedRemovedSessionCount: summary.excludedRemovedSessionCount,
            excludedRemovedNoticeKey: excludedNoticeKey,
            noTrackSessionCount: summary.noTrackSessionCount,
            noRegulationDataSessionCount: summary.noRegulationDataSessionCount,
            speedLimitComplianceRate: summary.speedLimitComplianceRate,
            speedLimitComplianceText: AnalysisMetricFormatter.percentText(summary.speedLimitComplianceRate, fractionDigits: 1),
            speedLimitCompliantCount: summary.speedLimitCompliantCount,
            speedLimitExceededCount: summary.speedLimitExceededCount,
            speedLimitTotalCount: summary.speedLimitTotalCount,
            stopComplianceRate: summary.stopComplianceRate,
            stopComplianceText: AnalysisMetricFormatter.percentText(summary.stopComplianceRate, fractionDigits: 1),
            stopCompliantCount: summary.stopCompliantCount,
            stopNotStoppedCount: summary.stopNotStoppedCount,
            stopTotalCount: summary.stopTotalCount,
            oneWayCompliantCount: summary.oneWayCompliantCount,
            oneWayPossibleIssueCount: summary.oneWayPossibleIssueCount,
            oneWayTotalCount: summary.oneWayTotalCount,
            slowDownTotalCount: summary.slowDownTotalCount,
            inspector: AnalysisCalculationInspectorPresentation.build(from: descriptor, definitions: definitions)
        )
    }
}
