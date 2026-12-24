import Foundation
import XCTest
@testable import ZD8Domain

/// `SessionTelemetryObservationPolicy`、ロバスト統計、注目イベント、環境要約の単一セッション分析を検証します。
final class SessionTelemetryObservationPolicyTests: XCTestCase {
    private let policy = SessionTelemetryObservationPolicy()
    private let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

    /// 0件・非有限・1件・複数件のロバスト統計（p50/p95/min/max/IQR/MAD）を検証します。
    ///
    /// 責務: 空や非有限のみで `nil` を返し、1件時と複数件時で線形補間分位とMADを正確に算出することを確認します。
    func testTelemetryMetricStatisticsHandlesZeroOneAndMultipleSamples() {
        XCTAssertNil(TelemetryMetricStatistics.compute(from: []))
        XCTAssertNil(TelemetryMetricStatistics.compute(from: [.nan, .infinity, -.infinity]))
        XCTAssertEqual(TelemetryMetricStatistics.quantile([], ratio: 0.5), 0)
        XCTAssertEqual(TelemetryMetricStatistics.quantile([10, 20], ratio: -0.5), 10)
        XCTAssertEqual(TelemetryMetricStatistics.quantile([10, 20], ratio: 1.5), 20)

        let single = TelemetryMetricStatistics.compute(from: [42.0], excludedOutOfRangeCount: -3)
        XCTAssertEqual(single?.median, 42.0)
        XCTAssertEqual(single?.p95, 42.0)
        XCTAssertEqual(single?.minimum, 42.0)
        XCTAssertEqual(single?.maximum, 42.0)
        XCTAssertEqual(single?.iqr, 0)
        XCTAssertEqual(single?.mad, 0)
        XCTAssertEqual(single?.sampleCount, 1)
        XCTAssertEqual(single?.excludedOutOfRangeCount, 0)
        XCTAssertEqual(single?.latestValue, 42.0)

        let multi = TelemetryMetricStatistics.compute(from: [50, 10, .nan, 40, 20, 30], excludedOutOfRangeCount: 2)
        XCTAssertEqual(multi?.median, 30.0)
        XCTAssertEqual(multi?.p95 ?? 0, 48.0, accuracy: 1e-9)
        XCTAssertEqual(multi?.minimum, 10.0)
        XCTAssertEqual(multi?.maximum, 50.0)
        XCTAssertEqual(multi?.iqr, 20.0)
        XCTAssertEqual(multi?.mad, 10.0)
        XCTAssertEqual(multi?.sampleCount, 5)
        XCTAssertEqual(multi?.excludedOutOfRangeCount, 2)
        XCTAssertEqual(multi?.latestValue, 30.0)
    }

    /// 入力サンプル0件時に5系統すべてが欠損扱い・`.insufficientData` で返ることを検証します。
    ///
    /// 責務: 空セッションで0埋めせず、5系統すべてと全体のカバレッジ・走行タイプが `.insufficientData` になることを確認します。
    func testObserveEmptySessionProducesFiveInsufficientSystems() {
        let observation = policy.observe(
            samples: [],
            startedAt: baseDate,
            endedAt: nil,
            distanceKilometers: -5.0
        )

        XCTAssertEqual(observation.durationSeconds, 0)
        XCTAssertNil(observation.distanceKilometers)
        XCTAssertEqual(observation.drivingType, .insufficientData)
        XCTAssertEqual(observation.systemObservations.count, 5)
        XCTAssertEqual(observation.coverage.status, .insufficientData)
        XCTAssertEqual(observation.totalInputRowCount, 0)
        XCTAssertEqual(observation.validNumericSampleCount, 0)
        XCTAssertTrue(observation.highlightEvents.isEmpty)
        XCTAssertNil(observation.metricObservation(for: OBDPIDRequest(service: 0x01, pid: 0x05)))
        for systemObs in observation.systemObservations {
            XCTAssertEqual(systemObs.coverage.status, .insufficientData)
            XCTAssertTrue(systemObs.allMetrics.isEmpty)
        }
    }

