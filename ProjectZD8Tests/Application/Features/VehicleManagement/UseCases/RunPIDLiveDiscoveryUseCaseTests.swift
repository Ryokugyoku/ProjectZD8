import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `RunPIDLiveDiscoveryUseCase` の選択制約・世代管理・32サンプルリングバッファ・停止時永続化を検証します。
@MainActor
final class RunPIDLiveDiscoveryUseCaseTests: XCTestCase {
    private final class SamplingPortStub: PIDDiscoverySamplingPort, @unchecked Sendable {
        var sampleHandler: @Sendable (PIDDiscoverySamplingPlan, OBDConnectionEndpoint) async throws -> [PIDDiscoverySamplingObservation] = { plan, _ in
            plan.targets.map { PIDDiscoverySamplingObservation(target: $0, outcome: .responded([0x01])) }
        }
        private let lock = NSLock()
        private var _sampleCallCount = 0
        private var _endSessionCallCount = 0

        var sampleCallCount: Int { lock.withLock { _sampleCallCount } }
        var endSessionCallCount: Int { lock.withLock { _endSessionCallCount } }

        func sample(
            _ plan: PIDDiscoverySamplingPlan,
            using endpoint: OBDConnectionEndpoint
        ) async throws -> [PIDDiscoverySamplingObservation] {
            lock.withLock { _sampleCallCount += 1 }
            return try await sampleHandler(plan, endpoint)
        }

        func endSession() async {
            lock.withLock { _endSessionCallCount += 1 }
        }
    }

    private final class SnapshotRepoSpy: PIDDiscoverySnapshotRepository, @unchecked Sendable {
        var storedByKey: [String: [PIDDiscoveryCandidate]] = [:]
        var errorToThrow: (any Error)?
        private(set) var saveCallCount = 0
        private(set) var replaceCallCount = 0
        private(set) var lastSavedCandidates: [PIDDiscoveryCandidate] = []
        private(set) var lastReplacedCandidates: [PIDDiscoveryCandidate] = []

        func candidates(for accountIdentifier: String, vehicleID: VehicleID) throws -> [PIDDiscoveryCandidate] {
            if let errorToThrow { throw errorToThrow }
            return storedByKey["\(accountIdentifier)|\(vehicleID.rawValue.uuidString)"] ?? []
        }

        func saveSnapshot(_ candidates: [PIDDiscoveryCandidate], for accountIdentifier: String, vehicleID: VehicleID) throws {
            saveCallCount += 1
            lastSavedCandidates = candidates
            if let errorToThrow { throw errorToThrow }
            storedByKey["\(accountIdentifier)|\(vehicleID.rawValue.uuidString)"] = candidates
        }

        func replaceSnapshot(_ candidates: [PIDDiscoveryCandidate], for accountIdentifier: String, vehicleID: VehicleID) throws {
            replaceCallCount += 1
            lastReplacedCandidates = candidates
            if let errorToThrow { throw errorToThrow }
            storedByKey["\(accountIdentifier)|\(vehicleID.rawValue.uuidString)"] = candidates
        }

        func deleteAll(forVehicleID vehicleID: VehicleID, accountIdentifier: String) throws {}
        func deleteAll(for accountIdentifier: String) throws {}
    }

    private let endpoint = OBDConnectionEndpoint(
        transport: .bluetoothLowEnergy,
        systemIdentifier: "adapter-1",
        displayName: "OBDLink CX"
    )
    private let vehicleID = VehicleID(rawValue: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!)

