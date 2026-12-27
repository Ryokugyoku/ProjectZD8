import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `AnalysisWorkspaceSnapshotBuilder` の全 6 系統統合・拡張不調兆候反映・AT 油温早期検知・フィルタ再集計を検証します。
final class AnalysisWorkspaceSnapshotBuilderTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_760_200_000)
    private let account = "snapshot-builder-test"
    private let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return cal
    }()

    /// 空セッション入力時に全系統が `.insufficientData` となり未ダウンロード見積りが 0 になることを検証します。
    ///
    /// 責務: 0 件入力時の安全な初期スナップショット生成を確認します。
    func testBuildWithEmptySessionsReturnsInsufficientDataAndZeroPendingEstimate() {
        let vehicle = VehicleProfile(vin: "JF1ZD8SNAP0000001", name: "ZD8 Test")
        let snapshot = AnalysisWorkspaceSnapshotBuilder.build(makeInput(vehicle: vehicle, sessions: []))

        XCTAssertEqual(snapshot.vehicleID, vehicle.id)
        XCTAssertEqual(snapshot.totalVehicleSessionCount, 0)
        XCTAssertEqual(snapshot.filteredSessionCount, 0)
        XCTAssertEqual(snapshot.analyzedSessionCount, 0)
        XCTAssertEqual(snapshot.pendingDownloadEstimate.totalCount, 0)
        XCTAssertNil(snapshot.hubSummary.overallObservationStabilityScore)
        XCTAssertEqual(snapshot.hubSummary.stabilityTrend, .insufficientData)
        XCTAssertTrue(snapshot.hubSummary.systemCards.allSatisfy {
            !$0.hasData && $0.highlightSummaryKey == "analysis.hub.system.insufficient_data"
        })
    }

    /// 拡張 PID に異常兆候がない場合に標準スコア・注目件数・重みが 100% 不変維持されることを検証します。
    ///
    /// 責務: 正常範囲の拡張 PID を追加しても第 1 層ハブの観察安定スコアおよび注目件数が変化しないことを確認します。
    func testBuildPreservesStandardHubScoreWhenExtendedPIDsAreNormalOrAbsent() throws {
        let vehicle = VehicleProfile(vin: "JF1ZD8SNAP0000002", name: "ZD8 Normal")
        let standardOnlySamples = makeHealthyStandardSamples()
        let normalExtendedSamples = standardOnlySamples + [
            makeSample(seq: 101, offset: 0, req: OBDPIDRequest(service: 0x22, pid: 0x1018, header: 0x7E0), key: .cylinderRoughnessCyl1, value: 1.0),
            makeSample(seq: 102, offset: 0, req: OBDPIDRequest(service: 0x22, pid: 0x1019, header: 0x7E0), key: .misfireCountCyl1, value: 0.0),
            makeSample(seq: 103, offset: 0, req: OBDPIDRequest(service: 0x01, pid: 0x3C), key: .catalystTemperatureB1S1, value: 450.0),
            makeSample(seq: 104, offset: 0, req: OBDPIDRequest(service: 0x22, pid: 0x1035, header: 0x7A3), key: .linePressure, value: 800.0, unit: "kPa"),
            makeSample(seq: 105, offset: 0, req: OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0), key: .steeringAngle, value: 3.0),
            makeSample(seq: 106, offset: 0, req: OBDPIDRequest(service: 0x22, pid: 0x1052, header: 0x7E0), key: .batterySOC, value: 85.0)
        ]

        let baselineSession = makeCachedSession(
            offset: 0,
            duration: 1_800,
            distanceKilometers: 30.0,
            samples: standardOnlySamples,
            electricalSamples: makeHealthyElectricalSamples()
        )
        let extendedSession = makeCachedSession(
            offset: 0,
            duration: 1_800,
            distanceKilometers: 30.0,
            samples: normalExtendedSamples,
            electricalSamples: makeHealthyElectricalSamples()
        )

        let baselineSnapshot = AnalysisWorkspaceSnapshotBuilder.build(makeInput(vehicle: vehicle, sessions: [baselineSession]))
        let extendedSnapshot = AnalysisWorkspaceSnapshotBuilder.build(makeInput(vehicle: vehicle, sessions: [extendedSession]))

        XCTAssertEqual(
            try XCTUnwrap(extendedSnapshot.hubSummary.overallObservationStabilityScore),
            try XCTUnwrap(baselineSnapshot.hubSummary.overallObservationStabilityScore),
            accuracy: 1e-9
        )
        XCTAssertEqual(extendedSnapshot.hubSummary.totalAttentionTopicCount, baselineSnapshot.hubSummary.totalAttentionTopicCount)

        for (baseCard, extCard) in zip(baselineSnapshot.hubSummary.systemCards, extendedSnapshot.hubSummary.systemCards) {
            XCTAssertEqual(extCard.kind, baseCard.kind)
            XCTAssertEqual(extCard.observationStabilityScore, baseCard.observationStabilityScore)
            XCTAssertEqual(extCard.attentionTopicCount, baseCard.attentionTopicCount)
            XCTAssertEqual(extCard.highlightSummaryKey, baseCard.highlightSummaryKey)
            XCTAssertEqual(extCard.weightUsed, baseCard.weightUsed)
        }
    }

    /// 拡張 PID の早期不調兆候が第 1 層ハブのスコア・注目件数・ハイライトキーへ反映されることを検証します。
    ///
    /// 責務: 気筒別失火およびバッテリー SOC 低下が、標準指標が正常であってもハブカードへ反映されることを確認します。
    func testBuildReflectsExtendedHealthSignalsIntoFirstLayerHub() throws {
        let vehicle = VehicleProfile(vin: "JF1ZD8SNAP0000003", name: "ZD8 Abnormal")
        let samples = makeHealthyStandardSamples() + [
            makeSample(seq: 101, offset: 0, req: OBDPIDRequest(service: 0x22, pid: 0x1019, header: 0x7E0), key: .misfireCountCyl1, value: 0.0),
            makeSample(seq: 102, offset: 1, req: OBDPIDRequest(service: 0x22, pid: 0x1019, header: 0x7E0), key: .misfireCountCyl1, value: 3.0),
            makeSample(seq: 103, offset: 0, req: OBDPIDRequest(service: 0x22, pid: 0x1052, header: 0x7E0), key: .batterySOC, value: 45.0)
        ]
        let baseline = AnalysisWorkspaceSnapshotBuilder.build(makeInput(
            vehicle: vehicle,
            sessions: [makeCachedSession(
                offset: 0, duration: 1_800, distanceKilometers: 30.0,
                samples: makeHealthyStandardSamples(), electricalSamples: makeHealthyElectricalSamples()
            )]
        ))
        let withAbnormal = AnalysisWorkspaceSnapshotBuilder.build(makeInput(
            vehicle: vehicle,
            sessions: [makeCachedSession(
                offset: 0, duration: 1_800, distanceKilometers: 30.0,
                samples: samples, electricalSamples: makeHealthyElectricalSamples()
            )]
        ))

        let baseEngine = try XCTUnwrap(baseline.hubSummary.systemCards.first { $0.kind == .engine })
        let abnormalEngine = try XCTUnwrap(withAbnormal.hubSummary.systemCards.first { $0.kind == .engine })
        XCTAssertEqual(
            try XCTUnwrap(abnormalEngine.observationStabilityScore),
            try XCTUnwrap(baseEngine.observationStabilityScore) - 20.0,
            accuracy: 1e-9
        )
        XCTAssertEqual(abnormalEngine.attentionTopicCount, baseEngine.attentionTopicCount + 1)
        XCTAssertEqual(abnormalEngine.highlightSummaryKey, "analysis.hub.system.engine.highlight.attention")

        let baseElectrical = try XCTUnwrap(baseline.hubSummary.systemCards.first { $0.kind == .electrical })
        let abnormalElectrical = try XCTUnwrap(withAbnormal.hubSummary.systemCards.first { $0.kind == .electrical })
        XCTAssertEqual(
            try XCTUnwrap(abnormalElectrical.observationStabilityScore),
            try XCTUnwrap(baseElectrical.observationStabilityScore) - 15.0,
            accuracy: 1e-9
        )
        XCTAssertEqual(abnormalElectrical.attentionTopicCount, baseElectrical.attentionTopicCount + 1)
        XCTAssertEqual(abnormalElectrical.highlightSummaryKey, "analysis.hub.system.electrical.highlight.attention")
        XCTAssertEqual(withAbnormal.hubSummary.totalAttentionTopicCount, baseline.hubSummary.totalAttentionTopicCount + 2)
    }

    /// 標準 PID 不在で拡張データのみを保持する系統（`hasExtendedDataOnly == true`）での兆候有無分岐を検証します。
    ///
    /// 責務: 拡張のみ系統で兆候あり時は attention キーと件数が反映され、兆候なし時は `insufficient_data` となることを確認します。
    func testBuildReflectsExtendedOnlySystemSignalsAndNormalFallback() throws {
        let vehicle = VehicleProfile(vin: "JF1ZD8SNAP0000004", name: "ZD8 Extended Only")
        let samples = [
            makeSample(seq: 1, offset: 0, req: OBDPIDRequest(service: 0x01, pid: 0x3C), key: .catalystTemperatureB1S1, value: 960.0),
            makeSample(seq: 2, offset: 0, req: OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0), key: .steeringAngle, value: 4.0)
        ]
        let snapshot = AnalysisWorkspaceSnapshotBuilder.build(makeInput(
            vehicle: vehicle,
            sessions: [makeCachedSession(offset: 0, samples: samples)]
        ))

        let thermalCard = try XCTUnwrap(snapshot.hubSummary.systemCards.first { $0.kind == .thermalManagement })
        XCTAssertTrue(thermalCard.hasData)
        XCTAssertNil(thermalCard.observationStabilityScore)
        XCTAssertEqual(thermalCard.stabilityTrend, .insufficientData)
        XCTAssertEqual(thermalCard.attentionTopicCount, 1)
        XCTAssertEqual(thermalCard.highlightSummaryKey, "analysis.hub.system.thermal.highlight.attention")

        let drivingCard = try XCTUnwrap(snapshot.hubSummary.systemCards.first { $0.kind == .drivingBehavior })
        XCTAssertTrue(drivingCard.hasData)
        XCTAssertNil(drivingCard.observationStabilityScore)
        XCTAssertEqual(drivingCard.stabilityTrend, .insufficientData)
        XCTAssertEqual(drivingCard.attentionTopicCount, 0)
        XCTAssertEqual(drivingCard.highlightSummaryKey, "analysis.hub.system.insufficient_data")
    }

    /// AT フルード温度高油温（`maxTemp >= 110.0` または `highTemperatureRatio > 0.02`）での早期検知と境界未満非検知を検証します。
    ///
    /// 責務: `109.9°C` では誤検知せず、`110.0°C` ピーク到達および高滞在率時に確実に減点・注目検知されることを確認します。
    func testBuildATFluidTemperatureEarlyDetectionAndBelowThresholdNonFalsePositive() throws {
        let vehicle = VehicleProfile(
            vin: "JF1ZD8SNAP0000005",
            name: "ZD8 CVT",
            analysisPreferences: VehicleAnalysisPreferences(
                transmissionProfile: TransmissionAnalysisProfile(mode: .cvt)
            )
        )
        let atfReq = OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)

        // 1. 境界未満 (maxTemp = 109.9, highRatio = 0.0) -> 非検知
        let belowSamples = [
            makeSample(seq: 1, offset: 0, req: atfReq, key: .atFluidTemperature, value: 90.0),
            makeSample(seq: 2, offset: 10, req: atfReq, key: .atFluidTemperature, value: 109.9)
        ]
        let belowSnapshot = AnalysisWorkspaceSnapshotBuilder.build(makeInput(
            vehicle: vehicle,
            sessions: [makeCachedSession(offset: 0, samples: belowSamples)]
        ))
        let belowCard = try XCTUnwrap(belowSnapshot.hubSummary.systemCards.first { $0.kind == .drivetrain })
        XCTAssertEqual(belowCard.attentionTopicCount, 0)
        XCTAssertEqual(try XCTUnwrap(belowCard.observationStabilityScore), 100.0, accuracy: 1e-9)
        XCTAssertEqual(belowCard.highlightSummaryKey, "analysis.hub.system.drivetrain.highlight.stable")

        // 2. 瞬間ピーク 110.0°C (50秒間で 0.5秒のみ高温 = highRatio ~0.01 <= 0.02 でも maxTemp >= 110.0 で早期検知: penalty = 10.0)
        var peakSamples = (0..<50).map { sec in
            makeSample(seq: Int64(sec + 1), offset: TimeInterval(sec), req: atfReq, key: .atFluidTemperature, value: 90.0)
        }
        peakSamples.append(makeSample(seq: 51, offset: 50, req: atfReq, key: .atFluidTemperature, value: 110.0))
        let peakSnapshot = AnalysisWorkspaceSnapshotBuilder.build(makeInput(
            vehicle: vehicle,
            sessions: [makeCachedSession(offset: 0, samples: peakSamples)]
        ))
        let peakCard = try XCTUnwrap(peakSnapshot.hubSummary.systemCards.first { $0.kind == .drivetrain })
        XCTAssertEqual(peakCard.attentionTopicCount, 1)
        XCTAssertEqual(try XCTUnwrap(peakCard.observationStabilityScore), 90.0, accuracy: 1e-9)
        XCTAssertEqual(peakCard.highlightSummaryKey, "analysis.hub.system.drivetrain.highlight.attention")

        // 3. 持続的高油温 (highRatio = 0.5 > 0.02 -> penalty = max(20.0, 10.0) = 20.0)
        let sustainedSamples = [
            makeSample(seq: 1, offset: 0, req: atfReq, key: .atFluidTemperature, value: 95.0),
            makeSample(seq: 2, offset: 10, req: atfReq, key: .atFluidTemperature, value: 95.0),
            makeSample(seq: 3, offset: 20, req: atfReq, key: .atFluidTemperature, value: 115.0),
            makeSample(seq: 4, offset: 30, req: atfReq, key: .atFluidTemperature, value: 115.0)
        ]
        let sustainedSnapshot = AnalysisWorkspaceSnapshotBuilder.build(makeInput(
            vehicle: vehicle,
            sessions: [makeCachedSession(offset: 0, samples: sustainedSamples)]
        ))
        let sustainedCard = try XCTUnwrap(sustainedSnapshot.hubSummary.systemCards.first { $0.kind == .drivetrain })
        XCTAssertEqual(sustainedCard.attentionTopicCount, 1)
        XCTAssertEqual(try XCTUnwrap(sustainedCard.observationStabilityScore), 80.0, accuracy: 1e-9)
        XCTAssertEqual(sustainedCard.highlightSummaryKey, "analysis.hub.system.drivetrain.highlight.attention")
    }

    /// 期間/天候フィルタ・`.removed` 見積り・環境集計・気象補正トグルを検証します。
    ///
    /// 責務: フィルタ一致かつローカル保持セッションのみが解析へ投入され、`.removed` が見積りに計上されることを確認します。
    func testBuildFiltersPeriodWeatherPendingEstimateAndWeatherCorrectionToggle() {
        let vehicle = VehicleProfile(vin: "JF1ZD8SNAP0000006", name: "ZD8 Filter")
        let drySummary = makeEnvironmentSummary(
            temperature: 22.0, humidity: 0.4, maxHumidity: 0.45,
            pressure: 1_013.25, precipitation: 0.0, hasPrecipitation: false,
            wind: 2.0, maxWind: 3.0, code: "clear", symbol: "sun.max"
        )
        let wetSummary = makeEnvironmentSummary(
            temperature: 15.0, humidity: 0.85, maxHumidity: 0.92,
            pressure: 1_002.0, precipitation: 5.0, hasPrecipitation: true,
            wind: 8.0, maxWind: 10.0, code: "rain", symbol: "cloud.rain"
        )

        let drySessionID = ConnectionSessionID()
        let drySnapshot = makeEnvironmentSnapshot(
            sessionID: drySessionID,
            observedAt: baseDate.addingTimeInterval(-86_400 * 5),
            temperatureCelsius: 22.0,
            humidityRatio: 0.4,
            pressureHectopascals: 1_013.25
        )
        let activeDry = makeCachedSession(
            id: drySessionID,
            offset: -86_400 * 5,
            samples: makeHealthyStandardSamples(),
            environmentSnapshot: drySnapshot,
            environmentSummary: drySummary
        )
        let activeWet = makeCachedSession(
            offset: -86_400 * 4,
            samples: makeHealthyStandardSamples(),
            environmentSummary: wetSummary
        )
        let oldExcluded = makeCachedSession(
            offset: -86_400 * 60,
            samples: makeHealthyStandardSamples(),
            environmentSummary: drySummary
        )
        let removedPending = makeCachedSession(
            offset: -86_400 * 2,
            samples: [],
            localState: .removed,
            byteCount: 2_048,
            environmentSummary: wetSummary
        )

        let uncorrected = AnalysisWorkspaceSnapshotBuilder.build(makeInput(
            vehicle: vehicle,
            sessions: [oldExcluded, activeDry, activeWet, removedPending],
            filter: AnalysisWorkspaceFilter(period: .last30Days, weather: .dryAndClear, isWeatherCorrectionEnabled: false)
        ))
        let corrected = AnalysisWorkspaceSnapshotBuilder.build(makeInput(
            vehicle: vehicle,
            sessions: [oldExcluded, activeDry, activeWet, removedPending],
            filter: AnalysisWorkspaceFilter(period: .last30Days, weather: .dryAndClear, isWeatherCorrectionEnabled: true)
        ))

        XCTAssertEqual(uncorrected.totalVehicleSessionCount, 4)
        XCTAssertEqual(uncorrected.filteredSessionCount, 1)
        XCTAssertEqual(uncorrected.analyzedSessionCount, 1)
        XCTAssertEqual(uncorrected.pendingDownloadEstimate.totalCount, 1)
        XCTAssertEqual(uncorrected.pendingDownloadEstimate.totalEstimatedBytes, 2_048)
        XCTAssertEqual(uncorrected.environmentAggregate.matchedSessionCount, 1)
        XCTAssertEqual(uncorrected.environmentAggregate.averageTemperatureCelsius, 22.0)
        XCTAssertEqual(uncorrected.engineCombustion.ltftAirDensity.weatherCorrectedSampleCount, 0)
        XCTAssertEqual(uncorrected.engineCombustion.ltftAirDensity.uncorrectedSampleCount, 1)
        XCTAssertEqual(corrected.engineCombustion.ltftAirDensity.weatherCorrectedSampleCount, 1)
        XCTAssertEqual(corrected.engineCombustion.ltftAirDensity.uncorrectedSampleCount, 0)
    }

    // MARK: - Test Fixtures

    /// `AnalysisWorkspaceSnapshotBuilder.Input` を構築します。
    ///
    /// 責務: 共通デフォルト値を用いて簡潔にスナップショット構築入力を生成します。
    private func makeInput(
        vehicle: VehicleProfile,
        sessions: [AnalysisCachedSession],
        filter: AnalysisWorkspaceFilter = .default
    ) -> AnalysisWorkspaceSnapshotBuilder.Input {
        AnalysisWorkspaceSnapshotBuilder.Input(
            vehicle: vehicle,
            orderedSessions: sessions,
            filter: filter,
            maintenanceSummary: .empty,
            roadRegulationSummary: .empty,
            vehicleCapabilities: [],
            referenceDate: baseDate,
            calendar: calendar
        )
    }

    /// 正常範囲の標準 5 系統サンプルを生成します。
    ///
    /// 責務: エンジン・熱・駆動・走行の各標準指標に健全値を設定したサンプル列を返します。
    private func makeHealthyStandardSamples() -> [SessionTelemetrySampleInput] {
        [
            makeSample(seq: 1, offset: 0, req: OBDPIDRequest(service: 0x01, pid: 0x0C), key: .engineSpeed, value: 800),
            makeSample(seq: 2, offset: 1, req: OBDPIDRequest(service: 0x01, pid: 0x0C), key: .engineSpeed, value: 2_000),
            makeSample(seq: 3, offset: 0, req: OBDPIDRequest(service: 0x01, pid: 0x0D), key: .vehicleSpeed, value: 0),
            makeSample(seq: 4, offset: 1, req: OBDPIDRequest(service: 0x01, pid: 0x0D), key: .vehicleSpeed, value: 60),
            makeSample(seq: 5, offset: 0, req: OBDPIDRequest(service: 0x01, pid: 0x07), key: .longTermFuelTrimBank1, value: 0.5),
            makeSample(seq: 6, offset: 1, req: OBDPIDRequest(service: 0x01, pid: 0x05), key: .engineCoolantTemperature, value: 88.0),
            makeSample(seq: 7, offset: 1, req: OBDPIDRequest(service: 0x01, pid: 0x5C), key: .engineOilTemperature, value: 92.0),
            makeSample(seq: 8, offset: 1, req: OBDPIDRequest(service: 0x01, pid: 0x11), key: .absoluteThrottlePosition, value: 18.0)
        ]
    }

    /// 正常範囲の電装電圧サンプルを生成します。
    ///
    /// 責務: 電装・ヘルス系統が健全スコアを算出するための標準電圧サンプルを返します。
    private func makeHealthyElectricalSamples() -> [ElectricalHealthSample] {
        [
            ElectricalHealthSample(
                observedAt: baseDate,
                controlModuleVoltageVolts: 12.6,
                engineSpeedRPM: 0
            ),
            ElectricalHealthSample(
                observedAt: baseDate.addingTimeInterval(1),
                controlModuleVoltageVolts: 14.1,
                engineSpeedRPM: 2_000
            )
        ]
    }

    /// テスト用の `AnalysisCachedSession` を生成します。
    ///
    /// 責務: 開始・終了時刻・ローカル Raw 状態・各解析サンプルを指定したキャッシュ要素を返します。
    private func makeCachedSession(
        id: ConnectionSessionID = ConnectionSessionID(),
        offset: TimeInterval,
        duration: TimeInterval = 0,
        distanceKilometers: Double? = nil,
        samples: [SessionTelemetrySampleInput],
        electricalSamples: [ElectricalHealthSample] = [],
        localState: ConnectionSessionLocalRawState = .available,
        byteCount: Int64 = 512,
        environmentSnapshot: DrivingEnvironmentSnapshot? = nil,
        environmentSummary: AnalysisEnvironmentSessionSummary? = nil
    ) -> AnalysisCachedSession {
        var session = ConnectionSession(
            id: id,
            accountIdentifier: account,
            startedAt: baseDate.addingTimeInterval(offset)
        )
        session.endedAt = baseDate.addingTimeInterval(offset + duration)
        session.endReason = .userDisconnected
        if let distanceKilometers {
            session.startingOdometerKilometers = 1_000.0
            session.endingOdometerKilometers = 1_000.0 + distanceKilometers
        }
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: Int64(localState == .empty ? 0 : max(1, samples.count)),
            byteCount: byteCount,
            localState: localState,
            cloudState: .uploaded,
            manifestDigest: nil,
            macImportReceipt: nil
        )
        let fingerprint = AnalysisSessionFingerprint(
            session: session,
            snapshot: environmentSnapshot,
            elevationSampleCount: 0
        )
        return AnalysisCachedSession(
            fingerprint: fingerprint,
            observedPIDRequests: Set(samples.map(\.request)),
            session: session,
            telemetrySamples: samples,
            electricalSamples: electricalSamples,
            milOnDistanceKilometers: nil,
            distanceSinceCodesClearedKilometers: nil,
            elevationSpeedSamples: [],
            obdAmbientCelsius: nil,
            environmentSnapshot: environmentSnapshot,
            environmentSummary: environmentSummary
        )
    }

    /// テスト用の `AnalysisEnvironmentSessionSummary` を生成します。
    ///
    /// 責務: 天候フィルタ検証用の環境要約を簡潔に構築します。
    private func makeEnvironmentSummary(
        temperature: Double, humidity: Double, maxHumidity: Double,
        pressure: Double, precipitation: Double, hasPrecipitation: Bool,
        wind: Double, maxWind: Double, code: String, symbol: String
    ) -> AnalysisEnvironmentSessionSummary {
        AnalysisEnvironmentSessionSummary(
            averageTemperatureCelsius: temperature,
            averageHumidityRatio: humidity,
            maxHumidityRatio: maxHumidity,
            averagePressureHectopascals: pressure,
            maxPrecipitationIntensityMillimetersPerHour: precipitation,
            hasPrecipitation: hasPrecipitation,
            averageWindSpeedMetersPerSecond: wind,
            maxWindSpeedMetersPerSecond: maxWind,
            dominantConditionCode: code,
            dominantSymbolName: symbol,
            observedMetrics: Set(AnalysisWeatherMetricKind.allCases),
            sampleCount: 3
        )
    }

    /// テスト用の `DrivingEnvironmentSnapshot` を生成します。
    ///
    /// 責務: 単一サンプルを持つ有効な走行環境スナップショットを構築します。
    private func makeEnvironmentSnapshot(
        sessionID: ConnectionSessionID,
        observedAt: Date,
        temperatureCelsius: Double,
        humidityRatio: Double,
        pressureHectopascals: Double
    ) -> DrivingEnvironmentSnapshot? {
        guard let coordinate = GeoCoordinate(latitude: 35.6812, longitude: 139.7671) else {
            return nil
        }
        let sample = DrivingEnvironmentSample(
            sequence: 0,
            coordinate: coordinate,
            observedAt: observedAt,
            distanceFromStartMeters: 0.0,
            headingDegrees: 0.0,
            temperatureCelsius: temperatureCelsius,
            humidityRatio: humidityRatio,
            pressureHectopascals: pressureHectopascals,
            precipitationIntensityMillimetersPerHour: 0.0,
            windSpeedMetersPerSecond: 2.0,
            windDirectionDegrees: 90.0,
            conditionCode: "clear",
            symbolName: "sun.max",
            windProjection: nil
        )
        return DrivingEnvironmentSnapshot(
            sessionID: sessionID,
            accountIdentifier: account,
            fetchedAt: observedAt,
            samplingStrategy: .everyFiveKilometers,
            totalDistanceMeters: 1_000.0,
            samples: [sample]
        )
    }

    /// テスト用の `SessionTelemetrySampleInput` を生成します。
    ///
    /// 責務: 観測時刻・PID・共通指標キー・値・単位を指定した検証済みサンプルを構築します。
    private func makeSample(
        seq: Int64,
        offset: TimeInterval,
        req: OBDPIDRequest,
        key: CanonicalMetricKey?,
        value: Double?,
        unit: String? = nil
    ) -> SessionTelemetrySampleInput {
        SessionTelemetrySampleInput(
            sequence: seq,
            observedAt: baseDate.addingTimeInterval(offset),
            request: req,
            nameKey: key.map { "metric.\($0.rawValue)" },
            value: value,
            unit: unit,
            canonicalMetricKey: key?.rawValue,
            verificationStatus: .verified,
            isDecodable: true,
            originKind: .officialAdmin
        )
    }
}
