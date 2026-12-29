import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `LoadAnalysisWorkspaceDataUseCase` の SQLite 永続キャッシュ復元・更新保存・失敗非阻害・3 日退避後再利用を検証します。
extension LoadAnalysisWorkspaceDataUseCaseTests {
    /// 永続キャッシュからの復元時に Raw ログ再デコードを行わず、更新分のみ保存することを検証します。
    ///
    /// 責務: メモリ空状態での永続復元、再実行時の不要 upsert 抑止、進行中/新規セッションの差分保存を確認します。
    func testPersistentCacheRestoresWithoutRawDecodeAndPersistsOnlyUpdatedAvailableSessions() async throws {
        let env = try makePersistentCacheEnvironment()
        let ongoing = makeCacheSession(vehicle: env.vehicle, offset: 50, ended: false, localState: .available)
        try env.sessionRepo.save(ongoing)

        let first = try await env.useCase.execute(vehicleID: env.vehicle.id, accountIdentifier: env.account)
        XCTAssertEqual(Set(env.fetchedSessionIDs), [env.availableID])
        XCTAssertEqual(env.cachePort.upsertCalls.count, 1)
        XCTAssertEqual(env.cachePort.upsertCalls.first?.sessions.map(\.sessionID), [env.availableID])
        XCTAssertEqual(env.cachePort.upsertCalls.first?.accountIdentifier, env.account)
        XCTAssertEqual(env.cachePort.upsertCalls.first?.schemaVersion, AnalysisCacheReusePolicy.currentSchemaVersion)
        XCTAssertEqual(first.snapshot.analyzedSessionCount, 1)

        env.fetchedSessionIDs.removeAll()
        env.cachePort.upsertCalls.removeAll()

        let restored = try await env.useCase.execute(vehicleID: env.vehicle.id, accountIdentifier: env.account)
        XCTAssertTrue(env.fetchedSessionIDs.isEmpty)
        XCTAssertTrue(env.cachePort.upsertCalls.isEmpty)
        XCTAssertEqual(restored.snapshot.analyzedSessionCount, 1)
        XCTAssertEqual(restored.snapshot.hubSummary.totalDistanceKilometers, first.snapshot.hubSummary.totalDistanceKilometers, accuracy: 0.01)

        let secondEnded = makeCacheSession(vehicle: env.vehicle, offset: 200, ended: true, localState: .available)
        try env.sessionRepo.save(secondEnded)
        env.rawRepo.entriesBySession[secondEnded.id] = [makeCacheEntry(seq: 1, offset: 205, pid: 0x0C, payload: [0x17, 0x70])]

        let withSecond = try await env.useCase.execute(vehicleID: env.vehicle.id, accountIdentifier: env.account)
        XCTAssertEqual(Set(env.fetchedSessionIDs), [secondEnded.id])
        XCTAssertEqual(env.cachePort.upsertCalls.count, 1)
        XCTAssertEqual(env.cachePort.upsertCalls.first?.sessions.map(\.sessionID), [secondEnded.id])
        XCTAssertEqual(withSecond.snapshot.analyzedSessionCount, 2)
    }