    /// 選択上限（16件許可・17件超過拒否）と読取専用安全性・ヘッダー整合性を検証します。
    ///
    /// 責務: `validateSamplingPlan` が 16/17 境界および不正Service・PID・ヘッダー・重複を正確に検証することを確認します。
    func testValidateSamplingPlanEnforcesSelectionLimit16AndSafetyRules() throws {
        let useCase = makeUseCase().useCase
        let sixteenTargets = (0..<16).reversed().map { offset in
            makeTarget(service: 0x22, pid: UInt16(0x1000 + offset), header: 0x7E0, responseHeader: 0x7E8)
        }
        let plan = try useCase.validateSamplingPlan(from: sixteenTargets)
        XCTAssertEqual(plan.targets.count, 16)
        XCTAssertEqual(plan.targets.map(\.pid), (0..<16).map { UInt16(0x1000 + $0) })

        let seventeenTargets = sixteenTargets + [makeTarget(service: 0x22, pid: 0x1010, header: 0x7E0, responseHeader: 0x7E8)]
        XCTAssertThrowsError(try useCase.validateSamplingPlan(from: seventeenTargets)) { error in
            XCTAssertEqual(error as? PIDDiscoverySamplingPlanError, .selectionLimitExceeded(count: 17, maxAllowed: 16))
        }

        let invalidCases: [([PIDDiscoverySamplingTarget], PIDDiscoverySamplingPlanError)] = [
            ([], .emptySelection),
            ([makeTarget(service: 0x22, pid: 0x1001, header: 0x7E0), makeTarget(service: 0x22, pid: 0x1001, header: 0x7E0)],
             .duplicateTarget(OBDPIDRequest(service: 0x22, pid: 0x1001, header: 0x7E0))),
            ([makeTarget(service: 0x2E, pid: 0x01, header: 0x7E0)], .unsupportedService(0x2E)),
            ([makeTarget(service: 0x21, pid: 0x0100, header: 0x7E0)], .invalidPIDRange(service: 0x21, pid: 0x0100)),
            ([makeTarget(service: 0x01, pid: 0x05, header: 0x7DF)],
             .invalidHeaderCombination(service: 0x01, header: 0x7DF, responseHeader: nil)),
            ([makeTarget(service: 0x22, pid: 0x1001, header: nil)],
             .invalidHeaderCombination(service: 0x22, header: nil, responseHeader: nil)),
            ([makeTarget(service: 0x22, pid: 0x1001, header: 0x800)], .invalidHeader(0x800)),
            ([makeTarget(service: 0x22, pid: 0x1001, header: 0x7E0, responseHeader: 0x800)], .invalidResponseHeader(0x800))
        ]
        for (targets, expectedError) in invalidCases {
            XCTAssertThrowsError(try useCase.validateSamplingPlan(from: targets)) { error in
                XCTAssertEqual(error as? PIDDiscoverySamplingPlanError, expectedError)
            }
        }
    }

    /// 世代不一致時および非同期通信中の世代切替時に旧結果を破棄し、DB保存を行わないことを検証します。
    ///
    /// 責務: `sampleOnce` が世代番号の一致時のみリングバッファを更新し、旧世代結果は破棄して永続化しないことを確認します。
    func testSampleOnceDiscardsStaleResultOnGenerationChangeAndDoesNotPersist() async throws {
        let (useCase, port, repo) = makeUseCase()
        let target = makeTarget(service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8)

        let mismatched = try await useCase.sampleOnce(targets: [target], using: endpoint, expectedGeneration: 99)
        XCTAssertTrue(mismatched.wasDiscardedAsStale)
        XCTAssertEqual(port.sampleCallCount, 0)
        XCTAssertTrue(useCase.candidates().isEmpty)

        let gate = AsyncStream<Void>.makeStream()
        let resumeBox = AsyncStream<[PIDDiscoverySamplingObservation]>.makeStream()
        port.sampleHandler = { _, _ in
            gate.continuation.yield()
            for await observations in resumeBox.stream {
                return observations
            }
            return []
        }

        let inFlight = Task { @MainActor in
            try await useCase.sampleOnce(targets: [target], using: endpoint)
        }
        var gateIterator = gate.stream.makeAsyncIterator()
        _ = await gateIterator.next()

        // 通信中に停止し世代を進める
        await useCase.stopWithoutPersisting()
        let staleGeneration = useCase.generation
        resumeBox.continuation.yield([PIDDiscoverySamplingObservation(target: target, outcome: .responded([0xAA, 0xBB]))])
        resumeBox.continuation.finish()

        let result = try await inFlight.value
        XCTAssertTrue(result.wasDiscardedAsStale)
        XCTAssertEqual(result.generation, staleGeneration)
        XCTAssertTrue(result.observations.isEmpty)
        XCTAssertTrue(useCase.candidates().isEmpty)
        XCTAssertEqual(repo.saveCallCount, 0)
    }

