import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ComputeConnectionSessionAcquisitionLoadSummaryUseCase` の削除済み車両除外フォールバックとページング途中キャンセルを検証します。
@MainActor
final class ComputeConnectionSessionAcquisitionLoadSummaryUseCaseFallbackTests: XCTestCase {
    /// 削除済み `VehicleProfile`（墓石）を除外し、セッション側 `distanceSourceModelCode` や `displayIdentifier` へフォールバックすることを検証します。
    ///
    /// 責務: 墓石車両の型式（`"ZC6"`）は採用せず、セッション側型式と表示識別子から `"ZD8"` 専用高頻度 PID を判定することを確認します。
    func testExecuteExcludesDeletedVehicleProfileAndFallsBackToSessionModelAndDisplayIdentifier() async throws {
        let storage = LoadSummaryComputationStorageFake()
        let deletedVehicleID = VehicleID()
        let deletedVehicle = VehicleProfile(
            id: deletedVehicleID,
            vin: "JF1ZC6A11G9000123",
            name: "Deleted ZC6",
            updatedAt: Date(timeIntervalSince1970: 100),
            deletedAt: Date(timeIntervalSince1970: 200),
            modelCode: "ZC6"
        )
        let zc6HighDef = makeHighFrequencyDefinition(pid: 0x1001, modelCode: "ZC6", nameKey: "zc6.pid")
        let zd8HighDef1 = makeHighFrequencyDefinition(pid: 0x1002, modelCode: "ZD8", nameKey: "zd8.pid.1")
        let zd8HighDef2 = makeHighFrequencyDefinition(pid: 0x1003, modelCode: "ZD8", nameKey: "zd8.pid.2")

        let vehicleRepo = LoadSummaryVehicleRepositoryFake(vehicles: [deletedVehicle])
        let defRepo = StubOBDPIDDefinitionRepository(definitions: [zc6HighDef, zd8HighDef1, zd8HighDef2])
        let useCase = ComputeConnectionSessionAcquisitionLoadSummaryUseCase(
            sessionRepository: storage,
            rawLogRepository: storage,
            definitionRepository: defRepo,
            vehicleRepository: vehicleRepo
        )

        // パターン1: distanceSourceModelCode へのフォールバック（ZC6:1件 vs ZD8:2件で非対称にし、墓石誤採用を確実に検出）
        let modelCodeSession = makeSession(
            vehicle: ConnectionSessionVehicle(id: deletedVehicleID, name: "Deleted", displayIdentifier: "NONE"),
            distanceSourceModelCode: "ZD8",
            recordCount: 3
        )
        try storage.save(modelCodeSession)
        storage.rawEntries[modelCodeSession.id] = [
            monotonicEntry(seq: 1, monoNanos: 1_000_000_000, service: 0x22, pid: 0x1001, header: 0x7E0),
            monotonicEntry(seq: 2, monoNanos: 2_000_000_000, service: 0x22, pid: 0x1002, header: 0x7E0),
            monotonicEntry(seq: 3, monoNanos: 3_000_000_000, service: 0x22, pid: 0x1003, header: 0x7E0)
        ]
        let updatedByModelCode = try await useCase.execute(for: modelCodeSession)
        XCTAssertEqual(updatedByModelCode.acquisitionLoadSummary?.highFrequencyPIDCount, 2)

        // パターン2: distanceSourceModelCode が nil のとき vehicle?.displayIdentifier へのフォールバック
        let displayIDSession = makeSession(
            vehicle: ConnectionSessionVehicle(id: deletedVehicleID, name: "Deleted", displayIdentifier: "ZD8"),
            distanceSourceModelCode: nil,
            recordCount: 3
        )
        try storage.save(displayIDSession)
        storage.rawEntries[displayIDSession.id] = [
            monotonicEntry(seq: 1, monoNanos: 1_000_000_000, service: 0x22, pid: 0x1001, header: 0x7E0),
            monotonicEntry(seq: 2, monoNanos: 2_000_000_000, service: 0x22, pid: 0x1002, header: 0x7E0),
            monotonicEntry(seq: 3, monoNanos: 3_000_000_000, service: 0x22, pid: 0x1003, header: 0x7E0)
        ]
        let updatedByDisplayID = try await useCase.execute(for: displayIDSession)
        XCTAssertEqual(updatedByDisplayID.acquisitionLoadSummary?.highFrequencyPIDCount, 2)
    }

    /// Raw ログのページング途中（2 ページ目以降）でタスクがキャンセルされた場合に `CancellationError` を伝播し保存しないことを検証します。
    ///
    /// 責務: 1 ページ目完了後の `cursor == 2` 読取でキャンセルされたとき後続ページ読取・保存へ進まないことを確認します。
    func testExecutePropagatesCancellationDuringSecondPagedRead() async throws {
        let storage = LoadSummaryComputationStorageFake()
        let session = makeSession(vehicle: nil, distanceSourceModelCode: nil, recordCount: 5)
        try storage.save(session)
        storage.rawEntries[session.id] = (1...5).map { idx in
            monotonicEntry(
                seq: Int64(idx),
                monoNanos: UInt64(idx) * 1_000_000_000,
                service: 0x01,
                pid: 0x0C
            )
        }

        let useCase = ComputeConnectionSessionAcquisitionLoadSummaryUseCase(
            sessionRepository: storage,
            rawLogRepository: storage,
            definitionRepository: StubOBDPIDDefinitionRepository(definitions: []),
            batchSize: 2
        )

        var runningTask: Task<ConnectionSession, Error>?
        storage.onPagedRead = { _, cursor in
            if cursor == 2 {
                runningTask?.cancel()
            }
        }

        let task = Task { @MainActor in
            try await useCase.execute(for: session)
        }
        runningTask = task

        do {
            _ = try await task.value
            XCTFail("2 ページ目読取中のキャンセルは CancellationError を送出すべきです")
        } catch is CancellationError {
            XCTAssertEqual(storage.pagedCursors, [nil, 2])
            XCTAssertEqual(storage.saveAttemptCount, 0)
        }
    }

    /// 検証用の車種専用高頻度 PID 定義を生成します。
    ///
    /// 責務: 型式フォールバック判定で高頻度カウントの差を検出できるテスト定義を返します。
    private func makeHighFrequencyDefinition(pid: UInt16, modelCode: String, nameKey: String) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: 0x22,
            pid: pid,
            header: 0x7E0,
            vehicleModelCode: modelCode,
            nameKey: nameKey,
            requiredByteCount: 1,
            formula: "A",
            unit: "u",
            minimumValue: 0,
            maximumValue: 255,
            pollingTier: .high,
            sourceURI: "https://example.com",
            revision: 1
        )
    }

    /// テスト用の終了済み・ローカルRaw保持あり接続セッションを生成します。
    ///
    /// 責務: 遅延負荷推定の実行条件を満たすセッション構造体を組み立てます。
    private func makeSession(
        vehicle: ConnectionSessionVehicle?,
        distanceSourceModelCode: String?,
        recordCount: Int64
    ) -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            vehicle: vehicle
        )
        session.endedAt = Date(timeIntervalSince1970: 300)
        session.endReason = .userDisconnected
        session.distanceSourceModelCode = distanceSourceModelCode
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: recordCount,
            byteCount: recordCount * 2,
            localState: .available,
            cloudState: .notUploaded,
            manifestDigest: nil,
            macImportReceipt: nil,
            lastAccessedAt: nil
        )
        return session
    }

    /// モノトニック時刻付きのテスト用 Raw ログエントリを生成します。
    ///
    /// 責務: ページングおよび車両型式別高頻度 PID 判定に用いる Raw エントリを構成します。
    private func monotonicEntry(
        seq: Int64,
        monoNanos: UInt64,
        service: UInt8,
        pid: UInt16,
        header: UInt16? = nil
    ) -> ConnectionSessionRawLogEntry {
        ConnectionSessionRawLogEntry(
            sequence: seq,
            observedAt: Date(timeIntervalSince1970: TimeInterval(seq)),
            batchElapsedNanoseconds: 1_000_000_000,
            service: service,
            pid: pid,
            header: header,
            payload: [0x01],
            monotonicNanoseconds: monoNanos,
            segmentOrdinal: 0
        )
    }
}
