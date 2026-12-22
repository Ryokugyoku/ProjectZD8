import Foundation
import XCTest
@testable import ZD8Domain

/// `DrivingBehaviorAnalysisPolicy` のシビアコンディション 5 観点・理論燃費ウォーターフォール・運転スタイル集計を検証します。
final class DrivingBehaviorAnalysisPolicyTests: XCTestCase {
    private let policy = DrivingBehaviorAnalysisPolicy()
    private let baseDate = Date(timeIntervalSinceReferenceDate: 2_000_000)
    private let speedPID = OBDPIDRequest(service: 0x01, pid: 0x0D)
    private let rpmPID = OBDPIDRequest(service: 0x01, pid: 0x0C)
    private let loadPID = OBDPIDRequest(service: 0x01, pid: 0x04)
    private let mafPID = OBDPIDRequest(service: 0x01, pid: 0x10)
    private let fuelRatePID = OBDPIDRequest(service: 0x01, pid: 0x5E)
    private let lambdaPID = OBDPIDRequest(service: 0x01, pid: 0x44)
    private let coolantPID = OBDPIDRequest(service: 0x01, pid: 0x05)

    /// テレメトリサンプルを生成します。
    ///
    /// 責務: 指定時刻・PID・値の観測入力を構築します。
    private func makeTelemetry(
        sequence: Int64,
        offsetSeconds: TimeInterval,
        request: OBDPIDRequest,
        value: Double?
    ) -> SessionTelemetrySampleInput {
        SessionTelemetrySampleInput(
            sequence: sequence,
            observedAt: baseDate.addingTimeInterval(offsetSeconds),
            request: request,
            value: value
        )
    }

    /// 標高・対地速度サンプルを生成します。
    ///
    /// 責務: 35°N/139°E 基点からの北向き移動距離（約 30m/step）と標高・垂直精度・速度を設定します。
    private func makeElevationSample(
        sequence: Int64,
        offsetSeconds: TimeInterval,
        northSteps: Double,
        altitude: Double?,
        accuracy: Double? = 5.0,
        speedMps: Double? = nil
    ) -> SessionElevationSpeedSample {
        let sample = SessionElevationSpeedSample(
            sequence: sequence,
            observedAt: baseDate.addingTimeInterval(offsetSeconds),
            latitude: 35.0 + northSteps * 0.00027,
            longitude: 139.0,
            altitudeMeters: altitude,
            verticalAccuracyMeters: accuracy,
            speedMetersPerSecond: speedMps
        )
        return sample!
    }

    /// 空配列・距離 0・サンプル不足時および位置サンプル不変条件の安全な拒否を検証します。
    ///
    /// 責務: 空データ時にゼロ除算や誤算出がなく全比率・ウォーターフォールが `nil` になることを確認します。
    func testEmptySessionsAndInvalidElevationSampleRejection() {
        let empty = policy.analyze(sessions: [])
        XCTAssertEqual(empty.sessionCount, 0)
        XCTAssertEqual(empty.totalDistanceKilometers, 0, accuracy: 1e-9)
        XCTAssertEqual(empty.totalDurationSeconds, 0, accuracy: 1e-9)
        XCTAssertNil(empty.severeConditionBreakdown.shortTripRatio)
        XCTAssertNil(empty.severeConditionBreakdown.lowSpeedRatio)
        XCTAssertNil(empty.severeConditionBreakdown.highRPMOrLoadRatio)
        XCTAssertNil(empty.severeConditionBreakdown.uphillMountainRatio)
        XCTAssertNil(empty.severeConditionBreakdown.adverseWeatherOrExtremeTempRatio)
        XCTAssertNil(empty.severeConditionBreakdown.compositeSevereConditionRatio)
        XCTAssertNil(empty.fuelEconomyWaterfall)
        XCTAssertEqual(empty.drivingStyle.harshAccelerationCount, 0)
        XCTAssertNil(empty.drivingStyle.harshAccelerationPer100Km)
        XCTAssertNil(empty.drivingStyle.steadyCruiseRatio)

        // 不正座標・負連番・標高/精度片側欠損・負速度の拒否
        XCTAssertNil(SessionElevationSpeedSample(
            sequence: -1, observedAt: baseDate, latitude: 35, longitude: 139,
            altitudeMeters: 10, verticalAccuracyMeters: 5, speedMetersPerSecond: 10
        ))
        XCTAssertNil(SessionElevationSpeedSample(
            sequence: 0, observedAt: baseDate, latitude: 95, longitude: 139,
            altitudeMeters: nil, verticalAccuracyMeters: nil, speedMetersPerSecond: nil
        ))
        XCTAssertNil(SessionElevationSpeedSample(
            sequence: 0, observedAt: baseDate, latitude: 35, longitude: 139,
            altitudeMeters: 10, verticalAccuracyMeters: nil, speedMetersPerSecond: nil
        ))
        XCTAssertNil(SessionElevationSpeedSample(
            sequence: 0, observedAt: baseDate, latitude: 35, longitude: 139,
            altitudeMeters: nil, verticalAccuracyMeters: nil, speedMetersPerSecond: -0.5
        ))
    }