    /// 未デコード・非有限値・定義範囲外が0埋めされず除外計上され、時系列順序で統計化されることを検証します。
    ///
    /// 責務: `isDecodable == false`、`!isFinite`、範囲外値が統計から除外され件数のみ透明計上されることを確認します。
    func testExcludesNonDecodableNonFiniteAndOutOfRangeWithoutZeroFill() {
        let coolant = OBDPIDRequest(service: 0x01, pid: 0x05)
        let samples: [SessionTelemetrySampleInput] = [
            sample(0, at: 10, request: coolant, value: 90, min: -40, max: 215, nameKey: ""),
            sample(1, at: 10, request: coolant, value: 94, min: -40, max: 215, nameKey: nil),
            sample(2, at: 15, request: coolant, value: nil, isDecodable: false),
            sample(3, at: 16, request: coolant, value: 85, isDecodable: false),
            sample(4, at: 20, request: coolant, value: .nan, min: -40, max: 215),
            sample(5, at: 21, request: coolant, value: .infinity, min: -40, max: 215),
            sample(6, at: 22, request: coolant, value: -41, min: -40, max: 215),
            sample(7, at: 23, request: coolant, value: 216, min: -40, max: 215),
            sample(8, at: 30, request: coolant, value: 92, min: -40, max: 215)
        ]

        let observation = policy.observe(samples: samples, startedAt: baseDate)
        let metric = observation.metricObservation(for: coolant)
        let thermal = observation.systemObservation(for: .thermalManagement)

        XCTAssertEqual(observation.totalInputRowCount, 9)
        XCTAssertEqual(observation.validNumericSampleCount, 3)
        XCTAssertEqual(observation.nonDecodableSampleCount, 2)
        XCTAssertEqual(observation.excludedOutOfRangeCount, 4)
        XCTAssertEqual(observation.durationSeconds, 30)
        XCTAssertEqual(metric?.nameKey, "obd.pid.01.05.name")
        XCTAssertEqual(metric?.statistics.sampleCount, 3)
        XCTAssertEqual(metric?.statistics.minimum, 90)
        XCTAssertEqual(metric?.statistics.maximum, 94)
        XCTAssertEqual(metric?.statistics.median, 92)
        XCTAssertEqual(metric?.statistics.latestValue, 92)
        XCTAssertEqual(metric?.peakObservedAt, baseDate.addingTimeInterval(10))
        XCTAssertEqual(metric?.minimumObservedAt, baseDate.addingTimeInterval(10))
        XCTAssertEqual(thermal?.coverage.excludedOutOfRangeCount, 4)
        XCTAssertEqual(thermal?.coverage.status, .partial)
    }

    /// 走行タイプ5区分（`.insufficientData`, `.shortIdleOrCheck`, `.highwayCruising`, `.spiritedWinding`, `.cityStopAndGo`）を検証します。
    ///
    /// 責務: 速度・回転数・負荷・時間・距離の各境界と停車空吹かし抑制が仕様どおり分類されることを確認します。
    func testClassifiesAllFiveDrivingTypes() {
        XCTAssertEqual(SessionDrivingType.cityStopAndGo.localizationKey, "analysis.driving_type.cityStopAndGo")

        let shortTest = policy.observe(
            samples: [sample(0, at: 5, request: OBDPIDRequest(service: 0x01, pid: 0x0D), value: 30)],
            startedAt: baseDate,
            endedAt: baseDate.addingTimeInterval(20)
        )
        XCTAssertEqual(shortTest.drivingType, .insufficientData)

        let idleRevving = policy.observe(
            samples: makeDriveSamples(speeds: [0, 0, 5, 10], rpms: [800, 3000, 5500, 6200], loads: [15, 40, 70, 80]),
            startedAt: baseDate,
            endedAt: baseDate.addingTimeInterval(300),
            distanceKilometers: 0.2
        )
        XCTAssertEqual(idleRevving.drivingType, .shortIdleOrCheck)

        let highway = policy.observe(
            samples: makeDriveSamples(speeds: [82, 85, 88, 90, 86], rpms: [2100, 2200, 2250, 2300, 2200], loads: [35, 38, 40, 42, 39]),
            startedAt: baseDate,
            endedAt: baseDate.addingTimeInterval(600),
            distanceKilometers: 14.0
        )
        XCTAssertEqual(highway.drivingType, .highwayCruising)

        let winding = policy.observe(
            samples: makeDriveSamples(speeds: [35, 48, 62, 55, 40], rpms: [2500, 3800, 5200, 4800, 3100], loads: [40, 65, 85, 78, 50]),
            startedAt: baseDate,
            endedAt: baseDate.addingTimeInterval(600),
            distanceKilometers: 8.0
        )
        XCTAssertEqual(winding.drivingType, .spiritedWinding)

        let city = policy.observe(
            samples: makeDriveSamples(speeds: [0, 25, 42, 30, 15], rpms: [750, 1800, 2600, 2100, 1200], loads: [20, 35, 50, 38, 25]),
            startedAt: baseDate,
            endedAt: baseDate.addingTimeInterval(600),
            distanceKilometers: 4.5
        )
        XCTAssertEqual(city.drivingType, .cityStopAndGo)
    }