    /// 3 日退避（`.removed`）後も永続キャッシュ再利用により `analyzedSessions` へ反映され、未 DL 見積りから除外されることを検証します。
    ///
    /// 責務: `.available` → `.removed` 遷移後に再デコードなしで解析件数を維持し、未保持 `.removed` のみ見積りに含めることを確認します。
    func testPersistentCacheReusesEvictedSessionInAnalyzedSessionsAndExcludesFromPendingEstimate() async throws {
        let env = try makePersistentCacheEnvironment()
        _ = try await env.useCase.execute(vehicleID: env.vehicle.id, accountIdentifier: env.account)
        env.fetchedSessionIDs.removeAll()
        env.cachePort.upsertCalls.removeAll()

        var evicted = try XCTUnwrap(env.sessionRepo.sessions(for: env.account).first { $0.id == env.availableID })
        evicted.rawLogSummary.localState = .removed
        evicted.rawLogSummary.byteCount = 8_192
        try env.sessionRepo.save(evicted)

        let uncachedRemoved = makeCacheSession(vehicle: env.vehicle, offset: 300, ended: true, localState: .removed, byteCount: 2_048)
        try env.sessionRepo.save(uncachedRemoved)

        let output = try await env.useCase.execute(vehicleID: env.vehicle.id, accountIdentifier: env.account)
        XCTAssertTrue(env.fetchedSessionIDs.isEmpty)
        XCTAssertTrue(env.cachePort.upsertCalls.isEmpty)
        XCTAssertEqual(output.cachedSessions[env.availableID]?.isPrecomputedCacheReused, true)
        XCTAssertEqual(output.cachedSessions[env.availableID]?.hasAnalyzableData, true)
        XCTAssertEqual(output.snapshot.analyzedSessionCount, 1)
        XCTAssertEqual(output.snapshot.pendingDownloadEstimate.totalCount, 1)
        XCTAssertEqual(output.snapshot.pendingDownloadEstimate.targetSessionIDs, [uncachedRemoved.id])
        XCTAssertEqual(output.snapshot.pendingDownloadEstimate.totalEstimatedBytes, 2_048)
    }

    /// 永続キャッシュの保存失敗・読込失敗・破損ペイロード混入時に解析処理が停止せず通常デコードへフォールバックすることを検証します。
    ///
    /// 責務: 派生キャッシュのエラー非阻害性、不整合ペイロード除外、`CancellationError` 再送出を確認します。
    func testPersistentCacheFailuresAndCorruptedPayloadsFallbackSafelyWhileRethrowingCancellation() async throws {
        enum CacheStubError: Error { case ioFailed }

        let env = try makePersistentCacheEnvironment()
        env.cachePort.upsertError = CacheStubError.ioFailed
        let outputAfterSaveError = try await env.useCase.execute(vehicleID: env.vehicle.id, accountIdentifier: env.account)
        XCTAssertEqual(outputAfterSaveError.snapshot.analyzedSessionCount, 1)

        env.cachePort.upsertError = nil
        env.cachePort.loadError = CacheStubError.ioFailed
        env.fetchedSessionIDs.removeAll()
        let outputAfterLoadError = try await env.useCase.execute(vehicleID: env.vehicle.id, accountIdentifier: env.account)
        XCTAssertEqual(Set(env.fetchedSessionIDs), [env.availableID])
        XCTAssertEqual(outputAfterLoadError.snapshot.analyzedSessionCount, 1)

        env.cachePort.loadError = nil
        env.cachePort.setPayload(
            payload: AnalysisWorkspaceCachePayload(
                sessionID: env.availableID,
                fingerprintJSON: "{corrupt",
                payloadData: Data("bad".utf8)
            ),
            accountIdentifier: env.account,
            schemaVersion: AnalysisCacheReusePolicy.currentSchemaVersion
        )
        env.fetchedSessionIDs.removeAll()
        let outputAfterCorrupt = try await env.useCase.execute(vehicleID: env.vehicle.id, accountIdentifier: env.account)
        XCTAssertEqual(Set(env.fetchedSessionIDs), [env.availableID])
        XCTAssertEqual(outputAfterCorrupt.snapshot.analyzedSessionCount, 1)

        let wrongIDPayload = AnalysisWorkspaceCachePayload(
            sessionID: ConnectionSessionID(),
            fingerprintJSON: "{}",
            payloadData: Data("{}".utf8)
        )
        env.cachePort.setPayload(
            for: env.availableID,
            payload: wrongIDPayload,
            accountIdentifier: env.account,
            schemaVersion: AnalysisCacheReusePolicy.currentSchemaVersion
        )
        env.fetchedSessionIDs.removeAll()
        let outputAfterWrongID = try await env.useCase.execute(vehicleID: env.vehicle.id, accountIdentifier: env.account)
        XCTAssertEqual(Set(env.fetchedSessionIDs), [env.availableID])
        XCTAssertEqual(outputAfterWrongID.snapshot.analyzedSessionCount, 1)

        env.cachePort.loadError = CancellationError()
        do {
            _ = try await env.useCase.execute(vehicleID: env.vehicle.id, accountIdentifier: env.account)
            XCTFail("CancellationError は再送出すべきです")
        } catch is CancellationError {}
    }