    /// シビアコンディション 5 観点の定量分解と各種フォールバックを検証します。
    ///
    /// 責務: 短距離・GPS 補完低速・高回転/高負荷 OR 集計・登坂勾配（粗精度除外）・悪天候/極端気温の各比率を確認します。
    func testSevereConditionFiveAspectsAndFallbacks() {
        // Session 1: 短距離 (3km < 8km), GPS 低速のみ (OBD 車速不在), 登坂 2 区間 + 粗悪精度点除外, 雨天 (hasPrecipitation)
        let elev1 = [
            makeElevationSample(sequence: 1, offsetSeconds: 0, northSteps: 0, altitude: 0.0, accuracy: 5.0, speedMps: 3.0), // 10.8 km/h
            makeElevationSample(sequence: 2, offsetSeconds: 3, northSteps: 1, altitude: 3.0, accuracy: 5.0, speedMps: 3.0), // 10% grade
            makeElevationSample(sequence: 3, offsetSeconds: 6, northSteps: 2, altitude: 50.0, accuracy: 40.0, speedMps: 8.0), // 精度 40m > 25m 除外
            makeElevationSample(sequence: 4, offsetSeconds: 9, northSteps: 3, altitude: 6.0, accuracy: 5.0, speedMps: 8.0)  // 3m / 60m = 5% >= 4%
        ]
        // Session 1: t=0 RPM=5000 (high), Load=40; t=1 RPM=2000, Load=80 (high) -> 100% highRPMOrLoad, 50% RPM, 50% Load
        let tel1 = [
            makeTelemetry(sequence: 1, offsetSeconds: 0, request: rpmPID, value: 5000),
            makeTelemetry(sequence: 2, offsetSeconds: 0, request: loadPID, value: 40),
            makeTelemetry(sequence: 3, offsetSeconds: 1, request: rpmPID, value: 2000),
            makeTelemetry(sequence: 4, offsetSeconds: 1, request: loadPID, value: 80)
        ]
        let env1 = AnalysisEnvironmentSessionSummary(averageTemperatureCelsius: 18.0, hasPrecipitation: true)
        let s1 = DrivingBehaviorSessionInput(
            startedAt: baseDate,
            distanceKilometers: 3.0,
            telemetrySamples: tel1,
            elevationSpeedSamples: elev1,
            environmentSummary: env1
        )

        // Session 2: 長距離 (20km >= 8km), 正常回転/負荷, 平坦, 極端低温 (-2°C < 0°C)
        let elev2 = [
            makeElevationSample(sequence: 1, offsetSeconds: 0, northSteps: 0, altitude: 10.0, accuracy: 5.0),
            makeElevationSample(sequence: 2, offsetSeconds: 3, northSteps: 1, altitude: 10.5, accuracy: 5.0) // < 1.5m deadband
        ]
        let tel2 = [
            makeTelemetry(sequence: 1, offsetSeconds: 0, request: rpmPID, value: 2200),
            makeTelemetry(sequence: 2, offsetSeconds: 0, request: loadPID, value: 30)
        ]
        let env2 = AnalysisEnvironmentSessionSummary(averageTemperatureCelsius: -2.0)
        let s2 = DrivingBehaviorSessionInput(
            startedAt: baseDate.addingTimeInterval(100),
            distanceKilometers: 20.0,
            telemetrySamples: tel2,
            elevationSpeedSamples: elev2,
            environmentSummary: env2
        )

        let result = policy.analyze(sessions: [s1, s2])
        let severe = result.severeConditionBreakdown

        XCTAssertEqual(severe.shortTripCount, 1)
        XCTAssertEqual(severe.eligibleDistanceSessionCount, 2)
        XCTAssertEqual(severe.shortTripRatio ?? -1, 0.5, accuracy: 1e-9)
        // GPS 速度: [0->3] speed=3m/s (10.8km/h < 20) 3s, [3->6] 8m/s (28.8) 3s, [6->9] 8m/s 3s -> low 3/9 = 1/3
        XCTAssertEqual(severe.lowSpeedRatio ?? -1, 1.0 / 3.0, accuracy: 1e-6)
        XCTAssertEqual(severe.lowSpeedDurationSeconds, 3.0, accuracy: 1e-6)
        // RPM/Load: 3秒分 (s1 t=0,1 と s2 t=0 各1s) -> highRPM = 1/3, highLoad = 1/3, highRPMOrLoad = 2/3
        XCTAssertEqual(severe.highRPMRatio ?? -1, 1.0 / 3.0, accuracy: 1e-6)
        XCTAssertEqual(severe.highLoadRatio ?? -1, 1.0 / 3.0, accuracy: 1e-6)
        XCTAssertEqual(severe.highRPMOrLoadRatio ?? -1, 2.0 / 3.0, accuracy: 1e-6)
        // 獲得標高: s1 の 3.0 + 3.0 = 6.0 m、急勾配距離は全 3 区間 (約 90m) / (s1 90m + s2 30m) = 0.75
        XCTAssertEqual(severe.totalElevationGainMeters, 6.0, accuracy: 1e-6)
        XCTAssertEqual(severe.uphillMountainRatio ?? -1, 0.75, accuracy: 1e-4)
        // 天候: s1 悪天候, s2 極端低温 -> 2/2 = 1.0
        XCTAssertEqual(severe.adverseWeatherSessionCount, 1)
        XCTAssertEqual(severe.extremeTemperatureSessionCount, 1)
        XCTAssertEqual(severe.eligibleWeatherSessionCount, 2)
        XCTAssertEqual(severe.adverseWeatherOrExtremeTempRatio ?? -1, 1.0, accuracy: 1e-9)
        XCTAssertNotNil(severe.compositeSevereConditionRatio)
        XCTAssertEqual(severe.evidence.usedPIDs.map(\.hexCode), ["01/0D", "01/0C", "01/04"])
    }

