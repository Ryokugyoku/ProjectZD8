import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ComputeConnectionSessionAcquisitionLoadSummaryUseCase` のページング走査・スキップ条件・車両型式解決・先勝ち競合回復を検証します。
@MainActor
final class ComputeConnectionSessionAcquisitionLoadSummaryUseCaseTests: XCTestCase {
    private enum TestError: Error, Equatable {
        case rawReadFailed
        case saveFailed
        case vehicleLoadFailed
    }

    /// ページング境界を跨いで全Rawログを走査し、`isEstimatedFromRawLogs == true` で保存することを検証します。
    ///
    /// 責務: `batchSize` 単位のカーソル走査が端数ページ・ちょうど割り切れるページの双方を正しく終端し推定保存することを確認します。
    func testExecutePaginatesRawLogsAndSavesEstimatedSummary() async throws {
        let storage = LoadSummaryComputationStorageFake()
        let session = makeSession(localState: .available, recordCount: 5)
        try storage.save(session)
        storage.rawEntries[session.id] = (0..<5).map { idx in
            monotonicEntry(
                seq: Int64(idx + 1),
                monoNanos: UInt64(idx + 1) * 2_000_000_000,
                batchElapsedNanos: 1_000_000_000,
                service: 0x01,
                pid: idx.isMultiple(of: 2) ? 0x0C : 0x0D
            )
        }
        let useCase = ComputeConnectionSessionAcquisitionLoadSummaryUseCase(
            sessionRepository: storage,
            rawLogRepository: storage,
            definitionRepository: StubOBDPIDDefinitionRepository(definitions: []),
            batchSize: 2
        )

        let updated = try await useCase.execute(for: session)
        let summary = try XCTUnwrap(updated.acquisitionLoadSummary)
        XCTAssertTrue(summary.isEstimatedFromRawLogs)
        XCTAssertEqual(summary.completedBatchCount, 3)
        XCTAssertEqual(summary.validElapsedSeconds, 9.0, accuracy: 1e-6)
        XCTAssertEqual(summary.highFrequencyPIDCount, 2)
        XCTAssertEqual(storage.pagedCursors, [nil, 2, 4])
        XCTAssertEqual(storage.savedSummaries.count, 1)

        // ちょうど batchSize の倍数の場合は末尾空ページ読取で停止する
        let evenSession = makeSession(localState: .available, recordCount: 4)
        try storage.save(evenSession)
        storage.pagedCursors.removeAll()
        storage.rawEntries[evenSession.id] = (0..<4).map { idx in
            monotonicEntry(
                seq: Int64(idx + 1),
                monoNanos: UInt64(idx + 1) * 1_000_000_000,
                batchElapsedNanos: 1_000_000_000,
                service: 0x01,
                pid: 0x0C
            )
        }
        let evenUpdated = try await useCase.execute(for: evenSession)
        XCTAssertEqual(evenUpdated.acquisitionLoadSummary?.completedBatchCount, 4)
        XCTAssertEqual(evenUpdated.acquisitionLoadSummary?.isEstimatedFromRawLogs, true)
        XCTAssertEqual(storage.pagedCursors, [nil, 2, 4])
    }

    /// 既計算済み・未終了・`.removed`・`.empty`・`recordCount == 0` をスキップし外部アクセスしないことを検証します。
    ///
    /// 責務: 不要な定義読取・車両読取・Raw読取・保存・CloudKitダウンロードを一切行わないことを確認します。
    func testExecuteSkipsComputedUnendedRemovedEmptyAndZeroCountSessions() async throws {
        let storage = LoadSummaryComputationStorageFake()
        let vehicleRepo = LoadSummaryVehicleRepositoryFake(error: TestError.vehicleLoadFailed)
        let defRepo = StubOBDPIDDefinitionRepository(definitions: [], failsRead: true)
        let useCase = ComputeConnectionSessionAcquisitionLoadSummaryUseCase(
            sessionRepository: storage,
            rawLogRepository: storage,
            definitionRepository: defRepo,
            vehicleRepository: vehicleRepo
        )
        let existing = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 180.0,
            completedBatchCount: 90,
            averageRoundDurationSeconds: 2.0,
            effectiveStandardHighRateHz: 0.5,
            hasExtendedHeaderPID: false,
            activePIDCount: 4,
            highFrequencyPIDCount: 4,
            isRateDegradedOrHighLoad: false,
            isEstimatedFromRawLogs: false
        )

        let skippedCandidates = [
            makeSession(localState: .available, recordCount: 10, summary: existing),
            makeSession(endedAt: nil, localState: .available, recordCount: 10),
            makeSession(localState: .removed, recordCount: 10),
            makeSession(localState: .empty, recordCount: 0),
            makeSession(localState: .available, recordCount: 0)
        ]

        for candidate in skippedCandidates {
            let result = try await useCase.execute(for: candidate)
            XCTAssertEqual(result, candidate)
        }
        XCTAssertTrue(storage.pagedCursors.isEmpty)
        XCTAssertTrue(storage.savedSummaries.isEmpty)
    }

    /// 先勝ち競合負け時（`saveAcquisitionLoadSummary` が `nil` 返却）に DB 再読込して既存の実測値を返すことを検証します。
    ///
    /// 責務: 既保存の実測サマリーを推定値で上書きせず、DB上の最新実測セッションを返すことを確認します。
    func testExecuteReloadsMeasuredSessionWhenSaveLosesFirstWriterRace() async throws {
        let storage = LoadSummaryComputationStorageFake()
        let inputSession = makeSession(localState: .available, recordCount: 2)
        let measured = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 240.0,
            completedBatchCount: 120,
            averageRoundDurationSeconds: 2.0,
            effectiveStandardHighRateHz: 0.5,
            hasExtendedHeaderPID: true,
            activePIDCount: 26,
            highFrequencyPIDCount: 8,
            isRateDegradedOrHighLoad: true,
            isEstimatedFromRawLogs: false
        )
        var persistedMeasured = inputSession
        persistedMeasured.acquisitionLoadSummary = measured
        try storage.save(persistedMeasured)
        storage.rawEntries[inputSession.id] = [
            monotonicEntry(seq: 1, monoNanos: 1_000_000_000, batchElapsedNanos: 1_000_000_000, service: 0x01, pid: 0x0C),
            monotonicEntry(seq: 2, monoNanos: 2_000_000_000, batchElapsedNanos: 1_000_000_000, service: 0x01, pid: 0x0C)
        ]

        let useCase = ComputeConnectionSessionAcquisitionLoadSummaryUseCase(
            sessionRepository: storage,
            rawLogRepository: storage,
            definitionRepository: StubOBDPIDDefinitionRepository(definitions: [])
        )

        let result = try await useCase.execute(for: inputSession)
        XCTAssertEqual(storage.saveAttemptCount, 1)
        XCTAssertTrue(storage.savedSummaries.isEmpty)
        XCTAssertEqual(result.acquisitionLoadSummary, measured)
        XCTAssertFalse(try XCTUnwrap(result.acquisitionLoadSummary).isEstimatedFromRawLogs)
    }

    /// Raw走査の途中で他フローが実測要約を先行保存した動的競合時に、DB再読込した実測値を返すことを検証します。
    ///
    /// 責務: 開始時は未集計でもページング途中の先勝ち保存により推定保存が拒否され、実測セッションへ収束することを確認します。
    func testExecuteReloadsMeasuredSessionWhenAnotherWriterSavesDuringRawPaging() async throws {
        let storage = LoadSummaryComputationStorageFake()
        let inputSession = makeSession(localState: .available, recordCount: 3)
        let measured = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 210.0,
            completedBatchCount: 105,
            averageRoundDurationSeconds: 2.0,
            effectiveStandardHighRateHz: 0.5,
            hasExtendedHeaderPID: false,
            activePIDCount: 4,
            highFrequencyPIDCount: 4,
            isRateDegradedOrHighLoad: false,
            isEstimatedFromRawLogs: false
        )
        try storage.save(inputSession)
        storage.rawEntries[inputSession.id] = (1...3).map { idx in
            monotonicEntry(seq: Int64(idx), monoNanos: UInt64(idx) * 1_000_000_000, batchElapsedNanos: 1_000_000_000, service: 0x01, pid: 0x0C)
        }
        storage.onPagedRead = { sessionID, cursor in
            guard cursor == 2 else { return }
            _ = try storage.saveAcquisitionLoadSummary(measured, for: sessionID, accountIdentifier: inputSession.accountIdentifier)
        }
        let useCase = ComputeConnectionSessionAcquisitionLoadSummaryUseCase(
            sessionRepository: storage,
            rawLogRepository: storage,
            definitionRepository: StubOBDPIDDefinitionRepository(definitions: []),
            batchSize: 2
        )

        let result = try await useCase.execute(for: inputSession)
        XCTAssertEqual(storage.pagedCursors, [nil, 2])
        XCTAssertEqual(storage.saveAttemptCount, 2)
        XCTAssertEqual(storage.savedSummaries.count, 1)
        XCTAssertEqual(storage.savedSummaries.first?.1, measured)
        XCTAssertEqual(result.acquisitionLoadSummary, measured)
        XCTAssertFalse(try XCTUnwrap(result.acquisitionLoadSummary).isEstimatedFromRawLogs)
    }

    /// 競合負け後のDB再読込時に対象セッションが削除済み（不在）であれば入力セッションを返すことを検証します。
    ///
    /// 責務: `latestPersistedSession` が `nil` となった場合に推定値を捏造せず入力セッションへフォールバックすることを確認します。
    func testExecuteFallsBackToInputSessionWhenReloadFindsDeletedSession() async throws {
        let storage = LoadSummaryComputationStorageFake()
        let session = makeSession(localState: .available, recordCount: 3)
        try storage.save(session)
        storage.rawEntries[session.id] = (1...3).map { idx in
            monotonicEntry(seq: Int64(idx), monoNanos: UInt64(idx) * 1_000_000_000, batchElapsedNanos: 1_000_000_000, service: 0x01, pid: 0x0C)
        }
        storage.onPagedRead = { sessionID, cursor in
            guard cursor == 2 else { return }
            storage.storage.removeValue(forKey: sessionID)
        }
        let useCase = ComputeConnectionSessionAcquisitionLoadSummaryUseCase(
            sessionRepository: storage,
            rawLogRepository: storage,
            definitionRepository: StubOBDPIDDefinitionRepository(definitions: []),
            batchSize: 2
        )

        let result = try await useCase.execute(for: session)
        XCTAssertEqual(storage.saveAttemptCount, 1)
        XCTAssertTrue(storage.savedSummaries.isEmpty)
        XCTAssertEqual(result, session)
        XCTAssertNil(result.acquisitionLoadSummary)
    }

    /// Rawログ実体が空で推定結果が `nil` の場合、保存せず DB 最新セッションまたは入力セッションを返すことを検証します。
    ///
    /// 責務: メタデータ上 `recordCount > 0` でも実体Rawが空なら 0 埋め保存しないことを確認します。
    func testExecuteDoesNotSaveWhenRawEntriesAreEmptyInStorage() async throws {
        let storage = LoadSummaryComputationStorageFake()
        let session = makeSession(localState: .available, recordCount: 3)
        try storage.save(session)
        storage.rawEntries[session.id] = []

        let useCase = ComputeConnectionSessionAcquisitionLoadSummaryUseCase(
            sessionRepository: storage,
            rawLogRepository: storage,
            definitionRepository: StubOBDPIDDefinitionRepository(definitions: [])
        )

        let result = try await useCase.execute(for: session)
        XCTAssertEqual(result, session)
        XCTAssertEqual(storage.saveAttemptCount, 0)
    }

    /// 車両型式コードの解決優先順（登録車両→セッション型式→VIN/識別子）で車種専用高頻度PIDが判定されることを検証します。
    ///
    /// 責務: 登録車両の `modelCode` が優先され、車両取得失敗や削除済み時はセッション情報へフォールバックすることを確認します。
    func testExecuteResolvesVehicleModelCodeFromRegisteredVehicleOrFallback() async throws {
        let storage = LoadSummaryComputationStorageFake()
        let vehicleID = VehicleID()
        let vehicle = VehicleProfile(id: vehicleID, vin: "JF1OTHER123456789", name: "MyCar", modelCode: "ZC6")
        let zc6HighDef = OBDPIDDefinition(
            service: 0x22,
            pid: 0x1001,
            header: 0x7E0,
            vehicleModelCode: "ZC6",
            nameKey: "zc6.pid",
            requiredByteCount: 1,
            formula: "A",
            unit: "u",
            minimumValue: 0,
            maximumValue: 255,
            pollingTier: .high,
            sourceURI: "https://example.com",
            revision: 1
        )
        let session = makeSession(
            vehicle: ConnectionSessionVehicle(id: vehicleID, name: "MyCar", displayIdentifier: "ZD8"),
            distanceSourceModelCode: "ZD8",
            localState: .available,
            recordCount: 1
        )
        try storage.save(session)
        storage.rawEntries[session.id] = [
            monotonicEntry(seq: 1, monoNanos: 1_000_000_000, batchElapsedNanos: 1_000_000_000, service: 0x22, pid: 0x1001, header: 0x7E0)
        ]

        let vehicleRepo = LoadSummaryVehicleRepositoryFake(vehicles: [vehicle])
        let useCase = ComputeConnectionSessionAcquisitionLoadSummaryUseCase(
            sessionRepository: storage,
            rawLogRepository: storage,
            definitionRepository: StubOBDPIDDefinitionRepository(definitions: [zc6HighDef]),
            vehicleRepository: vehicleRepo
        )
        let updated = try await useCase.execute(for: session)
        XCTAssertEqual(updated.acquisitionLoadSummary?.highFrequencyPIDCount, 1)

        // 車両取得失敗時でも VIN ("JF1ZD8...") フォールバックで継続できる
        let failingVehicleRepo = LoadSummaryVehicleRepositoryFake(error: TestError.vehicleLoadFailed)
        let zd8Session = makeSession(
            vehicle: ConnectionSessionVehicle(id: VehicleID(), name: "BRZ", displayIdentifier: "BRZ"),
            observedVIN: "JF1ZD8AC1N0000001",
            localState: .available,
            recordCount: 1
        )
        try storage.save(zd8Session)
        storage.rawEntries[zd8Session.id] = [
            monotonicEntry(seq: 1, monoNanos: 1_000_000_000, batchElapsedNanos: 1_000_000_000, service: 0x22, pid: 0x1002, header: 0x7E0)
        ]
        let zd8HighDef = OBDPIDDefinition(
            service: 0x22,
            pid: 0x1002,
            header: 0x7E0,
            vehicleModelCode: "ZD8",
            nameKey: "zd8.pid",
            requiredByteCount: 1,
            formula: "A",
            unit: "u",
            minimumValue: 0,
            maximumValue: 255,
            pollingTier: .high,
            sourceURI: "https://example.com",
            revision: 1
        )
        let fallbackUseCase = ComputeConnectionSessionAcquisitionLoadSummaryUseCase(
            sessionRepository: storage,
            rawLogRepository: storage,
            definitionRepository: StubOBDPIDDefinitionRepository(definitions: [zd8HighDef]),
            vehicleRepository: failingVehicleRepo
        )
        let fallbackUpdated = try await fallbackUseCase.execute(for: zd8Session)
        XCTAssertEqual(fallbackUpdated.acquisitionLoadSummary?.highFrequencyPIDCount, 1)
    }

    /// キャンセル時および定義・Raw読取・保存の各エラー時に例外を潰さず伝播することを検証します。
    ///
    /// 責務: キャンセル時は保存せず `CancellationError` を投げ、各リポジトリ障害がそのまま呼び出し元へ届くことを確認します。
    func testExecutePropagatesCancellationAndRepositoryErrors() async throws {
        let storage = LoadSummaryComputationStorageFake()
        let session = makeSession(localState: .available, recordCount: 1)
        try storage.save(session)
        storage.rawEntries[session.id] = [
            monotonicEntry(seq: 1, monoNanos: 1_000_000_000, batchElapsedNanos: 1_000_000_000, service: 0x01, pid: 0x0C)
        ]

        let cancelledTask = Task {
            let useCase = ComputeConnectionSessionAcquisitionLoadSummaryUseCase(
                sessionRepository: storage,
                rawLogRepository: storage,
                definitionRepository: StubOBDPIDDefinitionRepository(definitions: [])
            )
            return try await useCase.execute(for: session)
        }
        cancelledTask.cancel()
        do {
            _ = try await cancelledTask.value
            XCTFail("キャンセル時は CancellationError を投げるべき")
        } catch is CancellationError {
            XCTAssertEqual(storage.saveAttemptCount, 0)
        }

        let defFailUseCase = ComputeConnectionSessionAcquisitionLoadSummaryUseCase(
            sessionRepository: storage,
            rawLogRepository: storage,
            definitionRepository: StubOBDPIDDefinitionRepository(definitions: [], failsRead: true)
        )
        do {
            _ = try await defFailUseCase.execute(for: session)
            XCTFail("定義取得エラーが伝播すべき")
        } catch is StubOBDPIDDefinitionRepository.ReadError {}

        storage.rawReadError = TestError.rawReadFailed
        let storageFailUseCase = ComputeConnectionSessionAcquisitionLoadSummaryUseCase(
            sessionRepository: storage,
            rawLogRepository: storage,
            definitionRepository: StubOBDPIDDefinitionRepository(definitions: [])
        )
        do {
            _ = try await storageFailUseCase.execute(for: session)
            XCTFail("Raw読取エラーが伝播すべき")
        } catch let error as TestError {
            XCTAssertEqual(error, .rawReadFailed)
        }

        storage.rawReadError = nil
        storage.saveError = TestError.saveFailed
        do {
            _ = try await storageFailUseCase.execute(for: session)
            XCTFail("保存エラーが伝播すべき")
        } catch let error as TestError {
            XCTAssertEqual(error, .saveFailed)
        }
    }

    /// テスト用の接続セッションを生成します。
    ///
    /// 責務: Raw状態・車両・型式コード・既存負荷要約を指定した検証用セッションを組み立てます。
    private func makeSession(
        vehicle: ConnectionSessionVehicle? = nil,
        observedVIN: String? = nil,
        distanceSourceModelCode: String? = nil,
        endedAt: Date? = Date(timeIntervalSince1970: 300),
        localState: ConnectionSessionLocalRawState,
        recordCount: Int64,
        summary: ConnectionSessionAcquisitionLoadSummary? = nil
    ) -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            vehicle: vehicle,
            observedVIN: observedVIN,
            acquisitionLoadSummary: summary
        )
        session.endedAt = endedAt
        session.endReason = endedAt == nil ? nil : .userDisconnected
        session.distanceSourceModelCode = distanceSourceModelCode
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

    /// モノトニック時刻とセグメント番号付きのテスト用Rawログエントリを生成します。
    ///
    /// 責務: ページングおよび負荷推定の再現に必要なRawエントリを構成します。
    private func monotonicEntry(
        seq: Int64,
        monoNanos: UInt64,
        batchElapsedNanos: UInt64,
        service: UInt8,
        pid: UInt16,
        header: UInt16? = nil
    ) -> ConnectionSessionRawLogEntry {
        ConnectionSessionRawLogEntry(
            sequence: seq,
            observedAt: Date(timeIntervalSince1970: TimeInterval(seq)),
            batchElapsedNanoseconds: batchElapsedNanos,
            service: service,
            pid: pid,
            header: header,
            payload: [0x01],
            monotonicNanoseconds: monoNanos,
            segmentOrdinal: 0
        )
    }
}