    /// 永続キャッシュ側の指紋不一致・未終了・`.empty` ペイロードが除外され、`upsert` キャンセルが伝播することを検証します。
    ///
    /// 責務: `decodeValidatedCachedSession` の整合性検証ガードと `persistUpdatedWorkspaceSessions` のキャンセル伝播を確認します。
    func testPersistentCacheRejectsInconsistentDecodedPayloadsAndPropagatesUpsertCancellation() async throws {
        let env = try makePersistentCacheEnvironment()
        let first = try await env.useCase.execute(vehicleID: env.vehicle.id, accountIdentifier: env.account)
        let cached = try XCTUnwrap(first.cachedSessions[env.availableID])

        var emptyFP = cached.fingerprint
        emptyFP = AnalysisSessionFingerprint(
            session: makeCacheSession(vehicle: env.vehicle, offset: 100, ended: true, localState: .empty),
            snapshot: nil, elevationSampleCount: 0,
            definitionDigest: cached.fingerprint.definitionDigest,
            metricPreferencesDigest: cached.fingerprint.metricPreferencesDigest
        )
        let mismatchedData = try AnalysisSessionCacheCodec.encodeJSON(cached)
        let emptyFPJSON = try String(data: AnalysisSessionCacheCodec.encodeJSON(emptyFP), encoding: .utf8)!
        env.cachePort.setPayload(
            payload: AnalysisWorkspaceCachePayload(
                sessionID: env.availableID,
                fingerprintJSON: emptyFPJSON,
                payloadData: mismatchedData
            ),
            accountIdentifier: env.account,
            schemaVersion: AnalysisCacheReusePolicy.currentSchemaVersion
        )
        env.fetchedSessionIDs.removeAll()
        let rebuilt = try await env.useCase.execute(vehicleID: env.vehicle.id, accountIdentifier: env.account)
        XCTAssertEqual(Set(env.fetchedSessionIDs), [env.availableID])
        XCTAssertEqual(rebuilt.snapshot.analyzedSessionCount, 1)

        env.cachePort.clearPayloads()
        env.cachePort.upsertError = CancellationError()
        do {
            _ = try await env.useCase.execute(vehicleID: env.vehicle.id, accountIdentifier: env.account)
            XCTFail("upsert 時の CancellationError は再送出すべきです")
        } catch is CancellationError {}
    }

    // MARK: - Persistent Cache Test Helpers

    final class PersistentCacheEnvironment {
        let account = "workspace-persistent-cache-account"
        let vehicle: VehicleProfile
        let availableID: ConnectionSessionID
        let sessionRepo: MutableConnectionSessionRepositoryFake
        let rawRepo: ScriptedSessionLogRawRepository
        let cachePort: WorkspacePersistentCacheFake
        let useCase: LoadAnalysisWorkspaceDataUseCase
        var fetchedSessionIDs: [ConnectionSessionID] = []

        init(
            vehicle: VehicleProfile,
            availableID: ConnectionSessionID,
            sessionRepo: MutableConnectionSessionRepositoryFake,
            rawRepo: ScriptedSessionLogRawRepository,
            cachePort: WorkspacePersistentCacheFake,
            useCase: LoadAnalysisWorkspaceDataUseCase
        ) {
            self.vehicle = vehicle
            self.availableID = availableID
            self.sessionRepo = sessionRepo
            self.rawRepo = rawRepo
            self.cachePort = cachePort
            self.useCase = useCase
        }
    }