    /// 悪天候（最大風速・平均風速の単独判定）と極端気温の独立性および負荷 PID 不在時の根拠除外を検証します。
    ///
    /// 責務: 湿度・天気コード正常時の強風単独分岐、通常温度の非該当、極端高温の独立計上を確認します。
    func testAdverseWeatherWindOnlyAndExtremeTemperatureIndependence() {
        let speedOnlySample = [makeTelemetry(sequence: 1, offsetSeconds: 0, request: speedPID, value: 15.0)]
        let maxWindOnly = policy.analyze(sessions: [DrivingBehaviorSessionInput(
            startedAt: baseDate,
            distanceKilometers: 10.0,
            telemetrySamples: speedOnlySample,
            environmentSummary: AnalysisEnvironmentSessionSummary(
                averageTemperatureCelsius: 20.0, maxHumidityRatio: 0.50,
                maxWindSpeedMetersPerSecond: 8.0, dominantConditionCode: "clear"
            )
        )]).severeConditionBreakdown
        XCTAssertEqual(maxWindOnly.adverseWeatherSessionCount, 1)
        XCTAssertEqual(maxWindOnly.extremeTemperatureSessionCount, 0)
        XCTAssertEqual(maxWindOnly.adverseWeatherOrExtremeTempRatio ?? -1, 1.0, accuracy: 1e-9)
        XCTAssertEqual(maxWindOnly.evidence.usedPIDs.map(\.hexCode), ["01/0D", "01/0C"])
        XCTAssertTrue(maxWindOnly.evidence.limitations.contains { $0.contains("GPS 標高データ") })

        let avgWindOnly = policy.analyze(sessions: [DrivingBehaviorSessionInput(
            startedAt: baseDate, distanceKilometers: 10.0, telemetrySamples: speedOnlySample,
            environmentSummary: AnalysisEnvironmentSessionSummary(
                averageTemperatureCelsius: 20.0, maxHumidityRatio: 0.50, averageWindSpeedMetersPerSecond: 8.0
            )
        )]).severeConditionBreakdown
        XCTAssertEqual(avgWindOnly.adverseWeatherSessionCount, 1)
        XCTAssertEqual(avgWindOnly.extremeTemperatureSessionCount, 0)

        let mildTempOnly = policy.analyze(sessions: [DrivingBehaviorSessionInput(
            startedAt: baseDate, distanceKilometers: 10.0, telemetrySamples: speedOnlySample,
            environmentSummary: AnalysisEnvironmentSessionSummary(averageTemperatureCelsius: 30.0)
        )]).severeConditionBreakdown
        XCTAssertEqual(mildTempOnly.adverseWeatherSessionCount, 0)
        XCTAssertEqual(mildTempOnly.extremeTemperatureSessionCount, 0)
        XCTAssertEqual(mildTempOnly.adverseWeatherOrExtremeTempRatio ?? -1, 0.0, accuracy: 1e-9)

        let extremeHighOnly = policy.analyze(sessions: [DrivingBehaviorSessionInput(
            startedAt: baseDate, distanceKilometers: 10.0, telemetrySamples: speedOnlySample,
            environmentSummary: AnalysisEnvironmentSessionSummary(averageTemperatureCelsius: 32.0)
        )]).severeConditionBreakdown
        XCTAssertEqual(extremeHighOnly.adverseWeatherSessionCount, 0)
        XCTAssertEqual(extremeHighOnly.extremeTemperatureSessionCount, 1)
        XCTAssertEqual(extremeHighOnly.adverseWeatherOrExtremeTempRatio ?? -1, 1.0, accuracy: 1e-9)
    }

