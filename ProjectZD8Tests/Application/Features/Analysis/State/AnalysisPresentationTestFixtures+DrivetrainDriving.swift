import Foundation
@testable import ProjectZD8
import ZD8Domain

/// `AnalysisPresentationTestFixtures` 向けの駆動・走行・環境・交通規制ファクトリです。
extension AnalysisPresentationTestFixtures {
    /// テスト用 `DrivetrainAnalysisResult` を生成します。
    ///
    /// 責務: 有段・CVT・電スロ・AT 油温の有無を切り替えられます。
    static func makeDrivetrainResult(
        kind: TransmissionKindSelection = .stepped,
        hasThrottle: Bool = true,
        hasATF: Bool = true
    ) -> DrivetrainAnalysisResult {
        let evidence = CalculationEvidenceDescriptor(
            title: "analysis.drivetrain.classification.evidence.title",
            usedPIDs: [
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x0C), label: "obd.pid.01.0C.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x0D), label: "obd.pid.01.0D.name")
            ],
            formulaExpression: "log_ratio = ln((speed_kmh / rpm) * 1000)",
            sampleCount: 120
        )
        return DrivetrainAnalysisResult(
            requestedMode: kind,
            effectiveTransmissionKind: kind,
            isClassificationConfident: true,
            sessionCount: 3,
            validDrivingWindowCount: 120,
            validDrivingDurationSeconds: 60,
            steppedResult: kind == .stepped ? makeSteppedDrivetrain() : nil,
            cvtResult: kind == .cvt ? makeCVTDrivetrain() : nil,
            throttleResponse: hasThrottle ? makeThrottleSummary() : nil,
            atfTemperature: hasATF ? makeATFSummary() : nil,
            classificationEvidence: evidence
        )
    }

    private static func makeSteppedDrivetrain() -> DrivetrainSteppedAnalysisResult {
        DrivetrainSteppedAnalysisResult(
            gearSummaries: [
                .init(
                    gearNumber: 1,
                    referenceRatio: 3.626,
                    isConfiguredGearRatio: true,
                    durationSeconds: 120,
                    usageRatio: 0.25,
                    averageRPM: 2_800,
                    minimumRPM: 1_200,
                    maximumRPM: 5_200,
                    windowCount: 240
                ),
                .init(
                    gearNumber: 3,
                    referenceRatio: 1.541,
                    isConfiguredGearRatio: true,
                    durationSeconds: 360,
                    usageRatio: 0.75,
                    averageRPM: 2_200,
                    minimumRPM: 1_600,
                    maximumRPM: 3_900,
                    windowCount: 720
                )
            ],
            totalShiftCount: 28,
            shiftsPerMinute: 3.5,
            ratioSource: .configuredGearRatios,
            evidence: CalculationEvidenceDescriptor(
                title: "analysis.drivetrain.stepped.evidence.title",
                formulaExpression: "gear_ratio = (rpm * 60 * tire_circ) / (speed_kmh * 1000 * final_drive)",
                sampleCount: 960
            )
        )
    }

    private static func makeCVTDrivetrain() -> DrivetrainCVTAnalysisResult {
        DrivetrainCVTAnalysisResult(
            minimumRatio: 14.5,
            maximumRatio: 38.2,
            medianRatio: 26.4,
            ratioUnitKind: .speedPer1000RPM,
            ratioStickingRatio: 0.12,
            ratioStickingDurationSeconds: 90,
            cruiseRPMDrift: .init(
                speedBandLowerKmh: 60,
                speedBandUpperKmh: 70,
                sampleCount: 30,
                currentMedianRPM: 1_920,
                previousMedianRPM: 1_750,
                previousComparisonDeltaRPM: 170,
                intraSessionDeltaRPM: 40,
                intraSessionSlopeRPMPerHour: 25
            ),
            evidence: CalculationEvidenceDescriptor(
                title: "analysis.drivetrain.cvt.evidence.title",
                formulaExpression: "speed_per_1000rpm = (speed_kmh / rpm) * 1000",
                sampleCount: 120
            )
        )
    }

    private static func makeThrottleSummary() -> ElectronicThrottleResponseSummary {
        ElectronicThrottleResponseSummary(
            averageResponseLagSeconds: 0.16,
            medianThrottleToPedalRatio: 0.94,
            peakPedalPercent: 78.5,
            peakThrottlePercent: 82.0,
            stepEventCount: 8,
            sampleCount: 100,
            evidence: CalculationEvidenceDescriptor(
                title: "analysis.drivetrain.throttle.evidence.title",
                formulaExpression: "ratio = median(throttle_% / pedal_%)",
                sampleCount: 100
            )
        )
    }

    private static func makeATFSummary() -> ATFTemperatureSummary {
        ATFTemperatureSummary(
            maxTemperatureCelsius: 102.5,
            averageTemperatureCelsius: 84.0,
            minimumTemperatureCelsius: 62.0,
            highTemperatureThresholdCelsius: 110.0,
            highTemperatureDurationSeconds: 0,
            highTemperatureRatio: 0,
            sampleCount: 60,
            evidence: CalculationEvidenceDescriptor(
                title: "analysis.drivetrain.atf.evidence.title",
                formulaExpression: "high_ratio = sum(dt | temp >= threshold) / sum(dt)",
                sampleCount: 60
            )
        )
    }

    /// テスト用 `DrivingBehaviorAnalysisResult` を生成します。
    ///
    /// 責務: シビアコンディション・ウォーターフォール・運転スタイルを生成します。
    static func makeDrivingResult(hasWaterfall: Bool = true) -> DrivingBehaviorAnalysisResult {
        let severe = SevereConditionBreakdown(
            shortTripRatio: 0.25,
            shortTripCount: 1,
            eligibleDistanceSessionCount: 4,
            lowSpeedRatio: 0.30,
            lowSpeedDurationSeconds: 540,
            highRPMOrLoadRatio: 0.15,
            highRPMRatio: 0.10,
            highLoadRatio: 0.12,
            uphillMountainRatio: 0.20,
            totalElevationGainMeters: 420,
            adverseWeatherOrExtremeTempRatio: 0.25,
            adverseWeatherSessionCount: 1,
            extremeTemperatureSessionCount: 0,
            eligibleWeatherSessionCount: 4,
            compositeSevereConditionRatio: 0.23,
            evidence: CalculationEvidenceDescriptor(
                title: "analysis.driving.severe_condition.evidence.title",
                formulaExpression: "composite_ratio = mean(available_condition_ratios)",
                sampleCount: 80
            )
        )
        let waterfall: FuelEconomyWaterfallResult? = hasWaterfall
            ? .init(
                baseTheoreticalKmPerL: 14.8,
                actualTheoreticalKmPerL: 12.1,
                gradeImpactKmPerL: -1.1,
                weatherAeroImpactKmPerL: -0.9,
                coldAndIdleImpactKmPerL: -0.7,
                totalDistanceKilometers: 120.5,
                totalFuelConsumedLiters: 9.95,
                usedMeasuredEquivalenceRatio: true,
                usedElevationData: true,
                usedWeatherData: true,
                evidence: CalculationEvidenceDescriptor(
                    title: "analysis.driving.fuel_waterfall.evidence.title",
                    formulaExpression: "fuel_g_s = MAF / (14.7 * lambda)",
                    sampleCount: 80
                )
            )
            : nil
        let style = DrivingStyleProfile(
            harshAccelerationCount: 4,
            harshBrakingCount: 2,
            harshAccelerationPer100Km: 3.3,
            harshBrakingPer100Km: 1.7,
            steadyCruiseRatio: 0.42,
            steadyCruiseDurationSeconds: 750,
            highRPMUsageRatio: 0.10,
            averageDrivingRPM: 2_350,
            p95DrivingRPM: 4_800,
            idleDurationSeconds: 210,
            idleRatio: 0.12,
            averageSpeedKilometersPerHour: 44.5,
            maximumSpeedKilometersPerHour: 98.0,
            evidence: CalculationEvidenceDescriptor(
                title: "analysis.driving.style.evidence.title",
                formulaExpression: "accel_mps2 = ((v2 - v1) / 3.6) / dt",
                sampleCount: 160
            )
        )
        return DrivingBehaviorAnalysisResult(
            sessionCount: 4,
            totalDistanceKilometers: 120.5,
            totalDurationSeconds: 1_800,
            severeConditionBreakdown: severe,
            fuelEconomyWaterfall: waterfall,
            drivingStyle: style
        )
    }

    /// テスト用 `AnalysisRoadRegulationSummary` を生成します。
    ///
    /// 責務: 順守率および `.removed` 除外件数を含む交通規制集計を返します。
    static func makeRoadRegulationSummary(excludedRemoved: Int = 2) -> AnalysisRoadRegulationSummary {
        AnalysisRoadRegulationSummary(
            hasActiveDatasets: true,
            evaluatedSessionCount: 3,
            excludedRemovedSessionCount: excludedRemoved,
            noTrackSessionCount: 0,
            noRegulationDataSessionCount: 0,
            speedLimitTotalCount: 20,
            speedLimitCompliantCount: 19,
            speedLimitExceededCount: 1,
            stopTotalCount: 10,
            stopCompliantCount: 10,
            stopNotStoppedCount: 0,
            oneWayTotalCount: 5,
            oneWayCompliantCount: 5,
            oneWayPossibleIssueCount: 0,
            slowDownTotalCount: 4,
            sessionSummariesByID: [:]
        )
    }

    /// テスト用 `AnalysisEnvironmentAggregate` を生成します。
    ///
    /// 責務: WeatherKit 8 項目を含む環境集計を返します。
    static func makeEnvironmentAggregate(filter: AnalysisWeatherFilter = .all) -> AnalysisEnvironmentAggregate {
        AnalysisEnvironmentAggregate(
            appliedFilter: filter,
            totalSnapshotCount: 5,
            matchedSessionCount: 4,
            totalSampleCount: 120,
            averageTemperatureCelsius: 21.5,
            minimumTemperatureCelsius: 16.0,
            maximumTemperatureCelsius: 27.0,
            averageHumidityRatio: 0.52,
            maximumHumidityRatio: 0.65,
            averagePressureHectopascals: 1_013,
            minimumPressureHectopascals: 1_009,
            maximumPressureHectopascals: 1_017,
            maximumPrecipitationIntensityMillimetersPerHour: 0.0,
            precipitationSessionCount: 0,
            averageWindSpeedMetersPerSecond: 3.2,
            maximumWindSpeedMetersPerSecond: 5.4,
            dominantWindDirectionDegrees: 180,
            averageHeadwindMetersPerSecond: 1.5,
            maximumCrosswindMagnitudeMetersPerSecond: 2.1,
            dominantConditionCode: "clear",
            dominantSymbolName: "sun.max",
            averageAirDensityKilogramsPerCubicMeter: 1.195,
            availableWeatherMetrics: Set(AnalysisWeatherMetricKind.allCases),
            matchedSummariesBySessionID: [:]
        )
    }
}