    func makePersistentCacheEnvironment() throws -> PersistentCacheEnvironment {
        let base = Date(timeIntervalSince1970: 1_710_000_000)
        let vehicle = VehicleProfile(vin: "JF1ZD8PCACHE00001", name: "BRZ Cache")
        let vehicleRepo = AnalysisWorkspaceVehicleRepositoryFake()
        let account = "workspace-persistent-cache-account"
        vehicleRepo.vehiclesByAccount[account] = [vehicle]

        let available = makeCacheSession(vehicle: vehicle, offset: 100, ended: true, localState: .available, baseDate: base)
        let sessionRepo = MutableConnectionSessionRepositoryFake()
        try sessionRepo.save(available)

        let rawRepo = ScriptedSessionLogRawRepository()
        rawRepo.entriesBySession[available.id] = [
            makeCacheEntry(seq: 1, offset: 101, pid: 0x0C, payload: [0x17, 0x70], baseDate: base),
            makeCacheEntry(seq: 2, offset: 102, pid: 0x0D, payload: [0x3C], baseDate: base)
        ]

        let cachePort = WorkspacePersistentCacheFake()
        let definitions = [
            OBDPIDDefinition(
                service: 0x01, pid: 0x0C, nameKey: "obd.pid.01.0C.name",
                requiredByteCount: 2, formula: "((A*256)+B)/4", unit: "rpm",
                minimumValue: 0, maximumValue: 16_383.75, sourceURI: "t://rpm", revision: 1
            ),
            OBDPIDDefinition(
                service: 0x01, pid: 0x0D, nameKey: "obd.pid.01.0D.name",
                requiredByteCount: 1, formula: "A", unit: "km/h",
                minimumValue: 0, maximumValue: 255, sourceURI: "t://spd", revision: 1
            )
        ]
        let useCase = LoadAnalysisWorkspaceDataUseCase(
            vehicleRepository: vehicleRepo,
            sessionRepository: sessionRepo,
            rawLogRepository: rawRepo,
            definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: definitions),
            capabilityRepository: AnalysisCapabilityRepositoryFake(),
            environmentRepository: AnalysisEnvironmentRepositoryFake(),
            locationRepository: AnalysisLocationRepositoryFake(),
            maintenanceReadPort: AnalysisMaintenanceReadPortFake(),
            roadRegulationPort: AnalysisRoadRegulationSummaryPortFake(),
            sessionCachePort: cachePort,
            now: { base.addingTimeInterval(500) }
        )
        let env = PersistentCacheEnvironment(
            vehicle: vehicle,
            availableID: available.id,
            sessionRepo: sessionRepo,
            rawRepo: rawRepo,
            cachePort: cachePort,
            useCase: useCase
        )
        rawRepo.onEntriesFetch = { [weak env] id, _ in env?.fetchedSessionIDs.append(id) }
        return env
    }

    func makeCacheSession(
        vehicle: VehicleProfile,
        offset: TimeInterval,
        ended: Bool,
        localState: ConnectionSessionLocalRawState,
        byteCount: Int64 = 512,
        baseDate: Date = Date(timeIntervalSince1970: 1_710_000_000)
    ) -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: "workspace-persistent-cache-account",
            startedAt: baseDate.addingTimeInterval(offset),
            vehicle: ConnectionSessionVehicle(profile: vehicle)
        )
        if ended {
            session.endedAt = baseDate.addingTimeInterval(offset + 30)
            session.endReason = .userDisconnected
        }
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: localState == .empty ? 0 : 2,
            byteCount: byteCount,
            localState: localState,
            cloudState: .uploaded,
            manifestDigest: nil,
            macImportReceipt: nil
        )
        return session
    }

    func makeCacheEntry(
        seq: Int64,
        offset: TimeInterval,
        pid: UInt8,
        payload: [UInt8],
        baseDate: Date = Date(timeIntervalSince1970: 1_710_000_000)
    ) -> ConnectionSessionRawLogEntry {
        ConnectionSessionRawLogEntry(
            sequence: seq,
            observedAt: baseDate.addingTimeInterval(offset),
            batchElapsedNanoseconds: UInt64(seq * 100_000),
            service: 0x01,
            pid: UInt16(pid),
            payload: payload
        )
    }
}