    /// MAF × λ 理論燃費と気象・勾配・冷間負荷ウォーターフォール分解の厳密加法一致を検証します。
    ///
    /// 責務: `base + grade + weatherAero + coldAndIdle == actual` の加法整合と各負荷方向を確認します。
    func testFuelEconomyWaterfallWithMAFAndLambdaStrictAdditivity() {
        var telemetry: [SessionTelemetrySampleInput] = []
        var seq: Int64 = 1
        for sec in 0..<10 {
            let t = TimeInterval(sec)
            telemetry.append(makeTelemetry(sequence: seq, offsetSeconds: t, request: mafPID, value: 14.7))
            telemetry.append(makeTelemetry(sequence: seq + 1, offsetSeconds: t, request: lambdaPID, value: 1.0))
            telemetry.append(makeTelemetry(sequence: seq + 2, offsetSeconds: t, request: speedPID, value: 72.0))
            telemetry.append(makeTelemetry(sequence: seq + 3, offsetSeconds: t, request: coolantPID, value: 45.0))
            seq += 4
        }
        let elevation = [
            makeElevationSample(sequence: 1, offsetSeconds: 0, northSteps: 0, altitude: 0.0, accuracy: 4.0),
            makeElevationSample(sequence: 2, offsetSeconds: 10, northSteps: 7, altitude: 20.0, accuracy: 4.0) // ~210m, +20m gain
        ]
        let environment = AnalysisEnvironmentSessionSummary(
            averageHeadwindMetersPerSecond: 6.0,
            airDensityKilogramsPerCubicMeter: 1.30
        )
        let session = DrivingBehaviorSessionInput(
            startedAt: baseDate,
            distanceKilometers: 0.2,
            telemetrySamples: telemetry,
            elevationSpeedSamples: elevation,
            environmentSummary: environment
        )
        let result = policy.analyze(sessions: [session])
        guard let wf = result.fuelEconomyWaterfall else {
            return XCTFail("Expected fuelEconomyWaterfall")
        }
        XCTAssertTrue(wf.usedMeasuredEquivalenceRatio)
        XCTAssertTrue(wf.usedElevationData)
        XCTAssertTrue(wf.usedWeatherData)
        XCTAssertEqual(wf.totalDistanceKilometers, 0.2, accuracy: 1e-9)
        XCTAssertEqual(wf.totalFuelConsumedLiters, 10.0 / 745.0, accuracy: 1e-9)
        XCTAssertEqual(wf.actualTheoreticalKmPerL, 14.9, accuracy: 1e-6)
        XCTAssertLessThan(wf.gradeImpactKmPerL, 0)
        XCTAssertLessThan(wf.weatherAeroImpactKmPerL, 0)
        XCTAssertLessThan(wf.coldAndIdleImpactKmPerL, 0)

        let reconstructed = wf.baseTheoreticalKmPerL
            + wf.gradeImpactKmPerL
            + wf.weatherAeroImpactKmPerL
            + wf.coldAndIdleImpactKmPerL
        XCTAssertEqual(reconstructed, wf.actualTheoreticalKmPerL, accuracy: 1e-9)
        XCTAssertEqual(wf.evidence.usedPIDs.map(\.hexCode), ["01/10", "01/44", "01/0D", "01/05"])
        XCTAssertFalse(wf.evidence.usedWeatherMetrics.isEmpty)
    }