    /// 車速PID欠測時の保守的な走行タイプ判定を検証します。
    ///
    /// 責務: 車速PIDが無い場合でも距離・時間に基づく実走行裏付けの有無で高負荷判定・市街地・点検を安全に分けることを確認します。
    func testConservativeDrivingTypeWhenVehicleSpeedPIDIsMissing() {
        let highRPM = makeDriveSamples(speeds: [], rpms: [1500, 3200, 4800, 5200], loads: [30, 60, 82, 85])

        let movingByDistance = policy.observe(
            samples: highRPM,
            startedAt: baseDate,
            endedAt: baseDate.addingTimeInterval(360),
            distanceKilometers: 3.0
        )
        XCTAssertEqual(movingByDistance.drivingType, .spiritedWinding)

        let noDistanceHighRPM = policy.observe(
            samples: highRPM,
            startedAt: baseDate,
            endedAt: baseDate.addingTimeInterval(360),
            distanceKilometers: nil
        )
        XCTAssertEqual(noDistanceHighRPM.drivingType, .shortIdleOrCheck)

        let slowAverageByDistance = policy.observe(
            samples: makeDriveSamples(speeds: [], rpms: [900, 1400, 1800, 1600], loads: [20, 30, 40, 35]),
            startedAt: baseDate,
            endedAt: baseDate.addingTimeInterval(600),
            distanceKilometers: 2.0
        )
        XCTAssertEqual(slowAverageByDistance.drivingType, .cityStopAndGo)
    }

    /// 注目イベントの実時刻抽出・注意閾値判定・MIL距離0除外・並び順を検証します。
    ///
    /// 責務: 高温・低電圧等のピーク時刻と注意度区分が実測値に基づき抽出され、MIL距離0が除外されることを確認します。
    func testExtractsHighlightEventsWithRealTimestampsAndSeverities() {
        let coolant = OBDPIDRequest(service: 0x01, pid: 0x05)
        let voltage = OBDPIDRequest(service: 0x01, pid: 0x42)
        let speed = OBDPIDRequest(service: 0x01, pid: 0x0D)
        let milDist = OBDPIDRequest(service: 0x01, pid: 0x21)
        let atfTemp = OBDPIDRequest(service: 0x21, pid: 0x17)

        let samples: [SessionTelemetrySampleInput] = [
            sample(0, at: 10, request: coolant, value: 88, unit: "°C"),
            sample(1, at: 50, request: coolant, value: 108, unit: "°C"),
            sample(2, at: 20, request: voltage, value: 13.8, unit: "V"),
            sample(3, at: 30, request: voltage, value: 11.4, unit: "V"),
            sample(4, at: 40, request: speed, value: 78, unit: "km/h"),
            sample(5, at: 45, request: milDist, value: 0, unit: "km"),
            sample(6, at: 60, request: atfTemp, value: 116, unit: "°C")
        ]

        let observation = policy.observe(samples: samples, startedAt: baseDate)
        let events = observation.highlightEvents

        XCTAssertFalse(events.contains { $0.eventKind == .milDistanceDetected })
        XCTAssertEqual(events.count, 4)
        XCTAssertEqual(events[0].eventKind, .batteryVoltageLow)
        XCTAssertEqual(events[0].severity, .attentionPeak)
        XCTAssertEqual(events[0].observedAt, baseDate.addingTimeInterval(30))
        XCTAssertEqual(events[0].evidenceValue, 11.4)
        XCTAssertEqual(events[1].eventKind, .coolantTemperaturePeak)
        XCTAssertEqual(events[1].severity, .attentionPeak)
        XCTAssertEqual(events[1].observedAt, baseDate.addingTimeInterval(50))
        XCTAssertEqual(events[2].eventKind, .atfTemperaturePeak)
        XCTAssertEqual(events[2].severity, .attentionPeak)
        XCTAssertEqual(events[3].eventKind, .vehicleSpeedPeak)
        XCTAssertEqual(events[3].severity, .info)
        XCTAssertEqual(events[3].eventKind.localizationKey, "analysis.highlight_event.vehicleSpeedPeak")
    }

