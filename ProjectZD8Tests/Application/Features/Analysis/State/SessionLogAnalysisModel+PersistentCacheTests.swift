import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SessionLogAnalysisModel` の単一セッション永続キャッシュ照合・保存・進行中除外・フォールバック・ドレイン待機を検証します。
extension SessionLogAnalysisModelTests {
    /// キャッシュミス時の保存後、再選択で Raw デコードをスキップして全状態と AI 要約を復元することを検証します。
    ///
    /// 責務: ヒット時のデコード省略、キー引数一致、`timeline`/全可視化項目/観察/インスペクター復元、AI 要約起動、`rawLogRestored` 非発火を確認します。
    func testPersistentCacheMissSavesSnapshotAndHitSkipsDecodingAndStartsNarrative() async throws {
        let base = Date(timeIntervalSince1970: 1_720_000_000)
        let rawRepo = ScriptedSessionLogRawRepository()
        let session = makeEndedSession(base: base, localState: .available)
        rawRepo.entriesBySession[session.id] = makeRichCacheEntries(base: base)
        let cachePort = SingleSessionPersistentCacheFake()
        let narrativePort = PersistentCacheNarrativeFake()
        let definitions = makeCacheDefinitions()
        var restoredCalls = 0

        let firstModel = makePersistentModel(
            rawRepo: rawRepo, definitions: definitions, cachePort: cachePort,
            narrativePort: narrativePort, rawLogRestored: { restoredCalls += 1 }
        )
        firstModel.send(.accountIdentifierChanged("account-a"))
        firstModel.send(.sessionSelected(session))
        await firstModel.waitUntilIdle()

        XCTAssertEqual(firstModel.state.phase, .loaded)
        XCTAssertEqual(rawRepo.entryCountCalls, 1)
        XCTAssertEqual(cachePort.loadCalls.count, 1)
        let savedCall = try XCTUnwrap(cachePort.saveCalls.first)
        XCTAssertEqual(savedCall.0, session.id)
        XCTAssertEqual(savedCall.1, "account-a")
        XCTAssertEqual(savedCall.2, AnalysisCacheReusePolicy.currentSchemaVersion)
        XCTAssertEqual(savedCall.3.count, 64)
        let expectedState = firstModel.state
        XCTAssertFalse(expectedState.componentInsights.isEmpty)
        XCTAssertFalse(expectedState.relationships.isEmpty)

        let secondModel = makePersistentModel(
            rawRepo: rawRepo, definitions: definitions, cachePort: cachePort,
            narrativePort: narrativePort, rawLogRestored: { restoredCalls += 1 }
        )
        secondModel.send(.accountIdentifierChanged("account-a"))
        secondModel.send(.sessionSelected(session))
        await secondModel.waitUntilIdle()

        XCTAssertEqual(rawRepo.entryCountCalls, 1)
        XCTAssertEqual(cachePort.loadCalls.count, 2)
        XCTAssertEqual(cachePort.loadCalls[1].0, session.id)
        XCTAssertEqual(cachePort.loadCalls[1].1, "account-a")
        XCTAssertEqual(cachePort.loadCalls[1].2, AnalysisCacheReusePolicy.currentSchemaVersion)
        XCTAssertEqual(cachePort.loadCalls[1].3, savedCall.3)
        XCTAssertEqual(cachePort.saveCalls.count, 1)
        XCTAssertEqual(restoredCalls, 0)
        XCTAssertEqual(secondModel.state.phase, .loaded)
        XCTAssertEqual(secondModel.state.timeline, expectedState.timeline)
        XCTAssertEqual(secondModel.state.decodedSampleCount, expectedState.decodedSampleCount)
        XCTAssertEqual(secondModel.state.totalSampleCount, expectedState.totalSampleCount)
        XCTAssertEqual(secondModel.state.pidSeries, expectedState.pidSeries)
        XCTAssertEqual(secondModel.state.performanceSummary, expectedState.performanceSummary)
        XCTAssertEqual(secondModel.state.componentInsights, expectedState.componentInsights)
        XCTAssertEqual(secondModel.state.relationships, expectedState.relationships)
        XCTAssertEqual(secondModel.state.observation, expectedState.observation)
        XCTAssertEqual(secondModel.state.appliedInspectorPresentation, expectedState.appliedInspectorPresentation)
        XCTAssertEqual(secondModel.state.narrativePhase, .available(narrativePort.narrative))
    }

    /// 進行中セッション（`endedAt == nil`）は永続キャッシュの照合も保存も行われないことを検証します。
    ///
    /// 責務: 未終了セッションのキャッシュ混入防止を確認します。
    func testOngoingSessionSkipsPersistentCacheLookupAndSave() async {
        let base = Date(timeIntervalSince1970: 1_720_000_000)
        let rawRepo = ScriptedSessionLogRawRepository()
        var ongoing = makeEndedSession(base: base, localState: .available)
        ongoing.endedAt = nil
        ongoing.endReason = nil
        rawRepo.entriesBySession[ongoing.id] = [makeCacheTimelineEntry(seq: 1, base: base, pid: 0x0C, payload: [0x1A, 0xF8])]

        let cachePort = SingleSessionPersistentCacheFake()
        let model = SessionLogAnalysisModel(
            state: .init(),
            decodeTimeline: DecodeSessionLogTimelineUseCase(
                rawLogRepository: rawRepo,
                definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: makeCacheDefinitions())
            ),
            sessionCachePort: cachePort
        )
        model.send(.accountIdentifierChanged("account-a"))
        model.send(.sessionSelected(ongoing))
        await model.waitUntilIdle()

        XCTAssertEqual(model.state.phase, .loaded)
        XCTAssertTrue(cachePort.loadCalls.isEmpty)
        XCTAssertTrue(cachePort.saveCalls.isEmpty)
    }

    /// `definitionMap` 失敗・破損キャッシュ・読込/保存失敗時に通常デコードへフォールバックし、表示を阻害しないことを検証します。
    ///
    /// 責務: `resolveDefinitionsForCache` の照合/保存スキップ、破損JSON無視、読込/保存I/Oエラー非阻害を確認します。
    func testDefinitionMapFailureCorruptPayloadAndIOErrorsFallbackSafely() async throws {
        enum StubError: Error { case definitionFailed, ioFailed }
        let base = Date(timeIntervalSince1970: 1_720_000_000)
        let session = makeEndedSession(base: base, localState: .available)
        let rawRepo = ScriptedSessionLogRawRepository()
        rawRepo.entriesBySession[session.id] = [makeCacheTimelineEntry(seq: 1, base: base, pid: 0x0C, payload: [0x1A, 0xF8])]

        let defRepo = ScriptedDefinitionRepository(definitionsList: makeCacheDefinitions())
        defRepo.failOnCalls = [1, 3]
        let cachePort = SingleSessionPersistentCacheFake()
        let model1 = makePersistentModel(rawRepo: rawRepo, defRepo: defRepo, cachePort: cachePort)
        model1.send(.accountIdentifierChanged("account-a"))
        model1.send(.sessionSelected(session))
        await model1.waitUntilIdle()

        XCTAssertEqual(model1.state.phase, .loaded)
        XCTAssertTrue(cachePort.loadCalls.isEmpty)
        XCTAssertTrue(cachePort.saveCalls.isEmpty)

        // 正規キーで一度保存してからペイロードのみ破損させ、キー一致後の JSON 復号失敗フォールバックを検証する
        let seedModel = makePersistentModel(rawRepo: rawRepo, definitions: makeCacheDefinitions(), cachePort: cachePort)
        seedModel.send(.accountIdentifierChanged("account-a"))
        seedModel.send(.sessionSelected(session))
        await seedModel.waitUntilIdle()
        XCTAssertEqual(cachePort.saveCalls.count, 1)
        let entryCountBeforeCorrupt = rawRepo.entryCountCalls

        cachePort.corruptPayload(for: session.id, data: Data("not-valid-json".utf8))
        cachePort.saveError = StubError.ioFailed
        let model2 = makePersistentModel(rawRepo: rawRepo, definitions: makeCacheDefinitions(), cachePort: cachePort)
        model2.send(.accountIdentifierChanged("account-a"))
        model2.send(.sessionSelected(session))
        await model2.waitUntilIdle()

        XCTAssertEqual(model2.state.phase, .loaded)
        XCTAssertEqual(cachePort.loadCalls.count, 2)
        XCTAssertEqual(rawRepo.entryCountCalls, entryCountBeforeCorrupt + 1)
        XCTAssertEqual(model2.state.timeline.count, 1)

        cachePort.loadError = StubError.ioFailed
        let model3 = makePersistentModel(rawRepo: rawRepo, definitions: makeCacheDefinitions(), cachePort: cachePort)
        model3.send(.accountIdentifierChanged("account-a"))
        model3.send(.sessionSelected(session))
        await model3.waitUntilIdle()

        XCTAssertEqual(model3.state.phase, .loaded)
        XCTAssertEqual(rawRepo.entryCountCalls, entryCountBeforeCorrupt + 2)
    }

    /// `waitUntilIdle()` が保留中の永続キャッシュ保存完了まで待機し、アカウント切替時の世代ガードが機能することを検証します。
    ///
    /// 責務: `activeTasks` による保存完了ドレイン保証および保存前アカウント切替時の誤保存防止を確認します。
    func testWaitUntilIdleDrainsInFlightCacheSaveAndAccountSwitchPreventsStaleSave() async throws {
        let base = Date(timeIntervalSince1970: 1_720_000_000)
        let session = makeEndedSession(base: base, localState: .available)
        let rawRepo = ScriptedSessionLogRawRepository()
        rawRepo.entriesBySession[session.id] = [makeCacheTimelineEntry(seq: 1, base: base, pid: 0x0C, payload: [0x1A, 0xF8])]

        let cachePort = SingleSessionPersistentCacheFake()
        cachePort.holdsSave = true
        let model = makePersistentModel(rawRepo: rawRepo, definitions: makeCacheDefinitions(), cachePort: cachePort)
        model.send(.accountIdentifierChanged("account-a"))
        model.send(.sessionSelected(session))

        for _ in 0..<2_000 where !cachePort.isWaitingSave {
            await Task.yield()
        }
        XCTAssertTrue(cachePort.isWaitingSave)

        let drainTask = Task { await model.waitUntilIdle() }
        for _ in 0..<20 { await Task.yield() }
        XCTAssertFalse(cachePort.didFinishSave)

        cachePort.resumeSave()
        await drainTask.value
        XCTAssertTrue(cachePort.didFinishSave)
        XCTAssertEqual(cachePort.saveCalls.count, 1)
        let validSnapshotData = try XCTUnwrap(cachePort.entries[session.id]?.payloadData)

        let stalePort = SingleSessionPersistentCacheFake()
        stalePort.holdsLoad = true
        let staleModel = makePersistentModel(rawRepo: rawRepo, definitions: makeCacheDefinitions(), cachePort: stalePort)
        staleModel.send(.accountIdentifierChanged("account-a"))
        staleModel.send(.sessionSelected(session))
        for _ in 0..<2_000 where !stalePort.isWaitingLoad {
            await Task.yield()
        }
        staleModel.send(.accountIdentifierChanged("account-b"))
        stalePort.resumeLoad(with: validSnapshotData)
        await staleModel.waitUntilIdle()
        XCTAssertEqual(staleModel.state, SessionLogAnalysisState())
        XCTAssertTrue(stalePort.saveCalls.isEmpty)
    }

    /// `.removed` セッションのダウンロード確定経路では永続キャッシュ照合をスキップして通常復元へ進むことを検証します。
    ///
    /// 責務: `downloadsRaw == true` 時に `loadSingleSessionAnalysis` を呼ばずに復元・デコード・保存することを確かめます。
    func testRemovedSessionDownloadPathSkipsCacheLookupAndPersistsAfterRestore() async throws {
        let local = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let base = Date(timeIntervalSince1970: 1_720_000_000)
        let session = makeEndedSession(base: base, localState: .removed)
        try local.importCloudMetadata(ConnectionSessionCloudMetadata(session: session, manifestDigest: "manifest"))
        let transferRepo = ScriptedSessionLogTransferRepository()
        transferRepo.holdsDownload = true
        let entry = makeCacheTimelineEntry(seq: 0, base: base, pid: 0x0C, payload: [0x1A, 0xF8])
        let transfer = VerifiedConnectionSessionTransfer(
            package: ConnectionSessionTransferPackage(session: session, entries: [entry]),
            manifestDigest: "manifest"
        )
        let cachePort = SingleSessionPersistentCacheFake()
        let model = SessionLogAnalysisModel(
            state: .init(),
            decodeTimeline: DecodeSessionLogTimelineUseCase(
                rawLogRepository: local,
                definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: makeCacheDefinitions())
            ),
            prepareRawLog: PrepareConnectionSessionRawLogUseCase(
                sessionRepository: local,
                rawLogRepository: local,
                transferRepository: transferRepo
            ),
            sessionCachePort: cachePort
        )
        model.send(.accountIdentifierChanged("account-a"))
        model.send(.sessionSelected(session))
        model.send(.downloadConfirmed)
        for _ in 0..<2_000 where !transferRepo.isWaitingDownload {
            await Task.yield()
        }
        transferRepo.resumeDownload(with: .success(transfer))
        await model.waitUntilIdle()

        XCTAssertEqual(model.state.phase, .loaded)
        XCTAssertTrue(cachePort.loadCalls.isEmpty)
        XCTAssertEqual(cachePort.saveCalls.count, 1)
    }

    // MARK: - Persistent Cache Helpers

    /// 単一セッションキャッシュ検証用の `SessionLogAnalysisModel` を生成します。
    ///
    /// 責務: 共通のデコード・車両・採用元設定・走行環境・永続キャッシュ依存を束ねてモデルを組み立てます。
    func makePersistentModel(
        rawRepo: ScriptedSessionLogRawRepository,
        definitions: [OBDPIDDefinition]? = nil,
        defRepo: (any OBDPIDDefinitionRepository)? = nil,
        cachePort: SingleSessionPersistentCacheFake,
        narrativePort: (any SessionAnalysisNarrativePort)? = nil,
        vehicleRepository: (any VehicleRepository)? = nil,
        metricPreferenceRepository: (any VehiclePIDMetricPreferenceRepository)? = nil,
        environmentPort: (any SessionEnvironmentWeatherPort)? = nil,
        rawLogRestored: @escaping @MainActor () -> Void = {}
    ) -> SessionLogAnalysisModel {
        let resolvedDefRepo = defRepo ?? StaticSessionLogDefinitionRepository(definitionsList: definitions ?? makeCacheDefinitions())
        return SessionLogAnalysisModel(
            state: .init(),
            decodeTimeline: DecodeSessionLogTimelineUseCase(rawLogRepository: rawRepo, definitionRepository: resolvedDefRepo),
            rawLogRestored: rawLogRestored,
            narrativePort: narrativePort,
            vehicleRepository: vehicleRepository,
            metricPreferenceRepository: metricPreferenceRepository,
            environmentPort: environmentPort,
            sessionCachePort: cachePort
        )
    }

    /// `componentInsights` および `relationships` が非空となる複数点 Raw ログを生成します。
    ///
    /// 責務: 回転数・車速（相関ペア）と冷却水温（部品インサイト）の複数サンプルを構築します。
    func makeRichCacheEntries(base: Date) -> [ConnectionSessionRawLogEntry] {
        [
            makeCacheTimelineEntry(seq: 1, base: base, pid: 0x0C, payload: [0x1A, 0xF8]),
            makeCacheTimelineEntry(seq: 2, base: base, pid: 0x0D, payload: [0x50]),
            makeCacheTimelineEntry(seq: 3, base: base, pid: 0x05, payload: [0x82]),
            makeCacheTimelineEntry(seq: 4, base: base, pid: 0x0C, payload: [0x1F, 0x40]),
            makeCacheTimelineEntry(seq: 5, base: base, pid: 0x0D, payload: [0x5A]),
            makeCacheTimelineEntry(seq: 6, base: base, pid: 0x05, payload: [0x84])
        ]
    }

    func makeEndedSession(
        base: Date,
        localState: ConnectionSessionLocalRawState,
        vehicle: VehicleProfile? = nil
    ) -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: "account-a",
            startedAt: base,
            vehicle: vehicle.map { ConnectionSessionVehicle(profile: $0) }
        )
        session.endedAt = base.addingTimeInterval(30)
        session.endReason = .userDisconnected
        session.startingOdometerKilometers = 100.0
        session.endingOdometerKilometers = 110.5
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 2, byteCount: 256, localState: localState,
            cloudState: .uploaded, manifestDigest: localState == .removed ? "manifest" : "m1", macImportReceipt: nil
        )
        return session
    }

    func makeCacheTimelineEntry(seq: Int64, base: Date, pid: UInt8, payload: [UInt8]) -> ConnectionSessionRawLogEntry {
        ConnectionSessionRawLogEntry(
            sequence: seq,
            observedAt: base.addingTimeInterval(Double(seq)),
            batchElapsedNanoseconds: UInt64(seq * 1_000),
            service: 0x01,
            pid: UInt16(pid),
            payload: payload
        )
    }

    func makeCacheDefinitions() -> [OBDPIDDefinition] {
        [
            OBDPIDDefinition(
                service: 0x01, pid: 0x0C, nameKey: "pid.rpm",
                requiredByteCount: 2, formula: "((A*256)+B)/4", unit: "rpm",
                minimumValue: 0, maximumValue: 16_383.75, sourceURI: "test://rpm", revision: 1
            ),
            OBDPIDDefinition(
                service: 0x01, pid: 0x0D, nameKey: "pid.speed",
                requiredByteCount: 1, formula: "A", unit: "km/h",
                minimumValue: 0, maximumValue: 255, sourceURI: "test://speed", revision: 1
            ),
            OBDPIDDefinition(
                service: 0x01, pid: 0x05,
                canonicalMetricKey: CanonicalMetricKey.engineCoolantTemperature.rawValue,
                nameKey: "pid.coolant", requiredByteCount: 1, formula: "A-40", unit: "°C",
                minimumValue: -40, maximumValue: 215, sourceURI: "test://coolant", revision: 1
            )
        ]
    }
}

private final class ScriptedDefinitionRepository: OBDPIDDefinitionRepository, @unchecked Sendable {
    private let definitionsList: [OBDPIDDefinition]
    var failOnCalls: Set<Int> = []
    private var callCount = 0

    init(definitionsList: [OBDPIDDefinition]) { self.definitionsList = definitionsList }

    func definitions() throws -> [OBDPIDDefinition] {
        callCount += 1
        if failOnCalls.contains(callCount) {
            throw ConnectionSessionRepositoryError.unavailable
        }
        return definitionsList
    }

    func upsert(_ definition: OBDPIDDefinition) throws {}
    func definition(service: UInt8, pid: UInt16, header: UInt16?) throws -> OBDPIDDefinition? { nil }
}

private final class PersistentCacheNarrativeFake: SessionAnalysisNarrativePort {
    let narrative = SessionAnalysisNarrative(
        headline: "キャッシュ要約",
        summary: "永続キャッシュ復元後に要約を生成しました。",
        drivingBehaviorNote: "通常走行",
        attentionViewpoints: [],
        jumpSuggestions: [],
        generatedAt: Date(timeIntervalSince1970: 1_720_000_500)
    )

    func generateSessionNarrative(from input: SessionAnalysisNarrativeInput) async -> SessionAnalysisNarrativeResult {
        .available(narrative)
    }

    func generateVehicleNarrative(from input: VehicleConditionNarrativeInput) async -> SessionAnalysisNarrativeResult {
        .unavailable(.unsupportedHardware)
    }
}
