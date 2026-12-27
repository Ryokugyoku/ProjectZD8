import Foundation
import XCTest
@testable import ZD8Domain

/// `DrivingBehaviorElevationAnalyzer` および `DrivingBehaviorStyleAnalyzer` の `.highFrequencyControl` 適応ギャップと既存計算非破壊を検証します。
final class DrivingBehaviorAnalysisPolicyTestsAdaptiveGap: XCTestCase {
    private let policy = DrivingBehaviorAnalysisPolicy()
    private let baseDate = Date(timeIntervalSinceReferenceDate: 2_500_000)
    private let speedPID = OBDPIDRequest(service: 0x01, pid: 0x0D)
    private let rpmPID = OBDPIDRequest(service: 0x01, pid: 0x0C)
    private let loadPID = OBDPIDRequest(service: 0x01, pid: 0x04)

    /// テレメトリサンプルを生成します。
    ///
    /// 責務: 指定時刻・PID・値の観測入力を構築します。
    private func makeTelemetry(
        sequence: Int64,
        offsetSeconds: TimeInterval,
        request: OBDPIDRequest,
        value: Double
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
    /// 責務: 指定時刻と北向きステップ数・対地速度を持つ GPS サンプルを構築します。
    private func makeElevationSample(
        sequence: Int64,
        offsetSeconds: TimeInterval,
        northSteps: Double,
        speedMps: Double?
    ) -> SessionElevationSpeedSample {
        SessionElevationSpeedSample(
            sequence: sequence,
            observedAt: baseDate.addingTimeInterval(offsetSeconds),
            latitude: 35.0 + northSteps * 0.00027,
            longitude: 139.0,
            altitudeMeters: 10.0,
            verticalAccuracyMeters: 4.0,
            speedMetersPerSecond: speedMps
        )!
    }

    /// GPS 速度積分で `.highFrequencyControl` 上限 15 秒までの疎点を許容し 15 秒超を 0 秒除外しつつ Haversine 距離を保持することを検証します。
    ///
    /// 責務: 14 秒ギャップ許容・16 秒ギャップ除外および両ケースで Haversine 水平距離が同一であることを確認します。
    func testElevationAnalyzerAdaptiveGapAllowsUpTo15SecondsAndPreservesHaversineDistance() {
        let offsetsAllowed: [TimeInterval] = [0, 5, 10, 24, 29]
        let offsetsDropped: [TimeInterval] = [0, 5, 10, 26, 31]

        let samplesAllowed = offsetsAllowed.enumerated().map { idx, t in
            makeElevationSample(sequence: Int64(idx + 1), offsetSeconds: t, northSteps: Double(idx), speedMps: 3.0)
        }
        let samplesDropped = offsetsDropped.enumerated().map { idx, t in
            makeElevationSample(sequence: Int64(idx + 1), offsetSeconds: t, northSteps: Double(idx), speedMps: 3.0)
        }

        let summaryAllowed = DrivingBehaviorElevationAnalyzer.analyze(
            samples: samplesAllowed,
            steepUphillGradePercent: 4.0,
            lowSpeedThresholdKmh: 20.0
        )
        let summaryDropped = DrivingBehaviorElevationAnalyzer.analyze(
            samples: samplesDropped,
            steepUphillGradePercent: 4.0,
            lowSpeedThresholdKmh: 20.0
        )

        XCTAssertEqual(summaryAllowed.gpsSpeedTotalSeconds, 29.0, accuracy: 1e-6)
        XCTAssertEqual(summaryAllowed.gpsLowSpeedSeconds, 29.0, accuracy: 1e-6)
        XCTAssertEqual(summaryDropped.gpsSpeedTotalSeconds, 15.0, accuracy: 1e-6)
        XCTAssertEqual(summaryDropped.gpsLowSpeedSeconds, 15.0, accuracy: 1e-6)

        // Haversine 水平距離は途絶ギャップに依存せず非破壊
        let expectedHorizontal = 4.0 * DrivingBehaviorElevationAnalyzer.haversineMeters(
            lat1: 35.0, lon1: 139.0,
            lat2: 35.0 + 0.00027, lon2: 139.0
        )
        XCTAssertEqual(summaryAllowed.horizontalDistanceMeters, expectedHorizontal, accuracy: 1e-3)
        XCTAssertEqual(summaryDropped.horizontalDistanceMeters, expectedHorizontal, accuracy: 1e-3)

        // 1 サンプルのみの境界で GPS 速度時間は 0 秒
        let singleSummary = DrivingBehaviorElevationAnalyzer.analyze(
            samples: [samplesAllowed[0]],
            steepUphillGradePercent: 4.0,
            lowSpeedThresholdKmh: 20.0
        )
        XCTAssertEqual(singleSummary.gpsSpeedTotalSeconds, 0.0, accuracy: 1e-9)
    }

    /// 運転スタイル集計（車速・1 秒バケット RPM/負荷）が 15 秒上限を境に疎点許容と途絶 0 秒除外を切り替えることを検証します。
    ///
    /// 責務: 14 秒ギャップを時間積分に算入し、16 秒ギャップを車速積分・高回転/高負荷滞在時間から除外することを確認します。
    func testStyleAnalyzerAdaptiveGapAllows14sAndExcludes16sOutage() {
        let offsetsAllowed: [TimeInterval] = [0, 5, 10, 24, 29]
        let offsetsDropped: [TimeInterval] = [0, 5, 10, 26, 31]

        let allowedSamples = buildConstantStyleSamples(offsets: offsetsAllowed, speedKmh: 36.0, rpm: 5000.0, load: 80.0)
        let droppedSamples = buildConstantStyleSamples(offsets: offsetsDropped, speedKmh: 36.0, rpm: 5000.0, load: 80.0)

        let config = DrivingBehaviorAnalysisConfiguration()
        let aggAllowed = DrivingBehaviorStyleAnalyzer.analyze(
            sessions: [DrivingBehaviorSessionInput(startedAt: baseDate, telemetrySamples: allowedSamples)],
            configuration: config
        )
        let aggDropped = DrivingBehaviorStyleAnalyzer.analyze(
            sessions: [DrivingBehaviorSessionInput(startedAt: baseDate, telemetrySamples: droppedSamples)],
            configuration: config
        )

        // 車速時間積分（36 km/h = 10 m/s）: 29s -> 0.29 km, 15s -> 0.15 km
        XCTAssertEqual(aggAllowed.speedMeasuredDurationSeconds, 29.0, accuracy: 1e-6)
        XCTAssertEqual(aggAllowed.speedIntegratedDistanceKm, 0.29, accuracy: 1e-6)
        XCTAssertEqual(aggDropped.speedMeasuredDurationSeconds, 15.0, accuracy: 1e-6)
        XCTAssertEqual(aggDropped.speedIntegratedDistanceKm, 0.15, accuracy: 1e-6)

        // 1 秒バケット統合（末尾バケット +1.0s 含む）: 30s vs 16s
        XCTAssertEqual(aggAllowed.highRPMDurationSeconds, 30.0, accuracy: 1e-6)
        XCTAssertEqual(aggAllowed.highLoadDurationSeconds, 30.0, accuracy: 1e-6)
        XCTAssertEqual(aggAllowed.highRPMOrLoadDurationSeconds, 30.0, accuracy: 1e-6)
        XCTAssertEqual(aggDropped.highRPMDurationSeconds, 16.0, accuracy: 1e-6)
        XCTAssertEqual(aggDropped.highLoadDurationSeconds, 16.0, accuracy: 1e-6)
        XCTAssertEqual(aggDropped.highRPMOrLoadDurationSeconds, 16.0, accuracy: 1e-6)
    }

    /// 通信途絶またぎ区間で速度積分・急加減速微分・定速巡航判定が非破壊であることを検証します。
    ///
    /// 責務: 16 秒の通信途絶前後の通常区間では急加減速と定速巡航が正確に計数され、途絶区間自体は微分・積分されないことを確認します。
    func testDerivativeAndIntegrationRemainNonDestructiveAcrossOutageGap() {
        // t=0..3: 急加速 (0 -> 20 in 1s) と定速巡航 (60 -> 60 -> 60 in 1s 刻み)
        // t=3..19: 16 秒の途絶 (dt = 0, rawDt = 16 > 3.0 -> 微分・積分ともに無視)
        // t=19..21: 急加速 (20 -> 40 in 1s) と急減速 (40 -> 20 in 1s)
        let speedPoints: [(TimeInterval, Double)] = [
            (0.0, 0.0),
            (1.0, 20.0),
            (2.0, 60.0),
            (3.0, 60.0),
            (19.0, 20.0),
            (20.0, 40.0),
            (21.0, 20.0)
        ]
        let telemetry = speedPoints.enumerated().map { idx, point in
            makeTelemetry(sequence: Int64(idx + 1), offsetSeconds: point.0, request: speedPID, value: point.1)
        }
        let session = DrivingBehaviorSessionInput(startedAt: baseDate, telemetrySamples: telemetry)
        let styleAggregate = DrivingBehaviorStyleAnalyzer.analyze(
            sessions: [session],
            configuration: DrivingBehaviorAnalysisConfiguration()
        )
        let result = policy.analyze(sessions: [session])

        // 0->1: 0->20 (+5.56 m/s^2, harsh accel #1), 1->2: 20->60 (+11.1 m/s^2, within 2s cooldown),
        // 2->3: 60->60 (steady 1.0s), 3->19: 16s outage (0s), 19->20: 20->40 (harsh accel #2), 20->21: 40->20 (harsh brake #1)
        XCTAssertEqual(result.drivingStyle.harshAccelerationCount, 2)
        XCTAssertEqual(result.drivingStyle.harshBrakingCount, 1)
        XCTAssertEqual(result.drivingStyle.steadyCruiseDurationSeconds, 1.0, accuracy: 1e-6)
        // StyleAnalyzer 積分距離: (10 + 40 + 60 + 0 + 30 + 30) / 3600 = 170 / 3600 km
        XCTAssertEqual(styleAggregate.speedIntegratedDistanceKm, 170.0 / 3600.0, accuracy: 1e-6)
    }

    /// 3 指標（車速・RPM・負荷）の等値サンプル列を構築します。
    ///
    /// 責務: 指定時刻配列から車速・回転数・負荷サンプル群を一括生成します。
    private func buildConstantStyleSamples(
        offsets: [TimeInterval],
        speedKmh: Double,
        rpm: Double,
        load: Double
    ) -> [SessionTelemetrySampleInput] {
        var samples: [SessionTelemetrySampleInput] = []
        var seq: Int64 = 1
        for offset in offsets {
            samples.append(makeTelemetry(sequence: seq, offsetSeconds: offset, request: speedPID, value: speedKmh))
            samples.append(makeTelemetry(sequence: seq + 1, offsetSeconds: offset, request: rpmPID, value: rpm))
            samples.append(makeTelemetry(sequence: seq + 2, offsetSeconds: offset, request: loadPID, value: load))
            seq += 3
        }
        return samples
    }
}