    /// λ 欠損時の 1.0 仮定および MAF 欠損時の `01/5E` 燃料流量フォールバックを検証します。
    ///
    /// 責務: 代替 PID 経路での算出、車速積分による距離補完、および限界事項の記載を確認します。
    func testFuelWaterfallFallbackToFuelRateAndLambdaAssumption() {
        // 1. MAF あり・λ なし・距離/標高/気象なし -> 車速積分で距離補完、λ=1.0 仮定
        var mafOnlySamples: [SessionTelemetrySampleInput] = []
        var seq: Int64 = 1
        for sec in 0..<20 {
            let t = TimeInterval(sec)
            mafOnlySamples.append(makeTelemetry(sequence: seq, offsetSeconds: t, request: mafPID, value: 14.7))
            mafOnlySamples.append(makeTelemetry(sequence: seq + 1, offsetSeconds: t, request: speedPID, value: 36.0)) // 10 m/s -> 200m = 0.2km
            mafOnlySamples.append(makeTelemetry(sequence: seq + 2, offsetSeconds: t, request: coolantPID, value: 90.0))
            seq += 3
        }
        let mafRes = policy.analyze(sessions: [DrivingBehaviorSessionInput(startedAt: baseDate, telemetrySamples: mafOnlySamples)])
        guard let mafWF = mafRes.fuelEconomyWaterfall else {
            return XCTFail("Expected MAF fallback waterfall")
        }
        XCTAssertFalse(mafWF.usedMeasuredEquivalenceRatio)
        XCTAssertFalse(mafWF.usedElevationData)
        XCTAssertFalse(mafWF.usedWeatherData)
        XCTAssertEqual(mafWF.totalDistanceKilometers, 0.2, accuracy: 1e-6)
        XCTAssertTrue(mafWF.evidence.limitations.contains { $0.contains("λ = 1.0") })

        // 2. MAF なし・01/5E 燃料流量 (7.2 L/h = 0.002 L/s)
        var fuelRateSamples: [SessionTelemetrySampleInput] = []
        seq = 1
        for sec in 0..<10 {
            let t = TimeInterval(sec)
            fuelRateSamples.append(makeTelemetry(sequence: seq, offsetSeconds: t, request: fuelRatePID, value: 7.2))
            fuelRateSamples.append(makeTelemetry(sequence: seq + 1, offsetSeconds: t, request: speedPID, value: 72.0))
            seq += 2
        }
        let frRes = policy.analyze(sessions: [
            DrivingBehaviorSessionInput(startedAt: baseDate, distanceKilometers: 0.2, telemetrySamples: fuelRateSamples)
        ])
        guard let frWF = frRes.fuelEconomyWaterfall else {
            return XCTFail("Expected fuel rate fallback waterfall")
        }
        XCTAssertEqual(frWF.totalFuelConsumedLiters, 0.02, accuracy: 1e-9)
        XCTAssertEqual(frWF.actualTheoreticalKmPerL, 10.0, accuracy: 1e-6)
        XCTAssertEqual(frWF.evidence.usedPIDs.map(\.hexCode), ["01/5E", "01/0D", "01/05"])
    }

