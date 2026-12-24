import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SessionLogObservationBuilder` の値域検証・セッション文脈統合・PII 完全遮断入力構築を検証します。
@MainActor
final class SessionLogObservationBuilderTests: XCTestCase {
    /// PID 定義の許容値域と `isDecodable` を引き継ぎ、範囲外・非有限値を 0 埋めせず除外計上することを検証します。
    ///
    /// 責務: `makeSampleInputs` と `buildObservation` が範囲外・NaN/Infinity・未定義/数式未設定を正しく分離計上することを確認します。
    func testMakeSampleInputsPreservesDefinitionRangeAndExcludesOutOfRangeWithoutZeroFilling() throws {
        let rpmRequest = OBDPIDRequest(service: 0x01, pid: 0x0C)
        let rpmDefinition = OBDPIDDefinition(
            service: 0x01,
            pid: 0x0C,
            nameKey: "pid.rpm",
            requiredByteCount: 2,
            formula: "((A*256)+B)/4",
            unit: "rpm",
            minimumValue: 0,
            maximumValue: 8_000,
            sourceURI: "test://rpm",
            revision: 1
        )
        let blockedRequest = OBDPIDRequest(service: 0x01, pid: 0x10)
        let blockedDefinition = OBDPIDDefinition(
            service: 0x01,
            pid: 0x10,
            nameKey: "pid.maf",
            requiredByteCount: nil,
            formula: nil,
            unit: "g/s",
            minimumValue: 0,
            maximumValue: 655.35,
            sourceURI: "test://maf",
            revision: 1
        )
        let baseDate = Date(timeIntervalSince1970: 1_000)
        let timeline = [
            makeTimelineSample(sequence: 1, at: baseDate, pid: 0x0C, value: 2_400, unit: "rpm"),
            makeTimelineSample(sequence: 2, at: baseDate.addingTimeInterval(1), pid: 0x0C, value: 9_500, unit: "rpm"),
            makeTimelineSample(sequence: 3, at: baseDate.addingTimeInterval(2), pid: 0x0C, value: -10, unit: "rpm"),
            makeTimelineSample(sequence: 4, at: baseDate.addingTimeInterval(3), pid: 0x0C, value: .nan, unit: "rpm"),
            makeTimelineSample(sequence: 5, at: baseDate.addingTimeInterval(4), pid: 0x0C, value: .infinity, unit: "rpm"),
            makeTimelineSample(
                sequence: 6,
                at: baseDate.addingTimeInterval(5),
                pid: 0x10,
                value: 12.5,
                unit: "g/s",
                decodingFailure: nil
            ),
            makeTimelineSample(
                sequence: 7,
                at: baseDate.addingTimeInterval(6),
                pid: 0x7F,
                value: nil,
                unit: nil,
                decodingFailure: .missingDefinition
            )
        ]
        let definitions = [rpmRequest: rpmDefinition, blockedRequest: blockedDefinition]

        let sampleInputs = SessionLogObservationBuilder.makeSampleInputs(from: timeline, definitions: definitions)
        XCTAssertEqual(sampleInputs.count, 7)
        XCTAssertEqual(sampleInputs[0].minimumValue, 0)
        XCTAssertEqual(sampleInputs[0].maximumValue, 8_000)
        XCTAssertTrue(sampleInputs[0].isDecodable)
        XCTAssertEqual(sampleInputs[1].value, 9_500)
        XCTAssertFalse(sampleInputs[5].isDecodable)
        XCTAssertFalse(sampleInputs[6].isDecodable)

        let observation = SessionLogObservationBuilder.buildObservation(from: timeline, definitions: definitions)
        XCTAssertEqual(observation.totalInputRowCount, 7)
        XCTAssertEqual(observation.validNumericSampleCount, 1)
        XCTAssertEqual(observation.excludedOutOfRangeCount, 4)
        XCTAssertEqual(observation.nonDecodableSampleCount, 2)

        let rpmMetric = try XCTUnwrap(observation.metricObservation(for: rpmRequest))
        XCTAssertEqual(rpmMetric.statistics.sampleCount, 1)
        XCTAssertEqual(rpmMetric.statistics.minimum, 2_400, accuracy: 0.001)
        XCTAssertEqual(rpmMetric.statistics.maximum, 2_400, accuracy: 0.001)
        XCTAssertEqual(rpmMetric.statistics.median, 2_400, accuracy: 0.001)
        XCTAssertNil(observation.metricObservation(for: blockedRequest))
    }

    /// `.unavailableFormula` および `.invalidPayload`（定義あり/なし）が未デコードとして 0 埋めされず除外計上されることを検証します。
    ///
    /// 責務: `resolveIsDecodable` の数式未設定・ペイロード不正分岐の判定と `nonDecodableSampleCount` への加算を確認します。
    func testMakeSampleInputsAndObservationHandleUnavailableFormulaAndInvalidPayload() {
        let rpmRequest = OBDPIDRequest(service: 0x01, pid: 0x0C)
        let rpmDefinition = OBDPIDDefinition(
            service: 0x01, pid: 0x0C, nameKey: "pid.rpm", requiredByteCount: 2, formula: "((A*256)+B)/4",
            unit: "rpm", minimumValue: 0, maximumValue: 8_000, sourceURI: "test://rpm", revision: 1
        )
        let baseDate = Date(timeIntervalSince1970: 1_500)
        let timeline = [
            makeTimelineSample(sequence: 1, at: baseDate, pid: 0x0C, value: 2_000, unit: "rpm"),
            makeTimelineSample(sequence: 2, at: baseDate.addingTimeInterval(1), pid: 0x0C, value: nil, unit: "rpm", decodingFailure: .unavailableFormula),
            makeTimelineSample(sequence: 3, at: baseDate.addingTimeInterval(2), pid: 0x7E, value: nil, unit: nil, decodingFailure: .invalidPayload),
            makeTimelineSample(sequence: 4, at: baseDate.addingTimeInterval(3), pid: 0x0C, value: nil, unit: "rpm", decodingFailure: .invalidPayload)
        ]
        let definitions = [rpmRequest: rpmDefinition]

        let sampleInputs = SessionLogObservationBuilder.makeSampleInputs(from: timeline, definitions: definitions)
        XCTAssertEqual(sampleInputs.count, 4)
        XCTAssertTrue(sampleInputs[0].isDecodable)
        XCTAssertFalse(sampleInputs[1].isDecodable)
        XCTAssertFalse(sampleInputs[2].isDecodable)
        XCTAssertTrue(sampleInputs[3].isDecodable)
        XCTAssertNil(sampleInputs[3].value)

        let observation = SessionLogObservationBuilder.buildObservation(from: timeline, definitions: definitions)
        XCTAssertEqual(observation.totalInputRowCount, 4)
        XCTAssertEqual(observation.validNumericSampleCount, 1)
        XCTAssertEqual(observation.excludedOutOfRangeCount, 0)
        XCTAssertEqual(observation.nonDecodableSampleCount, 3)
    }

    /// セッションの記録距離・中断状態・環境スナップショットが安全要約へ反映され、生座標を含まないことを検証します。
    ///
    /// 責務: 記録距離の優先採用、未記録時の推定距離フォールバック、中断判定、`environmentSummary` 生成を確認します。
    func testBuildObservationUsesSessionMetadataAndSafeEnvironmentSummary() throws {
        let baseDate = Date(timeIntervalSince1970: 2_000)
        var session = ConnectionSession(accountIdentifier: "account-a", startedAt: baseDate)
        session.endedAt = baseDate.addingTimeInterval(300)
        session.endReason = .connectionLost
        session.startingOdometerKilometers = 1_200.0
        session.endingOdometerKilometers = 1_212.5

        let envSample = DrivingEnvironmentSample(
            sequence: 0,
            coordinate: try XCTUnwrap(GeoCoordinate(latitude: 35.6812, longitude: 139.7671)),
            observedAt: baseDate,
            distanceFromStartMeters: 0,
            headingDegrees: 90,
            temperatureCelsius: 18.5,
            humidityRatio: 0.6,
            pressureHectopascals: 1_013,
            precipitationIntensityMillimetersPerHour: 2.0,
            windSpeedMetersPerSecond: 9.5,
            windDirectionDegrees: 180,
            conditionCode: "rain",
            symbolName: "cloud.rain",
            windProjection: nil
        )
        let snapshot = try XCTUnwrap(
            DrivingEnvironmentSnapshot(
                sessionID: session.id,
                accountIdentifier: "account-a",
                fetchedAt: baseDate,
                samplingStrategy: .everyFiveKilometers,
                totalDistanceMeters: 12_500,
                samples: [envSample]
            )
        )
        let timeline = [
            makeTimelineSample(sequence: 1, at: baseDate.addingTimeInterval(10), pid: 0x0D, value: 60, unit: "km/h"),
            makeTimelineSample(sequence: 2, at: baseDate.addingTimeInterval(20), pid: 0x0D, value: 70, unit: "km/h"),
            makeTimelineSample(sequence: 3, at: baseDate.addingTimeInterval(30), pid: 0x0D, value: 65, unit: "km/h")
        ]

        let withRecordedDistance = SessionLogObservationBuilder.buildObservation(
            from: timeline,
            session: session,
            estimatedDistanceKilometers: 9.9,
            environmentSnapshot: snapshot
        )
        XCTAssertEqual(withRecordedDistance.sessionID, session.id)
        XCTAssertTrue(withRecordedDistance.isInterrupted)
        XCTAssertEqual(try XCTUnwrap(withRecordedDistance.distanceKilometers), 12.5, accuracy: 0.001)
        XCTAssertEqual(withRecordedDistance.environmentSummary?.hasRain, true)
        XCTAssertEqual(try XCTUnwrap(withRecordedDistance.environmentSummary?.averageTemperatureCelsius), 18.5, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(withRecordedDistance.environmentSummary?.maxWindSpeedMetersPerSecond), 9.5, accuracy: 0.01)

        session.endingOdometerKilometers = nil
        let withEstimatedFallback = SessionLogObservationBuilder.buildObservation(
            from: timeline,
            session: session,
            estimatedDistanceKilometers: 9.9
        )
        XCTAssertEqual(try XCTUnwrap(withEstimatedFallback.distanceKilometers), 9.9, accuracy: 0.001)
    }

    /// `makeNarrativeInput` が車両の自由記述・VIN・ID・生 GPS 座標を完全に遮断し、一般分類と主要統計のみを出力することを検証します。
    ///
    /// 責務: `SessionAnalysisNarrativeInput.makeVehicleClassificationLabel` 再利用、PII 非含有、注目イベント時刻保持を確認します。
    func testMakeNarrativeInputCompletelyExcludesPIIAndReusesClassificationLabel() throws {
        let baseDate = Date(timeIntervalSince1970: 5_000)
        let vehicleID = VehicleID()
        let vehicle = VehicleProfile(
            id: vehicleID,
            vin: "JF1ZD8SECRET12345",
            obdIdentifier: "OBD-SECRET-999",
            name: "MyPrivateBRZ",
            manufacturer: "SecretMaker",
            engineModel: "FA24-TUNED",
            powertrain: .hybrid,
            energySources: [.gasolinePremium, .electricity],
            note: "Owner: Taro Yamada, Tokyo Garage",
            isDefault: true
        )
        let timeline = [
            makeTimelineSample(sequence: 1, at: baseDate, pid: 0x05, value: 108.0, unit: "°C", nameKey: "pid.coolant"),
            makeTimelineSample(sequence: 2, at: baseDate.addingTimeInterval(30), pid: 0x0C, value: 6_800, unit: "rpm", nameKey: "pid.rpm"),
            makeTimelineSample(sequence: 3, at: baseDate.addingTimeInterval(60), pid: 0x0D, value: 85, unit: "km/h", nameKey: "pid.speed"),
            makeTimelineSample(sequence: 4, at: baseDate.addingTimeInterval(90), pid: 0x04, value: 92, unit: "%", nameKey: "pid.load"),
            makeTimelineSample(sequence: 5, at: baseDate.addingTimeInterval(120), pid: 0x11, value: 78, unit: "%", nameKey: "pid.throttle")
        ]
        var session = ConnectionSession(
            accountIdentifier: "private-apple-account",
            startedAt: baseDate,
            vehicle: ConnectionSessionVehicle(profile: vehicle)
        )
        session.endedAt = baseDate.addingTimeInterval(180)
        session.endReason = .userDisconnected
        let envSummary = SessionTelemetryEnvironmentSummary(
            averageTemperatureCelsius: 21.0,
            hasRain: false,
            maxWindSpeedMetersPerSecond: 3.2
        )

        let observation = SessionLogObservationBuilder.buildObservation(
            from: timeline,
            session: session,
            estimatedDistanceKilometers: 4.2,
            environmentSummary: envSummary
        )
        let input = SessionLogObservationBuilder.makeNarrativeInput(
            from: observation,
            vehicleProfile: vehicle
        )

        let expectedLabel = SessionAnalysisNarrativeInput.makeVehicleClassificationLabel(
            powertrain: .hybrid,
            energySources: [.gasolinePremium, .electricity]
        )
        XCTAssertEqual(input.vehicleClassificationLabel, expectedLabel)
        XCTAssertEqual(input.durationMinutes, 3)
        XCTAssertEqual(try XCTUnwrap(input.distanceKilometers), 4.2, accuracy: 0.001)
        XCTAssertEqual(input.environmentHeadline?.averageTemperatureCelsius, 21.0)
        XCTAssertEqual(input.systemFacts.count, 4)
        XCTAssertFalse(input.highlightEvents.isEmpty)

        let serializedFacts = ([input.vehicleClassificationLabel, input.drivingTypeKey]
            + input.systemFacts.flatMap { [$0.pidLabel, $0.unit] }
            + input.highlightEvents.flatMap { [$0.eventID, $0.label, $0.unit] }).joined(separator: " ")
        let forbiddenTokens = [
            vehicle.vin,
            vehicle.obdIdentifier ?? "",
            vehicle.name,
            vehicle.manufacturer,
            vehicle.engineModel,
            vehicle.note,
            vehicleID.rawValue.uuidString,
            "private-apple-account"
        ]
        for token in forbiddenTokens {
            XCTAssertFalse(serializedFacts.contains(token), "PII token leaked: \(token)")
        }

        let fallbackInput = SessionLogObservationBuilder.makeNarrativeInput(from: observation, vehicleProfile: nil)
        XCTAssertEqual(fallbackInput.vehicleClassificationLabel, "車両区分未登録")
    }

    /// `.experimental` サンプルが観察結果・注目イベント・走行タイプ・`makeNarrativeInput` から完全に除外され、
    /// 同義指標（`0x22 0x10D2` vs `0x21 0x17`）が重複排除されることを検証します。
    ///
    /// 責務: 未校正 PID の統計/AI 入力汚染防止と、拡張/旧 ATF PID の単一採用を確認します。
    func testExcludesExperimentalFromObservationAndNarrativeAndDeduplicatesATF() throws {
        let baseDate = Date(timeIntervalSince1970: 8_000)
        let extendedATF = OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)
        let legacyATF = OBDPIDRequest(service: 0x21, pid: 0x17)
        let experimentalCoolant = OBDPIDRequest(service: 0x01, pid: 0x05)
        let rpmRequest = OBDPIDRequest(service: 0x01, pid: 0x0C)

        let timeline: [SessionLogAnalysisState.TimelineSample] = [
            SessionLogAnalysisState.TimelineSample(
                sequence: 1, observedAt: baseDate, service: 0x01, pid: 0x0C,
                nameKey: "pid.rpm", value: 1_800, unit: "rpm", payload: [], decodingFailure: nil
            ),
            SessionLogAnalysisState.TimelineSample(
                sequence: 2, observedAt: baseDate.addingTimeInterval(1), service: 0x01, pid: 0x05,
                nameKey: "pid.coolant.exp", value: 140.0, unit: "°C", payload: [], decodingFailure: nil,
                appliedDefinitionRevision: 1, verificationStatus: .experimental
            ),
            SessionLogAnalysisState.TimelineSample(
                sequence: 3, observedAt: baseDate.addingTimeInterval(2), service: 0x21, pid: 0x17,
                nameKey: "pid.atf.legacy", value: 82.0, unit: "°C", payload: [], decodingFailure: nil,
                appliedDefinitionRevision: 1, verificationStatus: .verified,
                canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue
            ),
            SessionLogAnalysisState.TimelineSample(
                sequence: 4, observedAt: baseDate.addingTimeInterval(3), service: 0x22, pid: 0x10D2, header: 0x7A3,
                nameKey: "pid.atf.ext", value: 96.0, unit: "°C", payload: [], decodingFailure: nil,
                appliedDefinitionRevision: 2, verificationStatus: .verified,
                canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue
            )
        ]

        let inputs = SessionLogObservationBuilder.makeSampleInputs(from: timeline, definitions: [:])
        XCTAssertEqual(inputs.map(\.request), [rpmRequest, extendedATF])
        XCTAssertFalse(inputs.contains { $0.request == experimentalCoolant })
        XCTAssertFalse(inputs.contains { $0.request == legacyATF })

        let observation = SessionLogObservationBuilder.buildObservation(from: timeline, definitions: [:])
        XCTAssertEqual(observation.totalInputRowCount, 2)
        XCTAssertNil(observation.metricObservation(for: experimentalCoolant))
        XCTAssertFalse(observation.highlightEvents.contains { $0.eventKind == .coolantTemperaturePeak })
        let atfHighlight = try XCTUnwrap(observation.highlightEvents.first { $0.eventKind == .atfTemperaturePeak })
        XCTAssertEqual(atfHighlight.evidenceValue, 96.0, accuracy: 0.01)

        let narrative = SessionLogObservationBuilder.makeNarrativeInput(from: observation)
        XCTAssertFalse(narrative.systemFacts.contains { $0.pidLabel == "pid.coolant.exp" })
        XCTAssertFalse(
            narrative.highlightEvents.contains {
                $0.label == SessionTelemetryHighlightEvent.EventKind.coolantTemperaturePeak.localizationKey
            }
        )
    }

    private func makeTimelineSample(
        sequence: Int64,
        at observedAt: Date,
        service: UInt8 = 0x01,
        pid: UInt8,
        value: Double?,
        unit: String?,
        nameKey: String? = nil,
        decodingFailure: SessionLogAnalysisState.TimelineSample.DecodingFailure? = nil
    ) -> SessionLogAnalysisState.TimelineSample {
        SessionLogAnalysisState.TimelineSample(
            sequence: sequence,
            observedAt: observedAt,
            service: service,
            pid: UInt16(pid),
            nameKey: nameKey,
            value: value,
            unit: unit,
            payload: [0x00],
            decodingFailure: decodingFailure
        )
    }
}
