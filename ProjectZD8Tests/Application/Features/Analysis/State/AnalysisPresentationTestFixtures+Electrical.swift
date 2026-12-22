import Foundation
@testable import ProjectZD8
import ZD8Domain

/// `AnalysisPresentationTestFixtures` 向けの電装・ヘルス結果ファクトリです。
extension AnalysisPresentationTestFixtures {
    /// テスト用 `ElectricalHealthAnalysisResult` を生成します。
    ///
    /// 責務: 3 ライン電圧・外気温帯・切り分け・充電収支・MIL 記録を生成します。
    static func makeElectricalResult(
        sampleCount: Int = 60,
        milOnKm: Double? = 0,
        clearedKm: Double? = 420
    ) -> ElectricalHealthAnalysisResult {
        let sessionID = ConnectionSessionID()
        let trends = makeElectricalTrends(sessionID: sessionID, sampleCount: sampleCount)
        let entries = makeDiagnosticEntries(sessionID: sessionID, milOnKm: milOnKm, clearedKm: clearedKm)
        let evidenceSet = makeElectricalEvidenceSet(sampleCount: sampleCount, diagnosticCount: entries.count)
        let history = ElectricalHealthAnalysisResult.DiagnosticDistanceHistory(
            latestMILOnDistanceKilometers: milOnKm,
            maximumMILOnDistanceKilometers: milOnKm,
            latestDistanceSinceCodesClearedKilometers: clearedKm,
            hasPositiveMILOnDistance: (milOnKm ?? 0) > 0,
            entries: entries
        )
        guard sampleCount > 0 else {
            return makeEmptyElectricalResult(history: history, evidences: evidenceSet)
        }
        return ElectricalHealthAnalysisResult(
            analyzedSessionCount: 1,
            totalValidVoltageSampleCount: sampleCount,
            overallStartingMinimumVoltageVolts: 11.4,
            overallStartingAverageVoltageVolts: 11.4,
            latestStartingMinimumVoltageVolts: 11.4,
            overallIdleAverageVoltageVolts: 14.1,
            overallDrivingAverageVoltageVolts: 14.3,
            overallDrivingMaximumVoltageVolts: 14.6,
            observationStabilityScore: 91.0,
            sessionTrends: trends,
            temperatureBandSummaries: makeBandSummaries(hasData: true),
            sourceTendency: makeSourceTendency(hasData: true),
            chargingBalance: makeChargingBalance(hasData: true),
            diagnosticDistanceHistory: history,
            evidences: evidenceSet
        )
    }

    private static func makeEmptyElectricalResult(
        history: ElectricalHealthAnalysisResult.DiagnosticDistanceHistory,
        evidences: ElectricalHealthAnalysisResult.EvidenceSet
    ) -> ElectricalHealthAnalysisResult {
        ElectricalHealthAnalysisResult(
            analyzedSessionCount: 0,
            totalValidVoltageSampleCount: 0,
            overallStartingMinimumVoltageVolts: nil,
            overallStartingAverageVoltageVolts: nil,
            latestStartingMinimumVoltageVolts: nil,
            overallIdleAverageVoltageVolts: nil,
            overallDrivingAverageVoltageVolts: nil,
            overallDrivingMaximumVoltageVolts: nil,
            observationStabilityScore: nil,
            sessionTrends: [],
            temperatureBandSummaries: makeBandSummaries(hasData: false),
            sourceTendency: makeSourceTendency(hasData: false),
            chargingBalance: makeChargingBalance(hasData: false),
            diagnosticDistanceHistory: history,
            evidences: evidences
        )
    }

    private static func makeElectricalTrends(
        sessionID: ConnectionSessionID,
        sampleCount: Int
    ) -> [ElectricalHealthAnalysisResult.SessionVoltageTrend] {
        guard sampleCount > 0 else { return [] }
        return [
            .init(
                sessionID: sessionID,
                startedAt: baseDate,
                ambientTemperatureCelsius: 18.0,
                temperatureBand: .normal,
                startingMinimumVoltageVolts: 11.4,
                usedCrankingRPMWindow: true,
                idleAverageVoltageVolts: 14.1,
                drivingAverageVoltageVolts: 14.3,
                drivingMaximumVoltageVolts: 14.6,
                validVoltageSampleCount: sampleCount
            )
        ]
    }

    private static func makeDiagnosticEntries(
        sessionID: ConnectionSessionID,
        milOnKm: Double?,
        clearedKm: Double?
    ) -> [ElectricalHealthAnalysisResult.DiagnosticDistanceHistory.Entry] {
        guard milOnKm != nil || clearedKm != nil else { return [] }
        return [
            .init(
                sessionID: sessionID,
                startedAt: baseDate,
                milOnDistanceKilometers: milOnKm,
                distanceSinceCodesClearedKilometers: clearedKm
            )
        ]
    }