    /// 降坂負負荷と冷間アイドル正負荷が相殺する `scaledSum == 0` エッジケースを検証します。
    ///
    /// 責務: 負荷総和がゼロでもゼロ除算や NaN を起こさず、厳密加法一致を保つことを確認します。
    func testFuelWaterfallZeroNetLoadCancellationEdgeCase() {
        // 降坂 10.0m 損失 -> netMeters = -4.5m -> gradeLoss = -(1400 * 9.80665 * 4.5) / (34_200_000 * 0.28)
        let exactGradeAbsLiters = (1400.0 * 9.80665 * 4.5) / (34_200_000.0 * 0.28)
        let idleFuelRateLitersPerHour = exactGradeAbsLiters * 3600.0

        var samples: [SessionTelemetrySampleInput] = [
            // t=0: 停止アイドリング 1 秒で gradeLoss とちょうど相殺する燃料消費を発生
            makeTelemetry(sequence: 1, offsetSeconds: 0, request: fuelRatePID, value: idleFuelRateLitersPerHour),
            makeTelemetry(sequence: 2, offsetSeconds: 0, request: speedPID, value: 0.0),
            makeTelemetry(sequence: 3, offsetSeconds: 0, request: coolantPID, value: 90.0)
        ]
        var seq: Int64 = 4
        for sec in 1...10 {
            let t = TimeInterval(sec)
            samples.append(makeTelemetry(sequence: seq, offsetSeconds: t, request: fuelRatePID, value: 7.2))
            samples.append(makeTelemetry(sequence: seq + 1, offsetSeconds: t, request: speedPID, value: 72.0))
            samples.append(makeTelemetry(sequence: seq + 2, offsetSeconds: t, request: coolantPID, value: 90.0))
            seq += 3
        }
        let elevation = [
            makeElevationSample(sequence: 1, offsetSeconds: 0, northSteps: 0, altitude: 100.0, accuracy: 4.0),
            makeElevationSample(sequence: 2, offsetSeconds: 10, northSteps: 10, altitude: 90.0, accuracy: 4.0) // -10m loss
        ]
        let session = DrivingBehaviorSessionInput(
            startedAt: baseDate,
            distanceKilometers: 0.2,
            telemetrySamples: samples,
            elevationSpeedSamples: elevation
        )
        let result = policy.analyze(sessions: [session])
        guard let wf = result.fuelEconomyWaterfall else {
            return XCTFail("Expected waterfall in zero net load edge case")
        }
        XCTAssertTrue(wf.baseTheoreticalKmPerL.isFinite)
        XCTAssertGreaterThan(wf.gradeImpactKmPerL, 0)
        XCTAssertLessThan(wf.coldAndIdleImpactKmPerL, 0)
        XCTAssertEqual(wf.baseTheoreticalKmPerL, wf.actualTheoreticalKmPerL, accuracy: 1e-9)
        let sum = wf.baseTheoreticalKmPerL + wf.gradeImpactKmPerL + wf.weatherAeroImpactKmPerL + wf.coldAndIdleImpactKmPerL
        XCTAssertEqual(sum, wf.actualTheoreticalKmPerL, accuracy: 1e-9)
    }

