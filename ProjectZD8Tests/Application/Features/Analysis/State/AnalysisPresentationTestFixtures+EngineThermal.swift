import Foundation
@testable import ProjectZD8
import ZD8Domain

/// `AnalysisPresentationTestFixtures` 向けのエンジン・熱マネジメント結果ファクトリです。
extension AnalysisPresentationTestFixtures {
    /// テスト用 `EngineCombustionAnalysisResult` を生成します。
    ///
    /// 責務: 正常系・欠損系をパラメータ切り替えで生成します。
    static func makeEngineResult(
        hasLTFT: Bool = true,
        hasBank2: Bool = true,
        hasO2: Bool = true,
        sampleCount: Int = 40
    ) -> EngineCombustionAnalysisResult {
        EngineCombustionAnalysisResult(
            analyzedSessionCount: sampleCount > 0 ? 3 : 0,
            ltftAirDensity: makeLTFTResult(hasLTFT: hasLTFT, hasBank2: hasBank2, sampleCount: sampleCount),
            warmIdle: makeWarmIdleResult(sampleCount: sampleCount),
            decelerationVacuum: makeDecelResult(sampleCount: sampleCount),
            ignitionMargin: makeIgnitionResult(sampleCount: sampleCount),
            oxygenSensorFluctuation: hasO2 ? makeO2Result() : nil
        )
    }

    private static func makeLTFTResult(
        hasLTFT: Bool,
        hasBank2: Bool,
        sampleCount: Int
    ) -> EngineCombustionAnalysisResult.LTFTAirDensityAnalysis {
        guard hasLTFT else {
            return .init(
                rawLTFTPercent: nil,
                bank1LTFTPercent: nil,
                bank2LTFTPercent: nil,
                airDensityKilogramsPerCubicMeter: nil,
                weatherCorrectionPercent: nil,
                correctedLTFTDeviationPercent: nil,
                isWeatherCorrected: false,
                weatherCorrectedSampleCount: 0,
                uncorrectedSampleCount: 0,
                tendency: .insufficientData,
                evidence: EngineCombustionEvidence.ltftDescriptor(
                    hasBank2: hasBank2,
                    sampleCount: 0,
                    correctedCount: 0,
                    uncorrectedCount: 0
                )
            )
        }
        return .init(
            rawLTFTPercent: 2.4,
            bank1LTFTPercent: 2.2,
            bank2LTFTPercent: hasBank2 ? 2.6 : nil,
            airDensityKilogramsPerCubicMeter: 1.195,
            weatherCorrectionPercent: -2.4,
            correctedLTFTDeviationPercent: 4.8,
            isWeatherCorrected: true,
            weatherCorrectedSampleCount: sampleCount,
            uncorrectedSampleCount: 0,
            tendency: .weatherDominated,
            evidence: EngineCombustionEvidence.ltftDescriptor(
                hasBank2: hasBank2,
                sampleCount: sampleCount,
                correctedCount: sampleCount,
                uncorrectedCount: 0
            )
        )
    }

    private static func makeWarmIdleResult(sampleCount: Int) -> EngineCombustionAnalysisResult.WarmIdleObservation {
        guard sampleCount > 0 else {
            return .init(
                averageEngineSpeedRPM: nil,
                engineSpeedStandardDeviationRPM: nil,
                averageIntakeManifoldPressureKPa: nil,
                averageLTFTPercent: nil,
                averageSTFTPercent: nil,
                averageTimingAdvanceDegrees: nil,
                sampleCount: 0,
                evidence: EngineCombustionEvidence.warmIdleDescriptor(sampleCount: 0, usedThrottleFallback: false)
            )
        }
        return .init(
            averageEngineSpeedRPM: 720,
            engineSpeedStandardDeviationRPM: 18.5,
            averageIntakeManifoldPressureKPa: 31.2,
            averageLTFTPercent: 2.1,
            averageSTFTPercent: -0.8,
            averageTimingAdvanceDegrees: 12.5,
            sampleCount: sampleCount,
            evidence: EngineCombustionEvidence.warmIdleDescriptor(sampleCount: sampleCount, usedThrottleFallback: false)
        )
    }

    private static func makeDecelResult(sampleCount: Int) -> EngineCombustionAnalysisResult.DecelerationVacuumObservation {
        let has = sampleCount > 0
        return .init(
            minimumIntakeManifoldPressureKPa: has ? 18.4 : nil,
            averageIntakeManifoldPressureKPa: has ? 22.8 : nil,
            sampleCount: sampleCount,
            evidence: EngineCombustionEvidence.decelerationVacuumDescriptor(sampleCount: sampleCount)
        )
    }

    private static func makeIgnitionResult(sampleCount: Int) -> EngineCombustionAnalysisResult.IgnitionTimingMarginObservation {
        let has = sampleCount > 0
        return .init(
            averageTimingAdvanceDegrees: has ? 18.2 : nil,
            minimumTimingAdvanceDegrees: has ? 11.4 : nil,
            maximumTimingAdvanceDegrees: has ? 26.5 : nil,
            sampleCount: sampleCount,
            evidence: EngineCombustionEvidence.ignitionMarginDescriptor(sampleCount: sampleCount)
        )
    }