    /// リングバッファの 32 サンプル上限と変化数・ユニーク値数集計・固定値フィルタを検証します。
    ///
    /// 責務: 32件超の入力で最古サンプルが破棄されることと、非正応答がバッファに混入しないことを確認します。
    func testRingBufferCapsAt32SamplesAndComputesDistinctAndChangeCounts() async throws {
        var tick = Date(timeIntervalSince1970: 1_000)
        let (useCase, port, repo) = makeUseCase(now: {
            defer { tick = tick.addingTimeInterval(1) }
            return tick
        })
        let dynamicTarget = makeTarget(service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8)
        let staticTarget = makeTarget(service: 0x01, pid: 0x05)
        let targets = [dynamicTarget, staticTarget]

        // 先頭3サンプル（ユニーク値 0x01, 0x02, 0x03）は 35 件投入で押し出される
        for step in 0..<35 {
            let dynamicByte: UInt8
            if step < 3 {
                dynamicByte = UInt8(step + 1)
            } else {
                dynamicByte = (step % 2 == 0) ? 0x10 : 0x11
            }
            port.sampleHandler = { _, _ in
                [
                    PIDDiscoverySamplingObservation(target: dynamicTarget, outcome: .responded([dynamicByte])),
                    PIDDiscoverySamplingObservation(target: staticTarget, outcome: .responded([0x50]))
                ]
            }
            let round = try await useCase.sampleOnce(targets: targets, using: endpoint)
            XCTAssertFalse(round.wasDiscardedAsStale)
        }

        // 非正応答は無視されサンプル数を増やさない
        port.sampleHandler = { _, _ in
            [
                PIDDiscoverySamplingObservation(target: dynamicTarget, outcome: .noData),
                PIDDiscoverySamplingObservation(target: staticTarget, outcome: .negativeResponse(.requestOutOfRange))
            ]
        }
        _ = try await useCase.sampleOnce(targets: targets, using: endpoint, expectedGeneration: useCase.generation)

        let all = useCase.candidates(includeUnchanged: true)
        XCTAssertEqual(all.count, 2)
        let dynamic = try XCTUnwrap(all.first(where: { $0.pid == 0x1029 }))
        XCTAssertEqual(dynamic.sampleCount, RunPIDLiveDiscoveryUseCase.ringBufferCapacity)
        XCTAssertEqual(dynamic.distinctValueCount, 2)
        XCTAssertEqual(dynamic.changeCount, 31)
        XCTAssertEqual(dynamic.latestHexPayload, [0x10])
        XCTAssertTrue(dynamic.isSelectedForSampling)

        let changedOnly = useCase.candidates(includeUnchanged: false)
        XCTAssertEqual(changedOnly.map(\.pid), [0x1029])
        XCTAssertEqual(repo.saveCallCount, 0)
    }

