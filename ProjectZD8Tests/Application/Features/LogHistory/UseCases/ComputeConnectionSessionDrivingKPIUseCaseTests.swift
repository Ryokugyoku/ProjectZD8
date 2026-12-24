import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ComputeConnectionSessionDrivingKPIUseCase` のページング集計・スキップ条件・保存・キャンセル・エラー伝播を検証します。
@MainActor
final class ComputeConnectionSessionDrivingKPIUseCaseTests: XCTestCase {
    private enum TestError: Error, Equatable {
        case rawReadFailed
        case saveFailed
    }

    /// 複数ページ読取（`batchSize` 超過）で対象4 PIDの最大値を算出し、`now` の算出日時付きで保存することを検証します。
    ///
    /// 責務: カーソルページングが全ページを漏れなく走査し、最大値と確定日時を保存することを確認します。
    func testExecutePaginatesMatchingPIDsAndSavesMaximumKPI() async throws {
        let storage = ComputeKPIRepositoryFake()
        let fixedNow = Date(timeIntervalSince1970: 9_999)
        var session = makeSession(localState: .available, recordCount: 6)
        try storage.save(session)
        storage.rawEntries[session.id] = [
            rawEntry(seq: 1, pid: 0x0C, payload: [0x17, 0x70]), // 1500 rpm
            rawEntry(seq: 2, pid: 0x0D, payload: [72]),         // 72 km/h
            rawEntry(seq: 3, pid: 0x05, payload: [30]),         // -10 °C
            rawEntry(seq: 4, pid: 0x0C, payload: [0x65, 0x90]), // 6500 rpm (page 2)
            rawEntry(seq: 5, pid: 0x5C, payload: [152]),        // 112 °C (page 3)
            rawEntry(seq: 6, pid: 0x05, payload: [20])          // -20 °C (page 3, max stays -10)
        ]
        let useCase = ComputeConnectionSessionDrivingKPIUseCase(
            sessionRepository: storage,
            rawLogRepository: storage,
            definitionRepository: StubOBDPIDDefinitionRepository(definitions: StandardOBDPIDSeed.definitions),
            batchSize: 2,
            now: { fixedNow }
        )

        let updated = try await useCase.execute(for: session)

        let expectedKPI = ConnectionSessionDrivingKPI(
            maxRPM: 6_500,
            maxSpeedKilometersPerHour: 72,
            maxOilTemperatureCelsius: 112,
            maxCoolantTemperatureCelsius: -10,
            computedAt: fixedNow
        )
        XCTAssertEqual(updated.drivingKPI, expectedKPI)
        XCTAssertEqual(storage.savedKPIs.count, 1)
        XCTAssertEqual(storage.matchingCursors, [nil, 2, 4, 6])
        XCTAssertTrue(storage.matchingRequestSets.allSatisfy { $0 == ConnectionSessionDrivingKPIExtractor.targetRequests })

        // 端数ページ（3件, batchSize 2）で末尾空ページ呼び出しなしに終了する経路も確認
        let oddSession = makeSession(localState: .available, recordCount: 3)
        try storage.save(oddSession)
        storage.matchingCursors.removeAll()
        storage.rawEntries[oddSession.id] = [
            rawEntry(seq: 1, pid: 0x0C, payload: [0x1F, 0x40]),
            rawEntry(seq: 2, pid: 0x0D, payload: [80]),
            rawEntry(seq: 3, pid: 0x0D, payload: [95])
        ]
        let oddUpdated = try await useCase.execute(for: oddSession)
        XCTAssertEqual(oddUpdated.drivingKPI?.maxRPM, 2_000)
        XCTAssertEqual(oddUpdated.drivingKPI?.maxSpeedKilometersPerHour, 95)
        XCTAssertEqual(storage.matchingCursors, [nil, 2])
        XCTAssertEqual(storage.savedKPIs.count, 2)

        session.drivingKPI = expectedKPI
        let skipped = try await useCase.execute(for: session)
        XCTAssertEqual(skipped, session)
        XCTAssertEqual(storage.savedKPIs.count, 2)
    }

    /// 既計算済み・未終了・非 `.available`・`recordCount == 0` 時にリポジトリ読取・保存を一切呼ばずスキップすることを検証します。
    ///
    /// 責務: 無断ダウンロードや不要なDB/PID定義アクセスを起こさないガード条件を確認します。
    func testExecuteSkipsAlreadyComputedUnendedNonAvailableAndZeroCountSessions() async throws {
        let storage = ComputeKPIRepositoryFake()
        let defRepo = StubOBDPIDDefinitionRepository(definitions: [], failsRead: true)
        let useCase = ComputeConnectionSessionDrivingKPIUseCase(
            sessionRepository: storage,
            rawLogRepository: storage,
            definitionRepository: defRepo
        )
        let existingKPI = ConnectionSessionDrivingKPI(maxRPM: 3_000, computedAt: Date(timeIntervalSince1970: 500))

        let candidates = [
            makeSession(localState: .available, recordCount: 10, drivingKPI: existingKPI),
            makeSession(endedAt: nil, localState: .available, recordCount: 10),
            makeSession(localState: .removed, recordCount: 10),
            makeSession(localState: .empty, recordCount: 0),
            makeSession(localState: .available, recordCount: 0)
        ]

        for candidate in candidates {
            let result = try await useCase.execute(for: candidate)
            XCTAssertEqual(result, candidate)
        }
        XCTAssertTrue(storage.matchingCursors.isEmpty)
        XCTAssertTrue(storage.savedKPIs.isEmpty)
    }

    /// 対象4 PIDが1件も存在しない場合は全指標 `nil` かつ `computedAt` 付きの集計済みKPIを保存することを検証します。
    ///
    /// 責務: 再スキャン防止のため「集計済みだが指標なし」状態を永続化できることを確認します。
    func testExecuteSavesEmptyMetricsKPIWhenNoTargetPIDEntriesExist() async throws {
        let storage = ComputeKPIRepositoryFake()
        let fixedNow = Date(timeIntervalSince1970: 1_234)
        let session = makeSession(localState: .available, recordCount: 3)
        try storage.save(session)
        storage.rawEntries[session.id] = [rawEntry(seq: 1, pid: 0x04, payload: [50])]

        let useCase = ComputeConnectionSessionDrivingKPIUseCase(
            sessionRepository: storage,
            rawLogRepository: storage,
            definitionRepository: StubOBDPIDDefinitionRepository(definitions: StandardOBDPIDSeed.definitions),
            now: { fixedNow }
        )

        let updated = try await useCase.execute(for: session)
        let kpi = try XCTUnwrap(updated.drivingKPI)
        XCTAssertFalse(kpi.hasAnyMetric)
        XCTAssertEqual(kpi.computedAt, fixedNow)
        XCTAssertEqual(storage.savedKPIs.count, 1)
    }

    /// `saveDrivingKPI` が競合先勝等で `nil` を返した場合に `sessions(for:)` から最新状態をフォールバック取得することを検証します。
    ///
    /// 責務: 既計算により原子的更新がスキップされた場合に、保存済みセッションを取り戻せることを確認します。
    func testExecuteFallsBackToStoredSessionWhenSaveReturnsNil() async throws {
        let storage = ComputeKPIRepositoryFake()
        let session = makeSession(localState: .available, recordCount: 1)
        let precomputed = ConnectionSessionDrivingKPI(maxRPM: 5_500, computedAt: Date(timeIntervalSince1970: 200))
        var storedWithKPI = session
        storedWithKPI.drivingKPI = precomputed
        try storage.save(storedWithKPI)
        storage.rawEntries[session.id] = [rawEntry(seq: 1, pid: 0x0C, payload: [0x10, 0x00])]

        let useCase = ComputeConnectionSessionDrivingKPIUseCase(
            sessionRepository: storage,
            rawLogRepository: storage,
            definitionRepository: StubOBDPIDDefinitionRepository(definitions: StandardOBDPIDSeed.definitions)
        )

        let result = try await useCase.execute(for: session)
        XCTAssertEqual(result.drivingKPI, precomputed)
    }

    /// タスクキャンセル時とリポジトリエラー時の例外伝播を検証します。
    ///
    /// 責務: キャンセル時は `CancellationError` で保存せず中断し、定義・Raw・保存失敗も潰さず伝播することを確認します。
    func testExecutePropagatesCancellationAndRepositoryErrors() async throws {
        let storage = ComputeKPIRepositoryFake()
        let session = makeSession(localState: .available, recordCount: 2)
        try storage.save(session)
        storage.rawEntries[session.id] = [rawEntry(seq: 1, pid: 0x0C, payload: [0x10, 0x00])]

        let cancelledTask = Task {
            try await withTaskCancellationHandler {
                let useCase = ComputeConnectionSessionDrivingKPIUseCase(
                    sessionRepository: storage,
                    rawLogRepository: storage,
                    definitionRepository: StubOBDPIDDefinitionRepository(definitions: StandardOBDPIDSeed.definitions)
                )
                return try await useCase.execute(for: session)
            } onCancel: {}
        }
        cancelledTask.cancel()
        do {
            _ = try await cancelledTask.value
            XCTFail("キャンセルされたタスクは CancellationError を投げるべき")
        } catch is CancellationError {
            XCTAssertTrue(storage.savedKPIs.isEmpty)
        }

        let failingDefUseCase = ComputeConnectionSessionDrivingKPIUseCase(
            sessionRepository: storage,
            rawLogRepository: storage,
            definitionRepository: StubOBDPIDDefinitionRepository(definitions: [], failsRead: true)
        )
        do {
            _ = try await failingDefUseCase.execute(for: session)
            XCTFail("定義取得失敗が伝播すべき")
        } catch is StubOBDPIDDefinitionRepository.ReadError {}

        storage.rawReadError = TestError.rawReadFailed
        let rawErrorUseCase = ComputeConnectionSessionDrivingKPIUseCase(
            sessionRepository: storage,
            rawLogRepository: storage,
            definitionRepository: StubOBDPIDDefinitionRepository(definitions: StandardOBDPIDSeed.definitions)
        )
        do {
            _ = try await rawErrorUseCase.execute(for: session)
            XCTFail("Raw取得失敗が伝播すべき")
        } catch let error as TestError {
            XCTAssertEqual(error, .rawReadFailed)
        }

        storage.rawReadError = nil
        storage.saveError = TestError.saveFailed
        do {
            _ = try await rawErrorUseCase.execute(for: session)
            XCTFail("保存失敗が伝播すべき")
        } catch let error as TestError {
            XCTAssertEqual(error, .saveFailed)
        }
    }

    private func makeSession(
        endedAt: Date? = Date(timeIntervalSince1970: 200),
        localState: ConnectionSessionLocalRawState,
        recordCount: Int64,
        drivingKPI: ConnectionSessionDrivingKPI? = nil
    ) -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            drivingKPI: drivingKPI
        )
        session.endedAt = endedAt
        session.endReason = endedAt == nil ? nil : .userDisconnected
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: recordCount,
            byteCount: recordCount * 2,
            localState: localState,
            cloudState: .notUploaded,
            manifestDigest: nil,
            macImportReceipt: nil,
            lastAccessedAt: nil
        )
        return session
    }

    private func rawEntry(seq: Int64, pid: UInt8, payload: [UInt8]) -> ConnectionSessionRawLogEntry {
        ConnectionSessionRawLogEntry(
            sequence: seq,
            observedAt: Date(timeIntervalSince1970: TimeInterval(seq)),
            batchElapsedNanoseconds: UInt64(seq) * 1_000,
            service: 0x01,
            pid: UInt16(pid),
            payload: payload
        )
    }
}

private final class ComputeKPIRepositoryFake: ConnectionSessionRepository, ConnectionSessionRawLogRepository {
    var storage: [ConnectionSessionID: ConnectionSession] = [:]
    var rawEntries: [ConnectionSessionID: [ConnectionSessionRawLogEntry]] = [:]
    var matchingCursors: [Int64?] = []
    var matchingRequestSets: [Set<OBDPIDRequest>] = []
    var savedKPIs: [(ConnectionSessionID, ConnectionSessionDrivingKPI)] = []
    var rawReadError: (any Error)?
    var saveError: (any Error)?

    func save(_ session: ConnectionSession) throws { storage[session.id] = session }
    func sessions(for accountIdentifier: String) throws -> [ConnectionSession] {
        storage.values.filter { $0.accountIdentifier == accountIdentifier }
    }
    func saveDrivingKPI(
        _ kpi: ConnectionSessionDrivingKPI,
        for sessionID: ConnectionSessionID,
        accountIdentifier: String
    ) throws -> ConnectionSession? {
        if let saveError { throw saveError }
        guard var target = storage[sessionID],
              target.accountIdentifier == accountIdentifier,
              target.endedAt != nil,
              target.drivingKPI == nil else { return nil }
        target.drivingKPI = kpi
        storage[sessionID] = target
        savedKPIs.append((sessionID, kpi))
        return target
    }
    func entries(for sessionID: ConnectionSessionID) throws -> [ConnectionSessionRawLogEntry] { rawEntries[sessionID] ?? [] }
    func entries(
        for sessionID: ConnectionSessionID,
        matching requests: Set<OBDPIDRequest>,
        after sequence: Int64?,
        limit: Int
    ) throws -> [ConnectionSessionRawLogEntry] {
        if let rawReadError { throw rawReadError }
        matchingCursors.append(sequence)
        matchingRequestSets.append(requests)
        let lowerBound = sequence ?? -1
        return Array(
            (rawEntries[sessionID] ?? [])
                .filter { $0.sequence > lowerBound && requests.contains(OBDPIDRequest(service: $0.service, pid: $0.pid)) }
                .sorted { $0.sequence < $1.sequence }
                .prefix(limit)
        )
    }
    func entries(for vehicleID: VehicleID, accountIdentifier: String) throws -> [VehicleConnectionSessionRawLogEntry] { [] }
    func markCloudUploaded(sessionID: ConnectionSessionID, manifestDigest: String) throws {}
    func markCloudUploadFailed(sessionID: ConnectionSessionID) throws {}
    func markMacImported(_ receipt: ConnectionSessionMacImportReceipt, sessionID: ConnectionSessionID) throws {}
    func importVerifiedTransfer(_ transfer: VerifiedConnectionSessionTransfer) throws {}
    func removeLocalEntries(for sessionID: ConnectionSessionID) throws {}
}