/// 全体解析ハブ永続キャッシュテスト用のスレッドセーフな `AnalysisSessionCachePort` Fake です。
final class WorkspacePersistentCacheFake: AnalysisSessionCachePort, @unchecked Sendable {
    /// Fake 内部で保持するアカウント・版付きのワークスペースキャッシュエントリです。
    struct StoredWorkspaceEntry: Equatable, Sendable {
        var accountIdentifier: String
        var schemaVersion: Int
        var payload: AnalysisWorkspaceCachePayload
    }

    /// `loadWorkspaceSessions` の呼び出し記録です。
    struct LoadCall: Equatable, Sendable {
        let sessionIDs: [ConnectionSessionID]
        let accountIdentifier: String
        let schemaVersion: Int
    }

    /// `upsertWorkspaceSessions` の呼び出し記録です。
    struct UpsertCall: Equatable, Sendable {
        let sessions: [AnalysisWorkspaceCachePayload]
        let accountIdentifier: String
        let schemaVersion: Int
    }

    private let lock = NSLock()
    private var entriesBySession: [ConnectionSessionID: StoredWorkspaceEntry] = [:]
    var loadCalls: [LoadCall] = []
    var upsertCalls: [UpsertCall] = []
    var loadError: Error?
    var upsertError: Error?

    func setPayload(
        for keySessionID: ConnectionSessionID? = nil,
        payload: AnalysisWorkspaceCachePayload,
        accountIdentifier: String,
        schemaVersion: Int
    ) {
        lock.withLock {
            entriesBySession[keySessionID ?? payload.sessionID] = StoredWorkspaceEntry(
                accountIdentifier: accountIdentifier,
                schemaVersion: schemaVersion,
                payload: payload
            )
        }
    }

    func clearPayloads() {
        lock.withLock { entriesBySession.removeAll() }
    }

    func loadWorkspaceSessions(
        for sessionIDs: [ConnectionSessionID],
        accountIdentifier: String,
        schemaVersion: Int
    ) async throws -> [ConnectionSessionID: AnalysisWorkspaceCachePayload] {
        try lock.withLock {
            loadCalls.append(LoadCall(sessionIDs: sessionIDs, accountIdentifier: accountIdentifier, schemaVersion: schemaVersion))
            if let loadError { throw loadError }
            return sessionIDs.reduce(into: [:]) { result, id in
                guard let entry = entriesBySession[id],
                      entry.accountIdentifier == accountIdentifier,
                      entry.schemaVersion == schemaVersion else {
                    return
                }
                result[id] = entry.payload
            }
        }
    }

    func upsertWorkspaceSessions(
        _ sessions: [AnalysisWorkspaceCachePayload],
        accountIdentifier: String,
        schemaVersion: Int
    ) async throws {
        try lock.withLock {
            if let upsertError { throw upsertError }
            upsertCalls.append(UpsertCall(sessions: sessions, accountIdentifier: accountIdentifier, schemaVersion: schemaVersion))
            for item in sessions {
                entriesBySession[item.sessionID] = StoredWorkspaceEntry(
                    accountIdentifier: accountIdentifier,
                    schemaVersion: schemaVersion,
                    payload: item
                )
            }
        }
    }

    func loadSingleSessionAnalysis(
        sessionID: ConnectionSessionID, accountIdentifier: String,
        schemaVersion: Int, expectedCacheKeyDigest: String
    ) async throws -> Data? { nil }

    func saveSingleSessionAnalysis(
        _ payloadData: Data, sessionID: ConnectionSessionID,
        accountIdentifier: String, schemaVersion: Int, cacheKeyDigest: String
    ) async throws {}

    func deleteCaches(for sessionIDs: [ConnectionSessionID], accountIdentifier: String) async throws {}
    func deleteAllCaches(for accountIdentifier: String) async throws {}
}