    /// 連続ループ実行中は保存せず、停止時（`stopAndPersist`）のみ 1 回永続化することを検証します。
    ///
    /// 責務: `start` の複数周回・再開始ドレイン・空アカウント拒否・`stopWithoutPersisting` 非保存を確認します。
    func testStartLoopUpdatesWithoutPersistingAndStopPersistsOnlyOnExplicitStop() async throws {
        let (useCase, port, repo) = makeUseCase()
        let target = makeTarget(service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8)

        XCTAssertThrowsError(try useCase.start(
            targets: [target], using: endpoint, accountIdentifier: "  ", vehicleID: vehicleID
        )) { error in
            XCTAssertEqual(error as? RunPIDLiveDiscoveryUseCase.Error, .emptyAccountIdentifier)
        }

        let updateStream = AsyncStream<[PIDDiscoveryCandidate]>.makeStream()
        port.sampleHandler = { _, _ in
            [PIDDiscoverySamplingObservation(target: target, outcome: .responded([0x2A]))]
        }

        let gen1 = try useCase.start(
            targets: [target],
            using: endpoint,
            accountIdentifier: "acc-1",
            vehicleID: vehicleID,
            onUpdate: { updateStream.continuation.yield($0) }
        )
        XCTAssertTrue(useCase.isRunning)

        var iterator = updateStream.stream.makeAsyncIterator()
        let firstUpdate = await iterator.next()
        XCTAssertEqual(firstUpdate?.first?.latestHexPayload, [0x2A])
        XCTAssertEqual(repo.saveCallCount, 0)

        let gen2 = try useCase.start(
            targets: [target],
            using: endpoint,
            accountIdentifier: "acc-1",
            vehicleID: vehicleID,
            onUpdate: { updateStream.continuation.yield($0) }
        )
        XCTAssertGreaterThan(gen2, gen1)
        _ = await iterator.next()
        XCTAssertEqual(repo.saveCallCount, 0)

        let persisted = try await useCase.stopAndPersist(accountIdentifier: "acc-1", vehicleID: vehicleID)
        XCTAssertFalse(useCase.isRunning)
        XCTAssertEqual(repo.saveCallCount, 1)
        XCTAssertEqual(persisted.count, 1)
        XCTAssertGreaterThanOrEqual(port.endSessionCallCount, 1)

        // stopWithoutPersisting は保存回数を増やさない
        _ = try useCase.start(targets: [target], using: endpoint, accountIdentifier: "acc-1", vehicleID: vehicleID)
        await useCase.stopWithoutPersisting()
        XCTAssertFalse(useCase.isRunning)
        XCTAssertEqual(repo.saveCallCount, 1)
    }

    /// 連続ループの観測終端および送出エラーが適切な `StopReason` へ正規化されることを検証します。
    ///
    /// 責務: `.timedOut` / `.transportFailure` / `.cancelled` / `.adapterRejected` / `.failed` 終了理由の通知を確認します。
    func testLoopStopReasonsMapOutcomesAndThrownErrors() async throws {
        let target = makeTarget(service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8)
        let outcomeCases: [(OBDPIDSpecificTransportOutcome, RunPIDLiveDiscoveryUseCase.StopReason)] = [
            (.timedOut, .timedOut),
            (.transportFailure, .transportFailure),
            (.cancelled, .cancelled)
        ]

        for (outcome, expectedReason) in outcomeCases {
            let (useCase, port, repo) = makeUseCase()
            port.sampleHandler = { _, _ in [PIDDiscoverySamplingObservation(target: target, outcome: outcome)] }
            let reasonStream = AsyncStream<RunPIDLiveDiscoveryUseCase.StopReason>.makeStream()
            _ = try useCase.start(
                targets: [target], using: endpoint, accountIdentifier: "acc-1", vehicleID: vehicleID,
                onStop: { reasonStream.continuation.yield($0) }
            )
            var it = reasonStream.stream.makeAsyncIterator()
            let reason = await it.next()
            XCTAssertEqual(reason, expectedReason)
            XCTAssertFalse(useCase.isRunning)
            XCTAssertEqual(repo.saveCallCount, 0)
        }

        struct GenericError: LocalizedError {
            var errorDescription: String? { "unexpected failure" }
        }
        let errorCases: [(any Swift.Error, RunPIDLiveDiscoveryUseCase.StopReason)] = [
            (OBDPIDTelemetryError.commandRejected, .adapterRejected),
            (OBDPIDTelemetryError.connectionLost, .transportFailure),
            (OBDPIDTelemetryError.noVehicleResponse, .transportFailure),
            (CancellationError(), .cancelled),
            (GenericError(), .failed("unexpected failure"))
        ]
        for (thrown, expectedReason) in errorCases {
            let (useCase, port, _) = makeUseCase()
            port.sampleHandler = { _, _ in throw thrown }
            let reasonStream = AsyncStream<RunPIDLiveDiscoveryUseCase.StopReason>.makeStream()
            _ = try useCase.start(
                targets: [target], using: endpoint, accountIdentifier: "acc-1", vehicleID: vehicleID,
                onStop: { reasonStream.continuation.yield($0) }
            )
            var it = reasonStream.stream.makeAsyncIterator()
            let reason = await it.next()
            XCTAssertEqual(reason, expectedReason)
        }
    }