    /// 全5系統の基準PID取得による `.sufficient` 判定と、`DrivingEnvironmentSnapshot` からの環境要約構築を検証します。
    ///
    /// 責務: 全15基準PIDが揃うと全体 `.sufficient` になり、OBD外気温フォールバック付きで安全環境要約が構築されることを確認します。
    func testSufficientCoverageAndEnvironmentSummaryFallback() throws {
        var samples: [SessionTelemetrySampleInput] = []
        var seq: Int64 = 0
        for system in TelemetryObservationSystem.allCases {
            for req in system.baselineExpectedRequests {
                let value: Double = req == OBDPIDRequest(service: 0x01, pid: 0x46) ? 18.0 : 10.0
                samples.append(sample(seq, at: Double(seq) * 5.0, request: req, value: value))
                seq += 1
            }
        }
        let coord = try XCTUnwrap(GeoCoordinate(latitude: 35.68, longitude: 139.76))
        let envSamples = [
            DrivingEnvironmentSample(
                sequence: 0,
                coordinate: coord,
                observedAt: baseDate,
                distanceFromStartMeters: 0,
                temperatureCelsius: nil,
                precipitationIntensityMillimetersPerHour: 1.5,
                windSpeedMetersPerSecond: 6.0,
                windProjection: DrivingEnvironmentWindProjection(
                    headwindMetersPerSecond: 3.0,
                    crosswindMetersPerSecond: -8.5,
                    relativeAngleDegrees: 70
                )
            )
        ]
        let snapshot = try XCTUnwrap(
            DrivingEnvironmentSnapshot(
                sessionID: ConnectionSessionID(),
                accountIdentifier: "acc-1",
                fetchedAt: baseDate,
                samplingStrategy: .everyFiveKilometers,
                totalDistanceMeters: 5000,
                samples: envSamples
            )
        )

        let observation = policy.observe(
            samples: samples,
            startedAt: baseDate,
            endedAt: baseDate.addingTimeInterval(300),
            environmentSnapshot: snapshot
        )

        XCTAssertEqual(observation.coverage.status, .sufficient)
        XCTAssertEqual(observation.coverage.observedPIDCount, 15)
        XCTAssertTrue(observation.coverage.missingBaselinePIDs.isEmpty)
        XCTAssertEqual(observation.environmentSummary?.averageTemperatureCelsius, 18.0)
        XCTAssertEqual(observation.environmentSummary?.hasRain, true)
        XCTAssertEqual(observation.environmentSummary?.isRainOrStrongWind, true)
        XCTAssertEqual(observation.environmentSummary?.averageHeadwindMetersPerSecond, 3.0)
        XCTAssertEqual(observation.environmentSummary?.maxCrosswindMetersPerSecond, 8.5)

        let explicit = SessionTelemetryEnvironmentSummary(averageTemperatureCelsius: 22.0, hasRain: false, maxWindSpeedMetersPerSecond: 7.9)
        XCTAssertFalse(explicit.isRainOrStrongWind)
        let explicitWindBorder = SessionTelemetryEnvironmentSummary(hasRain: false, maxWindSpeedMetersPerSecond: 8.0)
        XCTAssertTrue(explicitWindBorder.isRainOrStrongWind)
        let overridden = policy.observe(samples: samples, startedAt: baseDate, environmentSnapshot: snapshot, environmentSummary: explicit)
        XCTAssertEqual(overridden.environmentSummary, explicit)
    }

    /// `.experimental` サンプルが統計・注目イベント・走行タイプ・環境・継続時間から完全除外されることを検証します。
    ///
    /// 責務: `.experimental` が異常値や未デコードを含んでも `totalInputRowCount` 以外の全集計から除外され、16bit拡張指標の注目抽出が動くことを確認します。
    func testExcludesExperimentalSamplesCompletelyFromStatsAndHighlights() {
        let stdCoolant = OBDPIDRequest(service: 0x01, pid: 0x05)
        let extATF = OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)
        let stdOilTemp = OBDPIDRequest(service: 0x01, pid: 0x5C)

        let samples: [SessionTelemetrySampleInput] = [
            experimentalSample(
                0, offset: 10, request: stdCoolant, nameKey: "obd.pid.01.05.name",
                value: 88, canonicalKey: "engine_coolant_temperature", status: .verified
            ),
            experimentalSample(
                1, offset: 20, request: extATF, nameKey: "obd.pid.zd8.atf.name",
                value: 118, canonicalKey: "at_fluid_temperature", status: .verified
            ),
            experimentalSample(
                2, offset: 500, request: stdCoolant, nameKey: "obd.pid.01.05.name",
                value: 199, canonicalKey: "engine_coolant_temperature", status: .experimental
            ),
            experimentalSample(
                3, offset: 550, request: stdOilTemp, nameKey: "obd.pid.01.5C.name",
                value: 140, canonicalKey: "engine_oil_temperature", status: .experimental
            ),
            experimentalSample(
                4, offset: 600, request: OBDPIDRequest(service: 0x01, pid: 0x46), nameKey: nil,
                value: nil, canonicalKey: nil, status: .experimental, isDecodable: false
            ),
            experimentalSample(
                5, offset: 700, request: OBDPIDRequest(service: 0x22, pid: 0x1099, header: 0x7A2), nameKey: nil,
                value: 999, canonicalKey: nil, status: .experimental, min: 0, max: 100
            )
        ]

