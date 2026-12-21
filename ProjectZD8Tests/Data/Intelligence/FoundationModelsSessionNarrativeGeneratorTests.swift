import Foundation
import XCTest
#if canImport(FoundationModels)
import FoundationModels
#endif
@testable import ProjectZD8
import ZD8Domain

/// `FoundationModelsSessionNarrativeGenerator`・`FoundationModelsNarrativePromptBuilder`・Layer 2 ポート DTO を検証します。
final class FoundationModelsSessionNarrativeGeneratorTests: XCTestCase {
    private static let fixedNow = Date(timeIntervalSince1970: 1_750_000_000)
    private static var defaultCoverage: NarrativeCoverageSummary { FoundationModelsNarrativeFixtures.defaultCoverage }

    #if canImport(FoundationModels)
    /// `.available` かつ対応ロケール時の正常変換・架空/重複 `eventID` 除外・Layer 1 実時刻還元を検証します。
    ///
    /// 責務: 前後空白除去・空 title フォールバック・実在 `eventID` 限定および `observedAt` 上書き還元を確認します。
    func testGenerateSessionNarrativeSuccessAndEventTimeRestoration() async throws {
        let timeA = Date(timeIntervalSince1970: 1_000)
        let timeB = Date(timeIntervalSince1970: 2_500)
        let facts = [
            NarrativeHighlightFact(eventID: "evt-coolant-peak", observedAt: timeA, label: "analysis.event.coolant_peak", value: 106.5, unit: "°C"),
            NarrativeHighlightFact(eventID: "evt-rpm-peak", observedAt: timeB, label: "analysis.event.rpm_peak", value: 6_800, unit: "rpm")
        ]
        let generable = makeValidGenerable(
            headline: "  高回転域を含む走行観察  \n",
            summary: " 冷却水温最大 106.5 °C、最大回転数 6800 rpm を記録しました。 ",
            drivingBehaviorNote: " 中高負荷帯での走行が含まれます。 ",
            attentionViewpoints: ["  冷却系温度の推移  ", "   ", "\n回転数ピーク付近の負荷\n"],
            jumpSuggestions: [
                GenerableJumpSuggestion(eventID: " evt-coolant-peak ", title: "  水温ピーク  ", detail: " 106.5 °C を記録 "),
                GenerableJumpSuggestion(eventID: "evt-coolant-peak", title: "重複提案", detail: "破棄されるべき項目"),
                GenerableJumpSuggestion(eventID: "evt-hallucinated-999", title: "架空イベント", detail: "存在しないID"),
                GenerableJumpSuggestion(eventID: "evt-rpm-peak", title: "   ", detail: " 6800 rpm 到達 ")
            ]
        )
        let client = MockNarrativeClient(availability: .available, supportedLocales: ["ja_JP"]) { _, _ in generable }
        let result = await makeGenerator(client: client).generateSessionNarrative(from: makeSessionInput(highlightEvents: facts))

        let expected = SessionAnalysisNarrative(
            headline: "高回転域を含む走行観察",
            summary: "冷却水温最大 106.5 °C、最大回転数 6800 rpm を記録しました。",
            drivingBehaviorNote: "中高負荷帯での走行が含まれます。",
            attentionViewpoints: ["冷却系温度の推移", "回転数ピーク付近の負荷"],
            jumpSuggestions: [
                NarrativeJumpSuggestion(eventID: "evt-coolant-peak", observedAt: timeA, title: "水温ピーク", detail: "106.5 °C を記録"),
                NarrativeJumpSuggestion(eventID: "evt-rpm-peak", observedAt: timeB, title: "analysis.event.rpm_peak", detail: "6800 rpm 到達")
            ],
            generatedAt: Self.fixedNow
        )
        XCTAssertEqual(result, .available(expected))
        XCTAssertEqual(client.capturedCalls.count, 1)
        let call = try XCTUnwrap(client.capturedCalls.first)
        XCTAssertTrue(call.instructions.contains("highlightEvents に実在する eventID"))
        XCTAssertTrue(call.prompt.contains("evt-coolant-peak"))
    }