    private static func makeBandSummaries(
        hasData: Bool
    ) -> [ElectricalHealthAnalysisResult.TemperatureBandVoltageSummary] {
        [
            .init(
                band: .low,
                sessionCount: 0,
                minimumStartingVoltageVolts: nil,
                averageStartingVoltageVolts: nil,
                latestStartingVoltageVolts: nil,
                averageDrivingVoltageVolts: nil
            ),
            .init(
                band: .normal,
                sessionCount: hasData ? 1 : 0,
                minimumStartingVoltageVolts: hasData ? 11.4 : nil,
                averageStartingVoltageVolts: hasData ? 11.4 : nil,
                latestStartingVoltageVolts: hasData ? 11.4 : nil,
                averageDrivingVoltageVolts: hasData ? 14.3 : nil
            ),
            .init(
                band: .high,
                sessionCount: 0,
                minimumStartingVoltageVolts: nil,
                averageStartingVoltageVolts: nil,
                latestStartingVoltageVolts: nil,
                averageDrivingVoltageVolts: nil
            )
        ]
    }

    private static func makeSourceTendency(
        hasData: Bool
    ) -> ElectricalHealthAnalysisResult.SourceTendencyAssessment {
        .init(
            batteryStatus: hasData ? .stable : .insufficientData,
            batterySummaryKey: hasData
                ? "analysis.electrical.battery_tendency.stable"
                : "analysis.electrical.battery_tendency.insufficient_data",
            isLowStartingVoltageTendencyObserved: false,
            lowStartingVoltageSessionCount: 0,
            alternatorStatus: hasData ? .stable : .insufficientData,
            alternatorSummaryKey: hasData
                ? "analysis.electrical.alternator_tendency.stable"
                : "analysis.electrical.alternator_tendency.insufficient_data",
            isLowChargingVoltageTendencyObserved: false,
            isHighChargingVoltageTendencyObserved: false,
            isChargingVoltageUnstableTendencyObserved: false,
            lowChargingVoltageSessionCount: 0,
            highChargingVoltageSessionCount: 0
        )
    }

    private static func makeChargingBalance(
        hasData: Bool
    ) -> ElectricalHealthAnalysisResult.ChargingBalanceSummary {
        guard hasData else {
            return .init(
                status: .insufficientData,
                balanceScore: nil,
                evaluatedTripCount: 0,
                shortTripCount: 0,
                shortTripRatio: nil,
                totalObservedDurationSeconds: 0,
                adequateChargingDurationSeconds: 0,
                adequateChargingTimeRatio: nil
            )
        }
        return .init(
            status: .balanced,
            balanceScore: 84.0,
            evaluatedTripCount: 1,
            shortTripCount: 0,
            shortTripRatio: 0.0,
            totalObservedDurationSeconds: 1_200,
            adequateChargingDurationSeconds: 1_100,
            adequateChargingTimeRatio: 0.917
        )
    }

    private static func makeElectricalEvidenceSet(
        sampleCount: Int,
        diagnosticCount: Int
    ) -> ElectricalHealthAnalysisResult.EvidenceSet {
        .init(
            voltageTrends: CalculationEvidenceDescriptor(
                title: "analysis.electrical.voltage_trends.title",
                usedPIDs: [.init(request: OBDPIDRequest(service: 0x01, pid: 0x42), label: "obd.pid.01.42.name")],
                usedWeatherMetrics: [.temperatureCelsius],
                formulaExpression: "V_start = min(V_crank), V_idle = mean(V_idle_warm), V_drive = mean(V_drive)",
                sampleCount: sampleCount
            ),
            sourceIsolation: CalculationEvidenceDescriptor(
                title: "analysis.electrical.source_isolation.title",
                usedPIDs: [.init(request: OBDPIDRequest(service: 0x01, pid: 0x42), label: "obd.pid.01.42.name")],
                usedWeatherMetrics: [.temperatureCelsius],
                formulaExpression: "flag_start = (V_start < 10.5)",
                sampleCount: sampleCount
            ),
            chargingBalance: CalculationEvidenceDescriptor(
                title: "analysis.electrical.charging_balance.title",
                usedPIDs: [.init(request: OBDPIDRequest(service: 0x01, pid: 0x42), label: "obd.pid.01.42.name")],
                formulaExpression: "Balance = 100 * (0.65 * (T_adequate / T_total) + 0.35 * (1 - R_short_trip))",
                sampleCount: sampleCount
            ),
            diagnosticDistance: CalculationEvidenceDescriptor(
                title: "analysis.electrical.diagnostic_distance.title",
                usedPIDs: [
                    .init(request: OBDPIDRequest(service: 0x01, pid: 0x21), label: "obd.pid.01.21.name"),
                    .init(request: OBDPIDRequest(service: 0x01, pid: 0x31), label: "obd.pid.01.31.name")
                ],
                formulaExpression: "MIL_latest = last(PID_01_21), Clear_latest = last(PID_01_31)",
                sampleCount: diagnosticCount
            )
        )
    }
}