    /// 運転スタイル集計（急加速・急減速・定速巡航・高回転・アイドリング）と同刻決定性を検証します。
    ///
    /// 責務: 速度微分・2 秒クールダウン・100 km あたり頻度・同刻セッションの `sessionID` 決定性を確認します。
    func testDrivingStyleMetricsAndSameTimestampSessionDeterminism() {
        let idA = ConnectionSessionID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!)
        let idB = ConnectionSessionID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!)

        // Session A: 急加速 (0 -> 20 km/h in 1s = +5.56 m/s^2), クールダウン内 (t=2s), 定速巡航 (t=3..6s @ 60km/h), 急減速 (60 -> 40 km/h in 1s = -5.56 m/s^2)
        let telA = [
            makeTelemetry(sequence: 1, offsetSeconds: 0.0, request: speedPID, value: 0.0),
            makeTelemetry(sequence: 2, offsetSeconds: 1.0, request: speedPID, value: 20.0), // harsh accel #1
            makeTelemetry(sequence: 3, offsetSeconds: 2.0, request: speedPID, value: 40.0), // within 2s cooldown -> ignored
            makeTelemetry(sequence: 4, offsetSeconds: 3.0, request: speedPID, value: 60.0), // harsh accel #2 (dt from t=1 is 2.0s)
            makeTelemetry(sequence: 5, offsetSeconds: 4.0, request: speedPID, value: 60.0), // steady cruise
            makeTelemetry(sequence: 6, offsetSeconds: 5.0, request: speedPID, value: 60.0), // steady cruise
            makeTelemetry(sequence: 7, offsetSeconds: 6.0, request: speedPID, value: 40.0), // harsh brake #1
            makeTelemetry(sequence: 8, offsetSeconds: 0.0, request: rpmPID, value: 1000.0),
            makeTelemetry(sequence: 9, offsetSeconds: 3.0, request: rpmPID, value: 5000.0)  // >= 4500 rpm
        ]
        let sA = DrivingBehaviorSessionInput(
            sessionID: idA,
            startedAt: baseDate,
            endedAt: baseDate.addingTimeInterval(6),
            distanceKilometers: 1.0,
            telemetrySamples: telA
        )
        let sB = DrivingBehaviorSessionInput(
            sessionID: idB,
            startedAt: baseDate,
            endedAt: baseDate.addingTimeInterval(4),
            distanceKilometers: 1.0,
            telemetrySamples: [
                makeTelemetry(sequence: 1, offsetSeconds: 0.0, request: speedPID, value: 0.0),
                makeTelemetry(sequence: 2, offsetSeconds: 2.0, request: speedPID, value: 0.0),
                makeTelemetry(sequence: 3, offsetSeconds: 0.0, request: rpmPID, value: 800.0)
            ]
        )

        let resAB = policy.analyze(sessions: [sA, sB])
        let resBA = policy.analyze(sessions: [sB, sA])
        XCTAssertEqual(resAB, resBA)

        let style = resAB.drivingStyle
        XCTAssertEqual(style.harshAccelerationCount, 2)
        XCTAssertEqual(style.harshBrakingCount, 1)
        XCTAssertEqual(style.harshAccelerationPer100Km ?? -1, 100.0, accuracy: 1e-6)
        XCTAssertEqual(style.harshBrakingPer100Km ?? -1, 50.0, accuracy: 1e-6)
        XCTAssertEqual(style.steadyCruiseDurationSeconds, 2.0, accuracy: 1e-6)
        XCTAssertEqual(style.idleDurationSeconds, 2.0, accuracy: 1e-6)
        XCTAssertEqual(style.maximumSpeedKilometersPerHour ?? -1, 60.0, accuracy: 1e-6)
        XCTAssertEqual(style.p95DrivingRPM ?? -1, 4600.0, accuracy: 1e-6)
        XCTAssertEqual(style.highRPMUsageRatio ?? -1, 0.2, accuracy: 1e-6)
        XCTAssertEqual(style.averageSpeedKilometersPerHour ?? -1, 260.0 / 6.0, accuracy: 1e-6)
        XCTAssertEqual(style.idleRatio ?? -1, 0.25, accuracy: 1e-6)
        XCTAssertEqual(style.evidence.title, "analysis.driving.style.evidence.title")
        XCTAssertEqual(style.evidence.usedPIDs.map(\.hexCode), ["01/0D", "01/0C"])
    }

    /// GPS Haversine 距離フォールバックと `sessionID == nil` 混在時の決定性を検証します。
    ///
    /// 責務: 確定距離欠損時に位置サンプルの水平距離がシビアコンディションおよび燃費へ反映されることを確認します。
    func testGPSDistanceFallbackAndNilSessionIDSorting() {
        let idB = ConnectionSessionID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!)
        let elev = [
            makeElevationSample(sequence: 1, offsetSeconds: 0, northSteps: 0, altitude: 10.0, accuracy: 4.0),
            makeElevationSample(sequence: 2, offsetSeconds: 5, northSteps: 1, altitude: 10.0, accuracy: 4.0),
            makeElevationSample(sequence: 3, offsetSeconds: 10, northSteps: 2, altitude: 10.0, accuracy: 4.0)
        ]
        var fuelSamples: [SessionTelemetrySampleInput] = []
        for sec in 0..<10 {
            fuelSamples.append(makeTelemetry(sequence: Int64(sec + 1), offsetSeconds: TimeInterval(sec), request: fuelRatePID, value: 7.2))
        }
        let sNil = DrivingBehaviorSessionInput(
            sessionID: nil, startedAt: baseDate, distanceKilometers: nil,
            telemetrySamples: fuelSamples, elevationSpeedSamples: elev
        )
        let sWithID = DrivingBehaviorSessionInput(
            sessionID: idB, startedAt: baseDate, distanceKilometers: nil,
            telemetrySamples: [], elevationSpeedSamples: elev
        )
        let resAB = policy.analyze(sessions: [sNil, sWithID])
        let resBA = policy.analyze(sessions: [sWithID, sNil])
        XCTAssertEqual(resAB, resBA)

        let expectedSingleKm = (2.0 * 6_371_000.0 * (0.00027 * .pi / 180.0)) / 1000.0
        XCTAssertEqual(resAB.totalDistanceKilometers, expectedSingleKm * 2.0, accuracy: 1e-4)
        XCTAssertEqual(resAB.severeConditionBreakdown.shortTripRatio ?? -1, 1.0, accuracy: 1e-9)
        XCTAssertEqual(resAB.fuelEconomyWaterfall?.totalDistanceKilometers ?? -1, expectedSingleKm, accuracy: 1e-4)
    }

    /// 負荷損失が総消費燃料を上回る極端登坂時に 5% ベース燃料クランプと厳密加法一致を保つことを検証します。
    ///
    /// 責務: スケーリング係数が適用されても `baseTheoreticalKmPerL` の発散や負値化を防ぎ加法整合を保つことを確認します。
    func testFuelWaterfallBaseFuelMinimumClampScaling() {
        var samples: [SessionTelemetrySampleInput] = []
        var seq: Int64 = 1
        for sec in 0..<10 {
            let t = TimeInterval(sec)
            samples.append(makeTelemetry(sequence: seq, offsetSeconds: t, request: fuelRatePID, value: 0.72)) // 0.0002 L/s
            samples.append(makeTelemetry(sequence: seq + 1, offsetSeconds: t, request: speedPID, value: 36.0))
            seq += 2
        }
        let elevation = [
            makeElevationSample(sequence: 1, offsetSeconds: 0, northSteps: 0, altitude: 0.0, accuracy: 4.0),
            makeElevationSample(sequence: 2, offsetSeconds: 10, northSteps: 10, altitude: 100.0, accuracy: 4.0) // +100m
        ]
        let session = DrivingBehaviorSessionInput(
            startedAt: baseDate,
            distanceKilometers: 0.1,
            telemetrySamples: samples,
            elevationSpeedSamples: elevation
        )
        let result = policy.analyze(sessions: [session])
        guard let wf = result.fuelEconomyWaterfall else {
            return XCTFail("Expected waterfall with base clamp scaling")
        }
        XCTAssertEqual(wf.baseTheoreticalKmPerL, wf.actualTheoreticalKmPerL / 0.05, accuracy: 1e-6)
        XCTAssertLessThan(wf.gradeImpactKmPerL, 0.0)
        XCTAssertEqual(wf.weatherAeroImpactKmPerL, 0.0, accuracy: 1e-9)
        XCTAssertEqual(wf.coldAndIdleImpactKmPerL, 0.0, accuracy: 1e-9)
        let sum = wf.baseTheoreticalKmPerL + wf.gradeImpactKmPerL + wf.weatherAeroImpactKmPerL + wf.coldAndIdleImpactKmPerL
        XCTAssertEqual(sum, wf.actualTheoreticalKmPerL, accuracy: 1e-9)
    }
}