    private static func makeO2Result() -> EngineCombustionAnalysisResult.OxygenSensorFluctuationObservation {
        .init(
            signalKind: .voltage,
            upstreamStandardDeviation: 0.28,
            downstreamStandardDeviation: 0.05,
            fluctuationRatio: 0.18,
            upstreamSampleCount: 60,
            downstreamSampleCount: 60,
            evidence: EngineCombustionEvidence.o2FluctuationDescriptor(
                signalKind: .voltage,
                usedPIDs: [
                    .init(request: OBDPIDRequest(service: 0x01, pid: 0x14), label: "obd.pid.01.14.name"),
                    .init(request: OBDPIDRequest(service: 0x01, pid: 0x15), label: "obd.pid.01.15.name")
                ],
                sampleCount: 120
            )
        )
    }

    /// テスト用 `ThermalManagementAnalysisResult` を生成します。
    ///
    /// 責務: `01/5C` 油温あり・なしや傾向別境界ケースを生成します。
    static func makeThermalResult(
        hasOilTemp: Bool = true,
        profile: OilThermalThresholdProfile = .standard,
        sampleCount: Int = 50,
        tendency: ThermalManagementAnalysisResult.CruiseCoolantTendency = .stableBand
    ) -> ThermalManagementAnalysisResult {
        let oilLoad = hasOilTemp ? makeOilThermalLoad(profile: profile, sampleCount: sampleCount) : nil
        return ThermalManagementAnalysisResult(
            analyzedSessionCount: sampleCount > 0 ? 3 : 0,
            appliedProfile: profile,
            oilThermalLoad: oilLoad,
            coldRunStress: makeColdRunStress(profile: profile, sampleCount: sampleCount, hasOilTemp: hasOilTemp),
            coolingRecovery: makeCoolingRecovery(sampleCount: sampleCount, hasOilTemp: hasOilTemp),
            cruiseCoolantStability: makeCruiseCoolant(sampleCount: sampleCount, tendency: tendency)
        )
    }

    private static func makeOilThermalLoad(
        profile: OilThermalThresholdProfile,
        sampleCount: Int
    ) -> ThermalManagementAnalysisResult.OilThermalLoadObservation {
        .init(
            warningTemperatureCelsius: profile.warningTemperatureCelsius,
            severeTemperatureCelsius: profile.severeTemperatureCelsius,
            normalDurationSeconds: 1_200,
            warningDurationSeconds: 180,
            severeDurationSeconds: 20,
            totalObservedDurationSeconds: 1_400,
            normalRatio: 0.857,
            warningRatio: 0.129,
            severeRatio: 0.014,
            maximumOilTemperatureCelsius: 118.4,
            averageOilTemperatureCelsius: 96.2,
            cumulativeHeatLoadIndex: 38.4,
            sampleCount: sampleCount,
            evidence: ThermalManagementEvidence.oilThermalLoadDescriptor(profile: profile, sampleCount: sampleCount)
        )
    }

    private static func makeColdRunStress(
        profile: OilThermalThresholdProfile,
        sampleCount: Int,
        hasOilTemp: Bool
    ) -> ThermalManagementAnalysisResult.ColdRunStressObservation {
        let has = sampleCount > 0
        return .init(
            coldRunThresholdCelsius: profile.coldRunThresholdCelsius,
            eventCount: has ? 1 : 0,
            totalDurationSeconds: has ? 25 : 0,
            maximumEngineSpeedRPM: has ? 3_800 : nil,
            maximumEngineLoadPercent: has ? 68.0 : nil,
            sampleCount: sampleCount,
            matchedSampleCount: has ? 5 : 0,
            evidence: ThermalManagementEvidence.coldRunStressDescriptor(
                thresholdCelsius: profile.coldRunThresholdCelsius,
                evaluatedCount: sampleCount,
                usedCoolantFallback: !hasOilTemp
            )
        )
    }

    private static func makeCoolingRecovery(
        sampleCount: Int,
        hasOilTemp: Bool
    ) -> ThermalManagementAnalysisResult.CoolingRecoveryObservation {
        guard sampleCount > 0 else {
            return .init(
                recoveryEpisodeCount: 0,
                averageCoolantDropRateCelsiusPerMinute: nil,
                maximumCoolantDropRateCelsiusPerMinute: nil,
                averageOilDropRateCelsiusPerMinute: nil,
                maximumOilDropRateCelsiusPerMinute: nil,
                sampleCount: 0,
                evidence: ThermalManagementEvidence.coolingRecoveryDescriptor(episodeCount: 0, sampleCount: 0)
            )
        }
        return .init(
            recoveryEpisodeCount: 2,
            averageCoolantDropRateCelsiusPerMinute: 3.2,
            maximumCoolantDropRateCelsiusPerMinute: 4.8,
            averageOilDropRateCelsiusPerMinute: hasOilTemp ? 1.6 : nil,
            maximumOilDropRateCelsiusPerMinute: hasOilTemp ? 2.1 : nil,
            sampleCount: sampleCount,
            evidence: ThermalManagementEvidence.coolingRecoveryDescriptor(episodeCount: 2, sampleCount: sampleCount)
        )
    }

    private static func makeCruiseCoolant(
        sampleCount: Int,
        tendency: ThermalManagementAnalysisResult.CruiseCoolantTendency
    ) -> ThermalManagementAnalysisResult.CruiseCoolantStabilityObservation {
        let has = sampleCount > 0
        return .init(
            averageCoolantCelsius: has ? 88.5 : nil,
            standardDeviationCoolantCelsius: has ? 1.4 : nil,
            minimumCoolantCelsius: has ? 85.0 : nil,
            maximumCoolantCelsius: has ? 92.0 : nil,
            tendency: tendency,
            sampleCount: sampleCount,
            evidence: ThermalManagementEvidence.cruiseCoolantDescriptor(sampleCount: sampleCount)
        )
    }
}