    /// 車両総括生成では `jumpSuggestions` が空配列化され、空見出し・空要約は `.generationFailed` になることを検証します。
    ///
    /// 責務: 車両総括の指示文・`jumpSuggestions` 空配列強制・必須フィールド空文字拒否を確認します。
    func testGenerateVehicleNarrativeForcesEmptyJumpSuggestionsAndRejectsBlankFields() async throws {
        let withJump = makeValidGenerable(
            jumpSuggestions: [GenerableJumpSuggestion(eventID: "evt-1", title: "不要", detail: "総括では除外")]
        )
        let client = MockNarrativeClient(availability: .available, supportedLocales: ["ja_JP"]) { _, _ in withJump }
        let result = await makeGenerator(client: client).generateVehicleNarrative(from: makeVehicleInput())

        guard case let .available(narrative) = result else {
            return XCTFail("正常結果が期待されます: \(result)")
        }
        XCTAssertTrue(narrative.jumpSuggestions.isEmpty)
        XCTAssertEqual(narrative.generatedAt, Self.fixedNow)
        let call = try XCTUnwrap(client.capturedCalls.first)
        XCTAssertTrue(call.instructions.contains("jumpSuggestions を必ず空配列にすること"))

        for (headline, summary) in [("   ", "有効要約"), ("有効見出し", "\n  ")] {
            let blankPayload = makeValidGenerable(headline: headline, summary: summary)
            let blankClient = MockNarrativeClient(availability: .available, supportedLocales: ["ja_JP"]) { _, _ in blankPayload }
            let blankResult = await makeGenerator(client: blankClient).generateVehicleNarrative(from: makeVehicleInput())
            XCTAssertEqual(blankResult, .unavailable(.generationFailed))
        }
    }

    /// `SystemLanguageModel.Availability` 全分岐とロケール非対応時に推論を呼ばずフォールバックすることを検証します。
    ///
    /// 責務: `.appleIntelligenceNotEnabled` / `.deviceNotEligible` / `.modelNotReady` / `supportsLocale == false` の写像を確認します。
    func testAvailabilityAndUnsupportedLocaleFallbacksSkipClientRespond() async {
        _ = FoundationModelsSessionNarrativeGenerator()
        let cases: [(SystemLanguageModel.Availability, Set<String>, SessionAnalysisNarrativeUnavailableReason)] = [
            (.unavailable(.appleIntelligenceNotEnabled), ["ja_JP"], .appleIntelligenceDisabled),
            (.unavailable(.deviceNotEligible), ["ja_JP"], .unsupportedHardware),
            (.unavailable(.modelNotReady), ["ja_JP"], .modelNotReady),
            (.available, ["en_US"], .generationFailed)
        ]

        let fallback = makeValidGenerable()
        for (availability, locales, expectedReason) in cases {
            let client = MockNarrativeClient(availability: availability, supportedLocales: locales) { _, _ in
                XCTFail("事前判定で弾かれる場合は respond を呼ばないはずです")
                return fallback
            }
            let generator = makeGenerator(client: client)
            let sessionResult = await generator.generateSessionNarrative(from: makeSessionInput())
            let vehicleResult = await generator.generateVehicleNarrative(from: makeVehicleInput())
            XCTAssertEqual(sessionResult, .unavailable(expectedReason))
            XCTAssertEqual(vehicleResult, .unavailable(expectedReason))
            XCTAssertTrue(client.capturedCalls.isEmpty)
        }
    }

    /// `LanguageModelSession.GenerationError` の全 9 ケースが適切な非利用理由へ変換されることを検証します。
    ///
    /// 責務: `.assetsUnavailable` のみ `.modelNotReady`、その他 8 ケースが `.generationFailed` に写像されることを確認します。
    func testGenerationErrorAllCasesMapping() async {
        let context = LanguageModelSession.GenerationError.Context(debugDescription: "test-context")
        let refusal = LanguageModelSession.GenerationError.Refusal(transcriptEntries: [])
        let cases: [(LanguageModelSession.GenerationError, SessionAnalysisNarrativeUnavailableReason)] = [
            (.assetsUnavailable(context), .modelNotReady),
            (.guardrailViolation(context), .generationFailed),
            (.exceededContextWindowSize(context), .generationFailed),
            (.rateLimited(context), .generationFailed),
            (.concurrentRequests(context), .generationFailed),
            (.decodingFailure(context), .generationFailed),
            (.refusal(refusal, context), .generationFailed),
            (.unsupportedLanguageOrLocale(context), .generationFailed),
            (.unsupportedGuide(context), .generationFailed)
        ]

        for (error, expectedReason) in cases {
            let client = MockNarrativeClient(availability: .available, supportedLocales: ["ja_JP"]) { _, _ in throw error }
            let result = await makeGenerator(client: client).generateSessionNarrative(from: makeSessionInput())
            XCTAssertEqual(result, .unavailable(expectedReason), "Unexpected mapping for \(error)")
        }
    }

