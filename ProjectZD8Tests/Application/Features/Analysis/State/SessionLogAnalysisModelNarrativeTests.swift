import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SessionLogAnalysisModel` の AI サマリー生成・再試行・キャンセル・世代競合・PII 遮断を検証します。
@MainActor
final class SessionLogAnalysisModelNarrativeTests: XCTestCase {
    /// ポート注入時かつ時系列非空時に自動で AI 生成が走り、車両区分と環境数値のみが渡ることを検証します。
    ///
    /// 責務: `.loaded` 遷移と同時決定論観察構築、PII 遮断入力構築、`.generating` → `.available` 遷移を確認します。
    func testNarrativeGenerationRunsAutomaticallyWhenPortInjectedAndExcludesPII() async throws {
        let vehicle = VehicleProfile(
            vin: "JF1ZD8SECRET99999",
            name: "HiddenOwnerCar",
            manufacturer: "HiddenMaker",
            engineModel: "FA24",
            powertrain: .combustion,
            energySources: [.gasolinePremium],
            note: "Owner Private Note"
        )
        let session = makeSession(vehicle: vehicle)
        let rawRepo = ScriptedSessionLogRawRepository()
        rawRepo.entriesBySession[session.id] = [
            makeEntry(sequence: 1, pid: 0x0C, payload: [0x1A, 0xF8]),
            makeEntry(sequence: 2, pid: 0x0D, payload: [0x50])
        ]
        let vehicleRepo = NarrativeTestVehicleRepository(vehiclesByAccount: ["account-a": [vehicle]])
        let envPort = SessionEnvironmentWeatherPortFake()
        let snapshot = try makeSnapshot(sessionID: session.id)
        envPort.savedResults[session.id] = .available(snapshot)

        let narrative = SessionAnalysisNarrative(
            headline: "高速巡航主体の安定した走行",
            summary: "回転数と車速の統計が記録されました。",
            drivingBehaviorNote: "速度 80 km/h 付近の巡航が中心です。",
            attentionViewpoints: ["冷却水温の確認"],
            jumpSuggestions: [],
            generatedAt: Date(timeIntervalSince1970: 2_000)
        )
        let narrativePort = ScriptedNarrativePort()
        narrativePort.nextResult = .available(narrative)

        let model = makeModel(
            rawRepo: rawRepo,
            definitions: [
                pidDefinition(pid: 0x0C, nameKey: "pid.rpm", bytes: 2, formula: "((A*256)+B)/4", unit: "rpm", max: 16_383.75),
                pidDefinition(pid: 0x0D, nameKey: "pid.speed", bytes: 1, formula: "A", unit: "km/h", max: 255)
            ],
            narrativePort: narrativePort,
            vehicleRepository: vehicleRepo,
            environmentPort: envPort
        )
        model.send(.accountIdentifierChanged("account-a"))
        model.send(.sessionSelected(session))
        await model.waitUntilIdle()

        XCTAssertEqual(model.state.phase, .loaded)
        XCTAssertNotNil(model.state.observation)
        XCTAssertEqual(model.state.narrativePhase, .available(narrative))
        XCTAssertEqual(narrativePort.receivedInputs.count, 1)

        let captured = try XCTUnwrap(narrativePort.receivedInputs.first)
        XCTAssertEqual(
            captured.vehicleClassificationLabel,
            SessionAnalysisNarrativeInput.makeVehicleClassificationLabel(
                powertrain: .combustion,
                energySources: [.gasolinePremium]
            )
        )
        XCTAssertEqual(try XCTUnwrap(captured.environmentHeadline?.averageTemperatureCelsius), 22.5, accuracy: 0.01)
        XCTAssertFalse(captured.vehicleClassificationLabel.contains(vehicle.name))
        XCTAssertFalse(captured.vehicleClassificationLabel.contains(vehicle.vin))
        XCTAssertFalse(captured.vehicleClassificationLabel.contains(vehicle.note))
    }

    /// `.narrativeRequested` で失敗から再試行でき、生成中の重複要求は無視されることを検証します。
    ///
    /// 責務: `.unavailable` → `.generating` → `.available` の再試行経路と二重起動防止を確認します。
    func testNarrativeRequestedRetriesFromUnavailableAndIgnoresDuplicateWhileGenerating() async {
        let session = makeSession()
        let rawRepo = ScriptedSessionLogRawRepository()
        rawRepo.entriesBySession[session.id] = [makeEntry(sequence: 1, pid: 0x0C, payload: [0x1A, 0xF8])]
        let narrativePort = ScriptedNarrativePort()
        narrativePort.nextResult = .unavailable(.generationFailed)

        let model = makeModel(
            rawRepo: rawRepo,
            definitions: [pidDefinition(pid: 0x0C, nameKey: "pid.rpm", bytes: 2, formula: "((A*256)+B)/4", unit: "rpm", max: 16_383.75)],
            narrativePort: narrativePort
        )
        model.send(.accountIdentifierChanged("account-a"))
        model.send(.sessionSelected(session))
        await model.waitUntilIdle()

        XCTAssertEqual(model.state.narrativePhase, .unavailable(.generationFailed))
        XCTAssertEqual(narrativePort.callCount, 1)

        narrativePort.holdsResponse = true
        model.send(.narrativeRequested)
        await LocationRecordingBoundedWaiter.waitUntil("narrative generating") {
            narrativePort.isWaitingResponse
        }
        XCTAssertEqual(model.state.narrativePhase, .generating)
        XCTAssertEqual(narrativePort.callCount, 2)

        model.send(.narrativeRequested)
        await LocationRecordingBoundedWaiter.settle()
        XCTAssertEqual(narrativePort.callCount, 2)

        let recovered = SessionAnalysisNarrative(
            headline: "再生成完了",
            summary: "再試行で要約を作成しました。",
            drivingBehaviorNote: "記録サンプル 1 件。",
            attentionViewpoints: [],
            jumpSuggestions: [],
            generatedAt: Date(timeIntervalSince1970: 3_000)
        )
        narrativePort.resume(with: .available(recovered))
        await model.waitUntilIdle()

        XCTAssertEqual(model.state.narrativePhase, .available(recovered))
    }

    /// 時系列が空の場合は自動生成を起動せず、明示的な `.narrativeRequested` のみ応答することを検証します。
    ///
    /// 責務: 空ログでの不要な推論回避と手動要求時の明示的生成を確認します。
    func testEmptyTimelineSkipsAutoNarrativeAndAllowsExplicitRequest() async {
        let session = makeSession()
        let rawRepo = ScriptedSessionLogRawRepository()
        rawRepo.entriesBySession[session.id] = []
        let narrativePort = ScriptedNarrativePort()
        narrativePort.nextResult = .unavailable(.appleIntelligenceDisabled)

        let model = makeModel(rawRepo: rawRepo, narrativePort: narrativePort)
        model.send(.accountIdentifierChanged("account-a"))
        model.send(.sessionSelected(session))
        await model.waitUntilIdle()

        XCTAssertEqual(model.state.phase, .loaded)
        XCTAssertTrue(model.state.timeline.isEmpty)
        XCTAssertNotNil(model.state.observation)
        XCTAssertEqual(model.state.narrativePhase, .idle)
        XCTAssertEqual(narrativePort.callCount, 0)

        model.send(.narrativeRequested)
        await model.waitUntilIdle()

        XCTAssertEqual(narrativePort.callCount, 1)
        XCTAssertEqual(model.state.narrativePhase, .unavailable(.appleIntelligenceDisabled))
    }

    /// 生成中にアカウント切替・別セッション選択・`.dismissed`・`.sessionHidden` が起きると古い結果が破棄されることを検証します。
    ///
    /// 責務: `narrativeTask` キャンセルと `narrativeGeneration` 検証による旧世代結果の完全遮断を確認します。
    func testCancellationAndStaleNarrativeResultsAreDiscardedAcrossLifecycleEvents() async {
        let rawRepo = ScriptedSessionLogRawRepository()
        let sessionA = makeSession()
        let sessionB = makeSession()
        rawRepo.entriesBySession[sessionA.id] = [makeEntry(sequence: 1, pid: 0x0C, payload: [0x1A, 0xF8])]
        rawRepo.entriesBySession[sessionB.id] = [makeEntry(sequence: 2, pid: 0x0C, payload: [0x20, 0x00])]

        let staleNarrative = SessionAnalysisNarrative(
            headline: "古い結果",
            summary: "破棄されるべき結果",
            drivingBehaviorNote: "old",
            attentionViewpoints: [],
            jumpSuggestions: [],
            generatedAt: Date(timeIntervalSince1970: 4_000)
        )
        let freshNarrative = SessionAnalysisNarrative(
            headline: "新しい結果",
            summary: "採用されるべき結果",
            drivingBehaviorNote: "new",
            attentionViewpoints: [],
            jumpSuggestions: [],
            generatedAt: Date(timeIntervalSince1970: 5_000)
        )

        // 1. セッション切替で旧生成結果を破棄
        let port1 = ScriptedNarrativePort()
        port1.holdsResponse = true
        let model1 = makeModel(
            rawRepo: rawRepo,
            definitions: [pidDefinition(pid: 0x0C, nameKey: "pid.rpm", bytes: 2, formula: "((A*256)+B)/4", unit: "rpm", max: 16_383.75)],
            narrativePort: port1
        )
        model1.send(.accountIdentifierChanged("account-a"))
        model1.send(.sessionSelected(sessionA))
        await LocationRecordingBoundedWaiter.waitUntil("narrative generating 1") { port1.isWaitingResponse }

        port1.holdsResponse = false
        port1.nextResult = .available(freshNarrative)
        model1.send(.sessionSelected(sessionB))
        await model1.waitUntilIdle()
        port1.resume(with: .available(staleNarrative), all: true)
        await LocationRecordingBoundedWaiter.settle()

        XCTAssertEqual(model1.state.sessionID, sessionB.id)
        XCTAssertEqual(model1.state.narrativePhase, .available(freshNarrative))

        // 2. アカウント切替・dismiss・sessionHidden によるキャンセルと状態リセット
        for action in [
            SessionLogAnalysisAction.accountIdentifierChanged("account-b"),
            .dismissed,
            .sessionHidden(sessionA.id)
        ] {
            let port = ScriptedNarrativePort()
            port.holdsResponse = true
            let model = makeModel(
                rawRepo: rawRepo,
                definitions: [pidDefinition(pid: 0x0C, nameKey: "pid.rpm", bytes: 2, formula: "((A*256)+B)/4", unit: "rpm", max: 16_383.75)],
                narrativePort: port
            )
            model.send(.accountIdentifierChanged("account-a"))
            model.send(.sessionSelected(sessionA))
            await LocationRecordingBoundedWaiter.waitUntil("narrative generating") { port.isWaitingResponse }

            model.send(.sessionHidden(ConnectionSessionID()))
            XCTAssertEqual(model.state.sessionID, sessionA.id)

            model.send(action)
            port.resume(with: .available(staleNarrative), all: true)
            await LocationRecordingBoundedWaiter.settle()
            XCTAssertEqual(model.state, SessionLogAnalysisState())
        }
    }

    private func makeModel(
        rawRepo: ScriptedSessionLogRawRepository,
        definitions: [OBDPIDDefinition] = [],
        narrativePort: (any SessionAnalysisNarrativePort)? = nil,
        vehicleRepository: (any VehicleRepository)? = nil,
        environmentPort: (any SessionEnvironmentWeatherPort)? = nil
    ) -> SessionLogAnalysisModel {
        SessionLogAnalysisModel(
            state: .init(),
            decodeTimeline: DecodeSessionLogTimelineUseCase(
                rawLogRepository: rawRepo,
                definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: definitions)
            ),
            narrativePort: narrativePort,
            vehicleRepository: vehicleRepository,
            environmentPort: environmentPort
        )
    }

    private func makeSession(vehicle: VehicleProfile? = nil) -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: "account-a",
            startedAt: Date(timeIntervalSince1970: 1_000),
            vehicle: vehicle.map { ConnectionSessionVehicle(profile: $0) }
        )
        session.endedAt = Date(timeIntervalSince1970: 1_120)
        session.endReason = .userDisconnected
        return session
    }

    private func makeEntry(sequence: Int64, pid: UInt8, payload: [UInt8]) -> ConnectionSessionRawLogEntry {
        ConnectionSessionRawLogEntry(
            sequence: sequence,
            observedAt: Date(timeIntervalSince1970: 1_000 + Double(sequence) * 10),
            batchElapsedNanoseconds: UInt64(sequence),
            service: 0x01,
            pid: UInt16(pid),
            payload: payload
        )
    }

    private func pidDefinition(
        pid: UInt8,
        nameKey: String,
        bytes: Int,
        formula: String,
        unit: String,
        max: Double
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: 0x01,
            pid: UInt16(pid),
            nameKey: nameKey,
            requiredByteCount: bytes,
            formula: formula,
            unit: unit,
            minimumValue: 0,
            maximumValue: max,
            sourceURI: "test://\(pid)",
            revision: 1
        )
    }

    private func makeSnapshot(sessionID: ConnectionSessionID) throws -> DrivingEnvironmentSnapshot {
        let sample = DrivingEnvironmentSample(
            sequence: 0,
            coordinate: try XCTUnwrap(GeoCoordinate(latitude: 35.0, longitude: 139.0)),
            observedAt: Date(timeIntervalSince1970: 1_000),
            distanceFromStartMeters: 0,
            headingDegrees: 0,
            temperatureCelsius: 22.5,
            humidityRatio: 0.5,
            pressureHectopascals: 1_013,
            precipitationIntensityMillimetersPerHour: 0,
            windSpeedMetersPerSecond: 3.0,
            windDirectionDegrees: 90,
            conditionCode: "clear",
            symbolName: "sun.max",
            windProjection: nil
        )
        return try XCTUnwrap(
            DrivingEnvironmentSnapshot(
                sessionID: sessionID,
                accountIdentifier: "account-a",
                fetchedAt: Date(timeIntervalSince1970: 1_000),
                samplingStrategy: .everyFiveKilometers,
                totalDistanceMeters: 5_000,
                samples: [sample]
            )
        )
    }
}

/// 生成応答の保留・入力検証を制御できる単体テスト用 AI サマリーポート Fake です。
@MainActor
private final class ScriptedNarrativePort: SessionAnalysisNarrativePort {
    var nextResult: SessionAnalysisNarrativeResult = .unavailable(.unsupportedHardware)
    var holdsResponse = false
    private(set) var callCount = 0
    private(set) var receivedInputs: [SessionAnalysisNarrativeInput] = []
    private var continuations: [CheckedContinuation<SessionAnalysisNarrativeResult, Never>] = []

    var isWaitingResponse: Bool { !continuations.isEmpty }

    func resume(with result: SessionAnalysisNarrativeResult, all: Bool = false) {
        if all {
            while !continuations.isEmpty {
                continuations.removeFirst().resume(returning: result)
            }
        } else if !continuations.isEmpty {
            continuations.removeFirst().resume(returning: result)
        }
    }

    nonisolated func generateSessionNarrative(from input: SessionAnalysisNarrativeInput) async -> SessionAnalysisNarrativeResult {
        await MainActor.run {
            callCount += 1
            receivedInputs.append(input)
        }
        let shouldHold = await MainActor.run { holdsResponse }
        if !shouldHold {
            return await MainActor.run { nextResult }
        }
        return await withCheckedContinuation { continuation in
            Task { @MainActor in
                continuations.append(continuation)
            }
        }
    }

    nonisolated func generateVehicleNarrative(from input: VehicleConditionNarrativeInput) async -> SessionAnalysisNarrativeResult {
        .unavailable(.unsupportedHardware)
    }
}

/// 車両一般分類取得だけを差し替えられるテスト用車両リポジトリです。
@MainActor
private final class NarrativeTestVehicleRepository: VehicleRepository {
    var vehiclesByAccount: [String: [VehicleProfile]]

    init(vehiclesByAccount: [String: [VehicleProfile]] = [:]) {
        self.vehiclesByAccount = vehiclesByAccount
    }

    func loadVehicles(for accountIdentifier: String) async throws -> [VehicleProfile] {
        vehiclesByAccount[accountIdentifier] ?? []
    }

    func allVehiclesIncludingDeleted(for accountIdentifier: String) async throws -> [VehicleProfile] {
        vehiclesByAccount[accountIdentifier] ?? []
    }

    func saveVehicle(_ vehicle: VehicleProfile, for accountIdentifier: String) async throws {}
    func replaceAll(_ vehicles: [VehicleProfile], for accountIdentifier: String) async throws {}
    func deleteVehicle(id: VehicleID, for accountIdentifier: String) async throws {}
    func deleteAllVehicles(for accountIdentifier: String) async throws {}
}