    /// スナップショット復元・明示保存・部分/完全リセット・空置換クリアを検証します。
    ///
    /// 責務: 未観測キーのフォールバック復元、空バッファ時の保存スキップ、および `clearPersistedSnapshot` による原子消去を確認します。
    func testLoadSavedCandidatesExplicitSaveResetAndClearPersistedSnapshot() async throws {
        let (useCase, port, repo) = makeUseCase()
        let savedOnly = PIDDiscoveryCandidate(
            service: 0x01, pid: 0x0D, distinctValueCount: 3, changeCount: 2,
            sampleCount: 5, latestHexPayload: [0x32], isSelectedForSampling: true,
            lastObservedAt: Date(timeIntervalSince1970: 500)
        )
        let activeTarget = makeTarget(service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8)
        let savedOverwritten = PIDDiscoveryCandidate(
            service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8,
            distinctValueCount: 1, changeCount: 0, sampleCount: 1, latestHexPayload: [0x01],
            lastObservedAt: Date(timeIntervalSince1970: 100)
        )
        repo.storedByKey["acc-1|\(vehicleID.rawValue.uuidString)"] = [savedOnly, savedOverwritten]

        XCTAssertThrowsError(try useCase.loadSavedCandidates(for: "", vehicleID: vehicleID)) { error in
            XCTAssertEqual(error as? RunPIDLiveDiscoveryUseCase.Error, .emptyAccountIdentifier)
        }
        // 空状態での saveSnapshot は書き込みを発火しない
        XCTAssertTrue(try useCase.saveSnapshot(for: "acc-1", vehicleID: vehicleID).isEmpty)
        XCTAssertEqual(repo.saveCallCount, 0)

        port.sampleHandler = { _, _ in
            [PIDDiscoverySamplingObservation(target: activeTarget, outcome: .responded([0x99]))]
        }
        _ = try await useCase.sampleOnce(targets: [activeTarget], using: endpoint)
        let loaded = try useCase.loadSavedCandidates(for: "acc-1", vehicleID: vehicleID)
        XCTAssertEqual(loaded.count, 2)
        XCTAssertEqual(loaded.first(where: { $0.pid == 0x1029 })?.latestHexPayload, [0x99])
        XCTAssertFalse(loaded.first(where: { $0.pid == 0x0D })?.isSelectedForSampling ?? true)

        let saved = try useCase.saveSnapshot(for: "acc-1", vehicleID: vehicleID)
        XCTAssertEqual(saved.count, 2)
        XCTAssertEqual(repo.saveCallCount, 1)

        // savedFallback を残してメモリバッファだけ消去
        useCase.resetBufferedObservations(clearSavedFallback: false)
        XCTAssertEqual(useCase.candidates().count, 2)

        try await useCase.clearPersistedSnapshot(for: "acc-1", vehicleID: vehicleID)
        XCTAssertTrue(useCase.candidates().isEmpty)
        XCTAssertTrue(useCase.selectedTargets.isEmpty)
        XCTAssertEqual(repo.replaceCallCount, 1)
        XCTAssertTrue(repo.lastReplacedCandidates.isEmpty)
    }

    private func makeUseCase(
        now: @escaping @Sendable () -> Date = { Date(timeIntervalSince1970: 1_700_000_000) }
    ) -> (useCase: RunPIDLiveDiscoveryUseCase, port: SamplingPortStub, repo: SnapshotRepoSpy) {
        let port = SamplingPortStub()
        let repo = SnapshotRepoSpy()
        let useCase = RunPIDLiveDiscoveryUseCase(
            samplingPort: port,
            snapshotRepository: repo,
            now: now
        )
        return (useCase, port, repo)
    }

    private func makeTarget(
        service: UInt8,
        pid: UInt16,
        header: UInt16? = nil,
        responseHeader: UInt16? = nil
    ) -> PIDDiscoverySamplingTarget {
        PIDDiscoverySamplingTarget(service: service, pid: pid, header: header, responseHeader: responseHeader)
    }
}