    /// 一般エラーと事前キャンセル・実行中キャンセル・`CancellationError` 送出の挙動を検証します。
    ///
    /// 責務: `CancellationError` および `Task.isCancelled` が `.cancelled` として透過し、一般エラーは `.generationFailed` になることを確認します。
    func testCancellationAndGeneralErrorHandling() async {
        let sessionInput = makeSessionInput()
        let vehicleInput = makeVehicleInput()
        let fallback = makeValidGenerable()

        let generalClient = MockNarrativeClient(availability: .available, supportedLocales: ["ja_JP"]) { _, _ in
            throw FoundationModelsNarrativeStubError()
        }
        let generalResult = await makeGenerator(client: generalClient).generateSessionNarrative(from: sessionInput)
        XCTAssertEqual(generalResult, .unavailable(.generationFailed))

        let cancelClient = MockNarrativeClient(availability: .available, supportedLocales: ["ja_JP"]) { _, _ in throw CancellationError() }
        let cancelResult = await makeGenerator(client: cancelClient).generateSessionNarrative(from: sessionInput)
        XCTAssertEqual(cancelResult, .unavailable(.cancelled))

        let preCancelClient = MockNarrativeClient(availability: .available, supportedLocales: ["ja_JP"]) { _, _ in
            XCTFail("事前キャンセル時は respond を呼ばないはずです")
            return fallback
        }
        let preGenerator = makeGenerator(client: preCancelClient)
        let preCancelledResult = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await preGenerator.generateSessionNarrative(from: sessionInput)
        }.value
        XCTAssertEqual(preCancelledResult, .unavailable(.cancelled))
        XCTAssertTrue(preCancelClient.capturedCalls.isEmpty)