        let observation = policy.observe(samples: samples, startedAt: baseDate, distanceKilometers: 0.3)

        XCTAssertEqual(observation.totalInputRowCount, 6)
        XCTAssertEqual(observation.validNumericSampleCount, 2)
        XCTAssertEqual(observation.nonDecodableSampleCount, 0)
        XCTAssertEqual(observation.excludedOutOfRangeCount, 0)
        XCTAssertEqual(observation.durationSeconds, 20.0, accuracy: 1e-9)
        XCTAssertEqual(observation.metricObservation(for: stdCoolant)?.statistics.maximum, 88)
        XCTAssertNil(observation.metricObservation(for: stdOilTemp))
        XCTAssertFalse(observation.highlightEvents.contains { $0.eventKind == .oilTemperaturePeak })
        XCTAssertEqual(observation.highlightEvents.first { $0.eventKind == .coolantTemperaturePeak }?.severity, .info)
        XCTAssertEqual(observation.highlightEvents.first { $0.eventKind == .atfTemperaturePeak }?.severity, .attentionPeak)
    }

    /// 3分未満・0.5km未満の走行データが `.shortIdleOrCheck` と判定されることを検証します。
    ///
    /// 責務: 走行タイプ判定の短時間・短距離点検境界を確認します。
    func testClassifiesShortDurationAndDistanceAsShortIdleOrCheck() {
        let shortCheck = policy.observe(
            samples: makeDriveSamples(speeds: [5, 10], rpms: [800, 1200], loads: [15, 20]),
            startedAt: baseDate,
            endedAt: baseDate.addingTimeInterval(90),
            distanceKilometers: 0.2
        )
        XCTAssertEqual(shortCheck.drivingType, .shortIdleOrCheck)
    }

    private func experimentalSample(
        _ sequence: Int64,
        offset: TimeInterval,
        request: OBDPIDRequest,
        nameKey: String?,
        value: Double?,
        canonicalKey: String?,
        status: OBDPIDVerificationStatus,
        isDecodable: Bool = true,
        min: Double? = nil,
        max: Double? = nil
    ) -> SessionTelemetrySampleInput {
        SessionTelemetrySampleInput(
            sequence: sequence,
            observedAt: baseDate.addingTimeInterval(offset),
            request: request,
            nameKey: nameKey,
            value: value,
            unit: "°C",
            minimumValue: min,
            maximumValue: max,
            canonicalMetricKey: canonicalKey,
            verificationStatus: status,
            isDecodable: isDecodable
        )
    }

    /// テスト用の `SessionTelemetrySampleInput` を組み立てます。
    ///
    /// 責務: 観察入力テストデータを簡潔に生成します。
    private func sample(
        _ sequence: Int64,
        at offsetSeconds: TimeInterval,
        request: OBDPIDRequest,
        value: Double?,
        unit: String? = nil,
        min: Double? = nil,
        max: Double? = nil,
        nameKey: String? = "test.key",
        isDecodable: Bool = true
    ) -> SessionTelemetrySampleInput {
        SessionTelemetrySampleInput(
            sequence: sequence,
            observedAt: baseDate.addingTimeInterval(offsetSeconds),
            request: request,
            nameKey: nameKey,
            value: value,
            unit: unit,
            minimumValue: min,
            maximumValue: max,
            isDecodable: isDecodable
        )
    }

    /// 走行タイプ判定用の車速・回転数・負荷サンプル列を生成します。
    ///
    /// 責務: 3指標の時系列サンプルを等間隔で組み立てます。
    private func makeDriveSamples(speeds: [Double], rpms: [Double], loads: [Double]) -> [SessionTelemetrySampleInput] {
        var result: [SessionTelemetrySampleInput] = []
        var seq: Int64 = 0
        for (idx, v) in speeds.enumerated() {
            result.append(sample(seq, at: Double(idx * 10), request: OBDPIDRequest(service: 0x01, pid: 0x0D), value: v))
            seq += 1
        }
        for (idx, v) in rpms.enumerated() {
            result.append(sample(seq, at: Double(idx * 10), request: OBDPIDRequest(service: 0x01, pid: 0x0C), value: v))
            seq += 1
        }
        for (idx, v) in loads.enumerated() {
            result.append(sample(seq, at: Double(idx * 10), request: OBDPIDRequest(service: 0x01, pid: 0x04), value: v))
            seq += 1
        }
        return result
    }
}