        for shouldThrow in [false, true] {
            let midCancelClient = MockNarrativeClient(availability: .available, supportedLocales: ["ja_JP"]) { _, _ in
                withUnsafeCurrentTask { $0?.cancel() }
                if shouldThrow { throw FoundationModelsNarrativeStubError() }
                return fallback
            }
            let midGenerator = makeGenerator(client: midCancelClient)
            let midResult = await Task { await midGenerator.generateVehicleNarrative(from: vehicleInput) }.value
            XCTAssertEqual(midResult, .unavailable(.cancelled))
        }
    }

    /// `SessionAnalysisSafetyValidator` 二重防壁が全出力フィールドの禁止表現を拒否することを検証します。
    ///
    /// 責務: ヘルス%・残存寿命・故障断定・修理処方・健全ベースラインがいずれの項目に含まれても `.generationFailed` にフォールバックすることを確認します。
    func testSafetyValidatorRejectsProhibitedExpressionsAcrossAllOutputFields() async {
        let fact = NarrativeHighlightFact(eventID: "evt-1", observedAt: Date(timeIntervalSince1970: 1_500), label: "peak", value: 99, unit: "°C")
        let validJump = GenerableJumpSuggestion(eventID: "evt-1", title: "ピーク時刻", detail: "水温 99 °C")
        let unsafePayloads: [GenerableSessionNarrative] = [
            makeValidGenerable(headline: "エンジンの健康度 88% です", jumpSuggestions: [validJump]),
            makeValidGenerable(summary: "残存寿命はあと5000kmと推定されます", jumpSuggestions: [validJump]),
            makeValidGenerable(drivingBehaviorNote: "冷却系部品が故障している状態です", jumpSuggestions: [validJump]),
            makeValidGenerable(attentionViewpoints: ["サーモスタットの交換が必要です"], jumpSuggestions: [validJump]),
            makeValidGenerable(jumpSuggestions: [GenerableJumpSuggestion(eventID: "evt-1", title: "健全なベースライン", detail: "安定")]),
            makeValidGenerable(jumpSuggestions: [GenerableJumpSuggestion(eventID: "evt-1", title: "確認点", detail: "confirmed fault detected")])
        ]

        for payload in unsafePayloads {
            let client = MockNarrativeClient(availability: .available, supportedLocales: ["ja_JP"]) { _, _ in payload }
            let result = await makeGenerator(client: client).generateSessionNarrative(from: makeSessionInput(highlightEvents: [fact]))
            XCTAssertEqual(result, .unavailable(.generationFailed))
        }
    }
    #endif

    /// `FoundationModelsNarrativePromptBuilder` が単一セッション・車両総括のあり/なし両分岐を正しく整形することを検証します。
    ///
    /// 責務: 指示文の分岐および距離・統計・注目イベント・系統トレンド・環境要約・整備参考の有無によるプロンプト文字列を確認します。
    func testPromptBuilderFormatsSessionAndVehicleInputsIncludingEmptyStates() {
        let allowJump = FoundationModelsNarrativePromptBuilder.makeInstructions(for: Locale(identifier: "ja_JP"), allowJumpSuggestions: true)
        let disallowJump = FoundationModelsNarrativePromptBuilder.makeInstructions(for: Locale(identifier: "en_US"), allowJumpSuggestions: false)
        XCTAssertTrue(allowJump.contains("出力言語ロケール: ja_JP") && allowJump.contains("highlightEvents に実在する eventID"))
        XCTAssertTrue(disallowJump.contains("出力言語ロケール: en_US") && disallowJump.contains("jumpSuggestions を必ず空配列にすること"))

        let fullSessionPrompt = FoundationModelsNarrativePromptBuilder.makeSessionPrompt(from: makeSessionInput(
            highlightEvents: [NarrativeHighlightFact(eventID: "evt-1", observedAt: Date(timeIntervalSince1970: 1_000), label: "peak", value: 95, unit: "°C")],
            systemFacts: [
                NarrativeSystemFact(system: .thermalManagement, pidLabel: "pid.coolant", unit: "°C",
                                    median: 88, p95: 94, maximum: 95, deviationDirection: .higher),
                NarrativeSystemFact(system: .drivetrainLoadThrottle, pidLabel: "pid.rpm", unit: "rpm", median: 2_000, p95: 4_500, maximum: 5_200)
            ],
            environment: NarrativeEnvironmentHeadline(averageTemperatureCelsius: 20.5, hasRain: true, maxWindSpeedMetersPerSecond: 6.4),
            distanceKilometers: 18.25
        ))
        XCTAssertTrue(fullSessionPrompt.contains("走行距離(km): 18.25") && fullSessionPrompt.contains("deviation=higher"))
        XCTAssertTrue(fullSessionPrompt.contains("eventID=evt-1") && fullSessionPrompt.contains("avgTemp=20.5C, hasRain=true, maxWind=6.4m/s"))

        let emptySessionPrompt = FoundationModelsNarrativePromptBuilder.makeSessionPrompt(
            from: makeSessionInput(highlightEvents: [], systemFacts: [], environment: nil, distanceKilometers: nil)
        )
        XCTAssertFalse(emptySessionPrompt.contains("走行距離(km):"))
        XCTAssertTrue(emptySessionPrompt.contains("主要指標統計: なし") && emptySessionPrompt.contains("highlightEvents: なし"))

        let fullVehiclePrompt = FoundationModelsNarrativePromptBuilder.makeVehiclePrompt(from: makeVehicleInput(
            systemTrends: [
                NarrativeSystemTrend(system: .thermalManagement, representativeMetricLabel: "pid.coolant", representativeUnit: "°C",
                                     representativeMedian: 89, representativeP95: 96, representativeMaximum: 102,
                                     deviationDirection: .higher, persistence: .persistent, maxAbsoluteDeviation: 1.45, comparisonStatus: .compared),
                NarrativeSystemTrend(system: .powerAndEnvironment, deviationDirection: .insufficientData,
                                     persistence: .insufficientData, comparisonStatus: .insufficientData)
            ],
            environment: NarrativeEnvironmentHeadline(
                averageTemperatureCelsius: nil, hasRain: false, maxWindSpeedMetersPerSecond: nil, availableSessionCount: 3
            ),
            maintenanceEvents: [
                NarrativeMaintenanceSummary(kind: .heavy, workTypes: [.overhaul, .unitSwap],
                                            isDamageReport: true, daysSincePerformed: 7, odometerKilometers: 42_000),
                NarrativeMaintenanceSummary(kind: .light, workTypes: [.inspection], isDamageReport: false, daysSincePerformed: 30, odometerKilometers: nil)
            ],
            overallChangeScore: 0.72
        ))
        XCTAssertTrue(fullVehiclePrompt.contains("総合変化指標: 0.72") && fullVehiclePrompt.contains("sessions=3"))
        XCTAssertTrue(fullVehiclePrompt.contains("metric=pid.coolant(median=89.00, p95=96.00, max=102.00 °C)"))
        XCTAssertTrue(fullVehiclePrompt.contains("kind=heavy, works=[overhaul,unitSwap], damage=true, daysAgo=7, odometer=42000km"))

        let emptyVehiclePrompt = FoundationModelsNarrativePromptBuilder.makeVehiclePrompt(
            from: makeVehicleInput(systemTrends: [], environment: nil, maintenanceEvents: [], overallChangeScore: nil)
        )
        XCTAssertFalse(emptyVehiclePrompt.contains("総合変化指標:"))
        XCTAssertTrue(emptyVehiclePrompt.contains("系統トレンド: なし") && emptyVehiclePrompt.contains("直近整備参考: なし"))
    }

    /// プロンプト構築時に車両自由記述・VIN・ID・生 GPS 座標が遮断され、統計・環境数値のみ含まれることを検証します。
    ///
    /// 責務: Layer 1→Layer 2 変換後のプロンプト文字列に対する PII・自由記述・生座標の非含有を保証します。
    func testPromptBuilderExcludesPIIFreeTextAndRawGPSCoordinates() throws {
        let baseDate = Date(timeIntervalSince1970: 5_000)
        let vehicleID = VehicleID()
        let vehicle = VehicleProfile(
            id: vehicleID, vin: "JF1ZD8SECRET12345", obdIdentifier: "OBD-SECRET-999",
            name: "PrivateOwnerBRZ", manufacturer: "HiddenManufacturer", engineModel: "FA24-SECRET",
            powertrain: .plugInHybrid, energySources: [.gasolinePremium, .electricity],
            note: "Owner: Hanako Sato, SecretGarage", isDefault: true
        )
        var session = ConnectionSession(accountIdentifier: "secret-account-id", startedAt: baseDate, vehicle: ConnectionSessionVehicle(profile: vehicle))
        session.endedAt = baseDate.addingTimeInterval(180)
        session.endReason = .userDisconnected
        let coord = try XCTUnwrap(GeoCoordinate(latitude: 35.681236, longitude: 139.767125))
        let snapshot = try XCTUnwrap(DrivingEnvironmentSnapshot(
            sessionID: session.id, accountIdentifier: "secret-account-id", fetchedAt: baseDate,
            samplingStrategy: .everyFiveKilometers, totalDistanceMeters: 5_000,
            samples: [DrivingEnvironmentSample(
                sequence: 0, coordinate: coord, observedAt: baseDate, distanceFromStartMeters: 0, headingDegrees: 0,
                temperatureCelsius: 21.0, humidityRatio: 0.6, pressureHectopascals: 1_012,
                precipitationIntensityMillimetersPerHour: 1.5, windSpeedMetersPerSecond: 6.5,
                windDirectionDegrees: 180, conditionCode: "rain", symbolName: "cloud.rain", windProjection: nil
            )]
        ))
        let timeline = [SessionLogAnalysisState.TimelineSample(
            sequence: 1, observedAt: baseDate, service: 0x01, pid: 0x05,
            nameKey: "pid.coolant", value: 98.0, unit: "°C", payload: [0x8A], decodingFailure: nil
        )]
        let observation = SessionLogObservationBuilder.buildObservation(
            from: timeline, session: session, estimatedDistanceKilometers: 12.5, environmentSnapshot: snapshot
        )
        let sessionInput = SessionLogObservationBuilder.makeNarrativeInput(from: observation, vehicleProfile: vehicle)
        let sessionPrompt = FoundationModelsNarrativePromptBuilder.makeSessionPrompt(from: sessionInput)
        let instructions = FoundationModelsNarrativePromptBuilder.makeInstructions(for: Locale(identifier: "ja_JP"), allowJumpSuggestions: true)

        XCTAssertTrue(sessionPrompt.contains("プラグインハイブリッド車両（ハイオクガソリン・電力）"))
        XCTAssertTrue(sessionPrompt.contains("98.00") && sessionPrompt.contains("avgTemp=21.0C, hasRain=true, maxWind=6.5m/s"))
        let forbiddenTokens = [
            vehicle.vin, vehicle.obdIdentifier ?? "", vehicle.name, vehicle.manufacturer, vehicle.engineModel,
            vehicle.note, vehicleID.rawValue.uuidString, session.id.rawValue.uuidString, "secret-account-id", "35.681236", "139.767125"
        ]
        for token in forbiddenTokens {
            XCTAssertFalse(sessionPrompt.contains(token), "PII/coordinate leaked in prompt: \(token)")
            XCTAssertFalse(instructions.contains(token), "PII/coordinate leaked in instructions: \(token)")
        }
    }

    /// 車両総括経路（`VehiclePerformanceProfilePolicy` → `VehicleConditionSummaryModel.makeNarrativeInput` → `makeVehiclePrompt`）で PII・整備自由記述が遮断されることを検証します。
    ///
    /// 責務: 車両プロフィールの自由記述や整備タイトル・メモ・実施者名・生 GPS 座標が車両総括プロンプトへ混入しないことを確認します。
    func testVehicleSummaryPromptPipelineExcludesPIIAndMaintenanceFreeText() throws {
        let baseDate = Date(timeIntervalSince1970: 5_000)
        let vehicleID = VehicleID()
        let vehicle = VehicleProfile(
            id: vehicleID, vin: "JF1ZD8VEHICLE9999", obdIdentifier: "OBD-VEH-999",
            name: "VehicleOwnerBRZ", manufacturer: "VehicleSecretMaker", engineModel: "FA24-VEH",
            powertrain: .combustion, energySources: [.gasolinePremium],
            note: "Owner: Taro Suzuki, Tokyo Garage"
        )
        var session = ConnectionSession(
            accountIdentifier: "vehicle-secret-account", startedAt: baseDate, vehicle: ConnectionSessionVehicle(profile: vehicle)
        )
        session.endedAt = baseDate.addingTimeInterval(300)
        session.endReason = .userDisconnected
        session.rawLogSummary.localState = .available
        session.rawLogSummary.recordCount = 1
        let coord = try XCTUnwrap(GeoCoordinate(latitude: 35.681236, longitude: 139.767125))
        let snapshot = try XCTUnwrap(DrivingEnvironmentSnapshot(
            sessionID: session.id, accountIdentifier: "vehicle-secret-account", fetchedAt: baseDate,
            samplingStrategy: .everyFiveKilometers, totalDistanceMeters: 5_000,
            samples: [DrivingEnvironmentSample(
                sequence: 0, coordinate: coord, observedAt: baseDate, distanceFromStartMeters: 0, headingDegrees: 0,
                temperatureCelsius: 21.0, humidityRatio: 0.6, pressureHectopascals: 1_012,
                precipitationIntensityMillimetersPerHour: 0.0, windSpeedMetersPerSecond: 3.0,
                windDirectionDegrees: 180, conditionCode: "clear", symbolName: "sun.max", windProjection: nil
            )]
        ))
        let timeline = [SessionLogAnalysisState.TimelineSample(
            sequence: 1, observedAt: baseDate, service: 0x01, pid: 0x05,
            nameKey: "pid.coolant", value: 91.0, unit: "°C", payload: [0x83], decodingFailure: nil
        )]
        let observation = SessionLogObservationBuilder.buildObservation(
            from: timeline, session: session, estimatedDistanceKilometers: 10.0, environmentSnapshot: snapshot
        )
        let maint = MaintenanceRecord(
            vehicleID: vehicleID, title: "Secret Overhaul Title", performedAt: baseDate, odometerKilometers: 45_000,
            performer: .shop(name: "SecretMaintenanceShop"), notes: "Secret Mechanic Notes",
            workItems: [MaintenanceWorkItem(workType: .overhaul)]
        )
        let profile = VehiclePerformanceProfilePolicy().build(
            vehicle: vehicle, entries: [VehicleTelemetrySessionEntry(session: session, observation: observation)],
            maintenanceRecords: [maint], environmentFilter: .all, referenceDate: baseDate.addingTimeInterval(86_400 * 3)
        )
        let vehicleInput = VehicleConditionSummaryModel.makeNarrativeInput(from: profile)
        let vehiclePrompt = FoundationModelsNarrativePromptBuilder.makeVehiclePrompt(from: vehicleInput)
        let instructions = FoundationModelsNarrativePromptBuilder.makeInstructions(for: Locale(identifier: "ja_JP"), allowJumpSuggestions: false)

        XCTAssertTrue(vehiclePrompt.contains("内燃機関車両（ハイオクガソリン）"))
        XCTAssertTrue(vehiclePrompt.contains("kind=heavy, works=[overhaul]"))
        XCTAssertTrue(vehiclePrompt.contains("avgTemp=21.0C"))
        let forbiddenTokens = [
            vehicle.vin, vehicle.obdIdentifier ?? "", vehicle.name, vehicle.manufacturer, vehicle.engineModel,
            vehicle.note, vehicleID.rawValue.uuidString, session.id.rawValue.uuidString, "vehicle-secret-account",
            "Secret Overhaul Title", "SecretMaintenanceShop", "Secret Mechanic Notes", "35.681236", "139.767125"
        ]
        for token in forbiddenTokens {
            XCTAssertFalse(vehiclePrompt.contains(token), "PII leaked in vehicle prompt: \(token)")
            XCTAssertFalse(instructions.contains(token), "PII leaked in instructions: \(token)")
        }
    }

    /// `makeVehicleClassificationLabel` が全動力構成と全エネルギー源・空配列・複数組み合わせを正しく変換することを検証します。
    ///
    /// 責務: 全 `VehiclePowertrainKind`・全 `VehicleEnergySource` の境界網羅と PII 非含有を確認します。
    func testVehicleClassificationLabelCoversAllPowertrainsAndEnergySources() {
        let expectedPowertrains: [(VehiclePowertrainKind, String)] = [
            (.combustion, "内燃機関車両"), (.hybrid, "ハイブリッド車両"), (.plugInHybrid, "プラグインハイブリッド車両"),
            (.batteryElectric, "電気自動車"), (.fuelCell, "燃料電池車両"), (.other, "その他パワートレイン車両")
        ]
        XCTAssertEqual(expectedPowertrains.count, VehiclePowertrainKind.allCases.count)
        for (kind, label) in expectedPowertrains {
            XCTAssertEqual(SessionAnalysisNarrativeInput.makeVehicleClassificationLabel(powertrain: kind, energySources: []), label)
        }

        let expectedSources: [(VehicleEnergySource, String)] = [
            (.gasoline, "ガソリン"), (.gasolinePremium, "ハイオクガソリン"), (.gasolineRegular, "レギュラーガソリン"),
            (.diesel, "軽油"), (.lpg, "LPG"), (.cng, "CNG"), (.hydrogen, "水素"), (.electricity, "電力"), (.other, "その他エネルギー")
        ]
        XCTAssertEqual(expectedSources.count, VehicleEnergySource.allCases.count)
        for (source, sourceLabel) in expectedSources {
            XCTAssertEqual(
                SessionAnalysisNarrativeInput.makeVehicleClassificationLabel(powertrain: .hybrid, energySources: [source]),
                "ハイブリッド車両（\(sourceLabel)）"
            )
        }
        XCTAssertEqual(
            SessionAnalysisNarrativeInput.makeVehicleClassificationLabel(powertrain: .plugInHybrid, energySources: [.gasolineRegular, .electricity]),
            "プラグインハイブリッド車両（レギュラーガソリン・電力）"
        )
    }

    /// Port DTO の変換イニシャライザと `SessionAnalysisNarrativeUnavailableReason.localizationKey` を検証します。
    ///
    /// 責務: `NarrativeCoverageSummary`・`NarrativeEnvironmentHeadline`・`NarrativeMaintenanceSummary`・`NarrativeJumpSuggestion`・非利用理由キーを確認します。
    func testNarrativePortSupportInitializersAndUnavailableLocalizationKeys() {
        let reasons: [(SessionAnalysisNarrativeUnavailableReason, String)] = [
            (.unsupportedHardware, "analysis.ai_summary.unavailable.unsupportedHardware"),
            (.appleIntelligenceDisabled, "analysis.ai_summary.unavailable.appleIntelligenceDisabled"),
            (.modelNotReady, "analysis.ai_summary.unavailable.modelNotReady"),
            (.generationFailed, "analysis.ai_summary.unavailable.generationFailed"),
            (.cancelled, "analysis.ai_summary.unavailable.cancelled")
        ]
        for (reason, key) in reasons { XCTAssertEqual(reason.localizationKey, key) }

        let sysCoverage = SystemTelemetryCoverage(
            system: .thermalManagement, observedPIDCount: 2, baselineExpectedPIDCount: 3,
            missingBaselinePIDs: [OBDPIDRequest(service: 0x01, pid: 0x3C)], totalSampleCount: 15
        )
        let coverageSummary = NarrativeCoverageSummary(coverage: TelemetryObservationCoverage(systemCoverages: [sysCoverage]))
        XCTAssertEqual(coverageSummary.observedPIDCount, 2)
        XCTAssertEqual(coverageSummary.baselineExpectedPIDCount, 3)
        XCTAssertEqual(coverageSummary.overallStatus, .partial)
        XCTAssertEqual(coverageSummary.systems.first?.totalSampleCount, 15)

        let envFromSummary = NarrativeEnvironmentHeadline(summary: SessionTelemetryEnvironmentSummary(
            averageTemperatureCelsius: 18.0, hasRain: false, maxWindSpeedMetersPerSecond: 4.0
        ))
        XCTAssertNil(envFromSummary.availableSessionCount)
        XCTAssertEqual(envFromSummary.averageTemperatureCelsius, 18.0)

        let envFromAggregate = NarrativeEnvironmentHeadline(aggregate: VehiclePerformanceProfile.EnvironmentAggregate(
            availableSnapshotSessionCount: 4, dryAndCalmSessionCount: 2, rainOrStrongWindSessionCount: 2,
            averageTemperatureCelsius: 23.5, maxWindSpeedMetersPerSecond: 9.2, rainySessionCount: 1
        ))
        XCTAssertTrue(envFromAggregate.hasRain)
        XCTAssertEqual(envFromAggregate.availableSessionCount, 4)

        let maintSummary = NarrativeMaintenanceSummary(summary: VehiclePerformanceProfile.SafeMaintenanceSummary(
            performedAt: Self.fixedNow, odometerKilometers: 50_100, kind: .light,
            workTypes: [.periodicReplacement], isDamageReport: false, daysSincePerformed: 12
        ))
        XCTAssertEqual(maintSummary.kind, .light)
        XCTAssertEqual(maintSummary.workTypes, [.periodicReplacement])
        XCTAssertEqual(maintSummary.daysSincePerformed, 12)
        XCTAssertEqual(maintSummary.odometerKilometers, 50_100)
        XCTAssertEqual(NarrativeJumpSuggestion(eventID: "evt-jump", observedAt: Self.fixedNow, title: "t", detail: "d").id, "evt-jump")
    }

    #if canImport(FoundationModels)
    /// テスト用モックを注入した `FoundationModelsSessionNarrativeGenerator` を構築します。
    ///
    /// 責務: 固定日時と指定ロケールで再現可能なジェネレータを生成します。
    private func makeGenerator(client: MockNarrativeClient, localeIdentifier: String = "ja_JP") -> FoundationModelsSessionNarrativeGenerator {
        let fixedNow = Self.fixedNow
        return FoundationModelsSessionNarrativeGenerator(
            client: client, safetyValidator: SessionAnalysisSafetyValidator(),
            nowProvider: { fixedNow }, localeProvider: { Locale(identifier: localeIdentifier) }
        )
    }

    /// 安全性チェックを通過する標準的な `GenerableSessionNarrative` を生成します。
    ///
    /// 責務: 正常系および単一項目書き換えテスト向けのベース構造化出力を提供します。
    private func makeValidGenerable(
        headline: String = "安定した走行観察", summary: String = "主要指標の中央値は基準範囲内で推移しました。",
        drivingBehaviorNote: String = "穏やかな速度域の走行が中心です。", attentionViewpoints: [String] = ["水温の推移確認"],
        jumpSuggestions: [GenerableJumpSuggestion] = []
    ) -> GenerableSessionNarrative {
        GenerableSessionNarrative(
            headline: headline, summary: summary, drivingBehaviorNote: drivingBehaviorNote,
            attentionViewpoints: attentionViewpoints, jumpSuggestions: jumpSuggestions
        )
    }
    #endif

    private func makeSessionInput(
        highlightEvents: [NarrativeHighlightFact] = [],
        systemFacts: [NarrativeSystemFact] = [],
        environment: NarrativeEnvironmentHeadline? = nil,
        distanceKilometers: Double? = 10.0
    ) -> SessionAnalysisNarrativeInput {
        FoundationModelsNarrativeFixtures.makeSessionInput(
            highlightEvents: highlightEvents, systemFacts: systemFacts, environment: environment, distanceKilometers: distanceKilometers
        )
    }

    private func makeVehicleInput(
        systemTrends: [NarrativeSystemTrend] = [],
        environment: NarrativeEnvironmentHeadline? = nil,
        maintenanceEvents: [NarrativeMaintenanceSummary] = [],
        overallChangeScore: Double? = 0.25
    ) -> VehicleConditionNarrativeInput {
        FoundationModelsNarrativeFixtures.makeVehicleInput(
            systemTrends: systemTrends, environment: environment, maintenanceEvents: maintenanceEvents, overallChangeScore: overallChangeScore
        )
    }
}
