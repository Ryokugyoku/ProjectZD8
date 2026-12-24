import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SessionLogAnalysisModel` の途中失敗・再試行・世代競合・ID 照合付きクリーンアップ・完了待機を検証します。
@MainActor
final class SessionLogAnalysisModelRetryTests: XCTestCase {
    /// 1 バッチ目失敗（`timeline.isEmpty`）で `.failed` とストレージエラーキーになることを検証します。
    ///
    /// 責務: 1 件も読み込めずに失敗した場合に `analysis.timeline.error.storage` が設定され、時系列が空であることを確認します。
    func testFirstBatchFailureSetsStorageErrorWithoutTimeline() async {
        let rawRepo = ScriptedSessionLogRawRepository()
        let session = makeSession(localState: .available)
        rawRepo.entriesBySession[session.id] = [makeEntry(sequence: 1, pid: 0x0C, payload: [0x1A, 0xF8])]
        rawRepo.onEntriesFetch = { _, _ in
            throw ConnectionSessionRepositoryError.unavailable
        }
        let model = makeModel(rawRepo: rawRepo)
        model.send(.accountIdentifierChanged("account-a"))

        model.send(.sessionSelected(session))
        await model.waitUntilIdle()

        XCTAssertEqual(model.state.phase, .failed)
        XCTAssertEqual(model.state.failureKey, "analysis.timeline.error.storage")
        XCTAssertTrue(model.state.timeline.isEmpty)
        XCTAssertTrue(model.state.pidSeries.isEmpty)
    }

    /// 2 バッチ目以降の途中失敗で `.partial` キーと読込済み時系列を保持し、空グラフ化しないことを検証します。
    ///
    /// 責務: 途中失敗時に `analysis.timeline.error.partial` が設定され、可視化配列が空のまま `.failed` になることを確認します。
    func testSecondBatchFailureSetsPartialErrorAndPreservesTimeline() async {
        let rawRepo = ScriptedSessionLogRawRepository()
        let session = makeSession(localState: .available)
        rawRepo.entriesBySession[session.id] = [
            makeEntry(sequence: 1, pid: 0x0C, payload: [0x1A, 0xF8]),
            makeEntry(sequence: 2, pid: 0x7F, payload: [0x01]),
            makeEntry(sequence: 3, pid: 0x0C, payload: [0x20, 0x00])
        ]
        rawRepo.onEntriesFetch = { _, afterSequence in
            if afterSequence == 2 {
                throw ConnectionSessionRepositoryError.unavailable
            }
        }
        let model = makeModel(rawRepo: rawRepo, definitions: [rpmDefinition()], batchSize: 2)
        model.send(.accountIdentifierChanged("account-a"))

        model.send(.sessionSelected(session))
        await model.waitUntilIdle()

        XCTAssertEqual(model.state.phase, .failed)
        XCTAssertEqual(model.state.failureKey, "analysis.timeline.error.partial")
        XCTAssertEqual(model.state.totalSampleCount, 3)
        XCTAssertEqual(model.state.timeline.count, 2)
        XCTAssertEqual(model.state.decodedSampleCount, 1)
        XCTAssertTrue(model.state.pidSeries.isEmpty)
        XCTAssertTrue(model.state.componentInsights.isEmpty)
        XCTAssertTrue(model.state.relationships.isEmpty)
        XCTAssertEqual(model.state.performanceSummary, .empty)
    }

    /// ローカル途中失敗後の `.retryRequested` で状態リセット後に最初から再読込成功することを検証します。
    ///
    /// 責務: `.retryRequested` が部分時系列をリセットして再取得し、`rawLogRestored` を発火せずに `.loaded` へ遷移することを確認します。
    func testRetryAfterLocalPartialFailureReloadsFromScratchAndSucceeds() async {
        let rawRepo = ScriptedSessionLogRawRepository()
        let session = makeSession(localState: .available)
        rawRepo.entriesBySession[session.id] = [
            makeEntry(sequence: 1, pid: 0x0C, payload: [0x1A, 0xF8]),
            makeEntry(sequence: 2, pid: 0x0C, payload: [0x20, 0x00])
        ]
        var shouldFailSecondBatch = true
        rawRepo.onEntriesFetch = { _, afterSequence in
            if shouldFailSecondBatch, afterSequence == 1 {
                throw ConnectionSessionRepositoryError.unavailable
            }
        }
        var restoredCalls = 0
        let model = makeModel(
            rawRepo: rawRepo,
            definitions: [rpmDefinition()],
            batchSize: 1,
            rawLogRestored: { restoredCalls += 1 }
        )
        model.send(.accountIdentifierChanged("account-a"))

        model.send(.sessionSelected(session))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.phase, .failed)
        XCTAssertEqual(model.state.timeline.count, 1)

        shouldFailSecondBatch = false
        model.send(.retryRequested)
        XCTAssertEqual(model.state.phase, .loading)
        XCTAssertTrue(model.state.timeline.isEmpty)

        await model.waitUntilIdle()
        XCTAssertEqual(model.state.phase, .loaded)
        XCTAssertNil(model.state.failureKey)
        XCTAssertEqual(model.state.timeline.count, 2)
        XCTAssertEqual(model.state.pidSeries.count, 1)
        XCTAssertEqual(restoredCalls, 0)
    }

    /// `.removed` のダウンロード失敗後に `.retryRequested` すると再ダウンロード経路で復元・成功することを検証します。
    ///
    /// 責務: `needsDownloadOnRetry == true` が維持され、再試行で `.downloading` からやり直して `rawLogRestored` が呼ばれることを確認します。
    func testRetryAfterDownloadFailureUsesDownloadPathAndRestoresRawLog() async throws {
        let local = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let session = makeSession(localState: .removed)
        try local.importCloudMetadata(ConnectionSessionCloudMetadata(session: session, manifestDigest: "manifest"))
        let transferRepo = ScriptedSessionLogTransferRepository()
        let rawRepo = ScriptedSessionLogRawRepository()
        rawRepo.entriesBySession[session.id] = [makeEntry(sequence: 1, pid: 0x0C, payload: [0x1A, 0xF8])]
        var restoredCalls = 0
        let prepare = PrepareConnectionSessionRawLogUseCase(
            sessionRepository: local,
            rawLogRepository: rawRepo,
            transferRepository: transferRepo
        )
        let model = SessionLogAnalysisModel(
            state: .init(),
            decodeTimeline: DecodeSessionLogTimelineUseCase(
                rawLogRepository: rawRepo,
                definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: [rpmDefinition()])
            ),
            prepareRawLog: prepare,
            rawLogRestored: { restoredCalls += 1 }
        )
        model.send(.accountIdentifierChanged("account-a"))
        model.send(.sessionSelected(session))
        model.send(.downloadConfirmed)
        await model.waitUntilIdle()

        XCTAssertEqual(model.state.phase, .failed)
        XCTAssertEqual(model.state.failureKey, "analysis.timeline.error.storage")
        XCTAssertEqual(transferRepo.downloadCallCount, 1)
        XCTAssertEqual(restoredCalls, 0)

        transferRepo.holdsDownload = true
        model.send(.retryRequested)
        XCTAssertEqual(model.state.phase, .downloading)
        await LocationRecordingBoundedWaiter.waitUntil("waiting download") { transferRepo.isWaitingDownload }
        transferRepo.resumeDownload(with: .success(makeTransfer(for: session)))
        await model.waitUntilIdle()

        XCTAssertEqual(model.state.phase, .loaded)
        XCTAssertEqual(transferRepo.downloadCallCount, 2)
        XCTAssertEqual(restoredCalls, 1)
    }

    /// ダウンロード成功後にデコード途中失敗した場合、再試行で再ダウンロードをスキップすることを検証します。
    ///
    /// 責務: `prepareRawLog` 完了時点で `needsDownloadOnRetry = false` と `rawLogRestored` 発火が行われることを確認します。
    func testRetryAfterDownloadSucceededThenDecodeFailedSkipsRedownload() async throws {
        let local = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let session = makeSession(localState: .removed)
        try local.importCloudMetadata(ConnectionSessionCloudMetadata(session: session, manifestDigest: "manifest"))
        let transferRepo = ScriptedSessionLogTransferRepository()
        transferRepo.holdsDownload = true
        let rawRepo = FaultInjectingRawLogRepository(base: local)
        var shouldFailSecondBatch = true
        rawRepo.onEntriesFetch = { _, afterSequence in
            if shouldFailSecondBatch, afterSequence == 0 {
                throw ConnectionSessionRepositoryError.unavailable
            }
        }
        var restoredCalls = 0
        let model = SessionLogAnalysisModel(
            state: .init(),
            decodeTimeline: DecodeSessionLogTimelineUseCase(
                rawLogRepository: rawRepo,
                definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: [rpmDefinition()]),
                batchSize: 1
            ),
            prepareRawLog: PrepareConnectionSessionRawLogUseCase(
                sessionRepository: local,
                rawLogRepository: rawRepo,
                transferRepository: transferRepo
            ),
            rawLogRestored: { restoredCalls += 1 }
        )
        model.send(.accountIdentifierChanged("account-a"))
        model.send(.sessionSelected(session))
        model.send(.downloadConfirmed)
        await LocationRecordingBoundedWaiter.waitUntil("waiting download") { transferRepo.isWaitingDownload }
        let entries = [
            makeEntry(sequence: 0, pid: 0x0C, payload: [0x1A, 0xF8]),
            makeEntry(sequence: 1, pid: 0x0C, payload: [0x20, 0x00])
        ]
        transferRepo.resumeDownload(with: .success(makeTransfer(for: session, entries: entries)))
        await model.waitUntilIdle()

        XCTAssertEqual(model.state.phase, .failed)
        XCTAssertEqual(model.state.failureKey, "analysis.timeline.error.partial")
        XCTAssertEqual(restoredCalls, 1)
        XCTAssertEqual(transferRepo.downloadCallCount, 1)

        shouldFailSecondBatch = false
        model.send(.retryRequested)
        XCTAssertEqual(model.state.phase, .loading)
        await model.waitUntilIdle()

        XCTAssertEqual(model.state.phase, .loaded)
        XCTAssertEqual(model.state.timeline.count, 2)
        XCTAssertEqual(transferRepo.downloadCallCount, 1)
        XCTAssertEqual(restoredCalls, 1)
    }

    /// `.failed` 以外の段階での `.retryRequested` 無視と、`.downloadCancelled` の有効範囲を検証します。
    ///
    /// 責務: `.idle` / `.awaitingDownloadConfirmation` / `.loaded` 中の `.retryRequested` 無視、および `.downloadCancelled` の動作を確認します。
    func testRetryIgnoredOutsideFailedAndDownloadCancelledBehavior() async {
        let rawRepo = ScriptedSessionLogRawRepository()
        let availableSession = makeSession(localState: .available)
        let removedSession = makeSession(localState: .removed)
        rawRepo.entriesBySession[availableSession.id] = [makeEntry(sequence: 1, pid: 0x0C, payload: [0x1A, 0xF8])]
        let model = makeModel(rawRepo: rawRepo)
        model.send(.accountIdentifierChanged("account-a"))

        model.send(.retryRequested)
        XCTAssertEqual(model.state, SessionLogAnalysisState())

        model.send(.sessionSelected(removedSession))
        XCTAssertEqual(model.state.phase, .awaitingDownloadConfirmation)
        model.send(.retryRequested)
        XCTAssertEqual(model.state.phase, .awaitingDownloadConfirmation)

        model.send(.downloadCancelled)
        XCTAssertEqual(model.state, SessionLogAnalysisState())

        model.send(.sessionSelected(availableSession))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.phase, .loaded)

        model.send(.downloadCancelled)
        model.send(.retryRequested)
        await LocationRecordingBoundedWaiter.settle()
        XCTAssertEqual(model.state.phase, .loaded)
        XCTAssertEqual(rawRepo.entryCountCalls, 1)
    }

    /// 同一アカウント内で新セッション読込へ切り替えた際、旧タスクの遅延エラー・バッチが新状態を汚染しないことを検証します。
    ///
    /// 責務: `loadGeneration` による旧読込結果の破棄を確認します。
    func testLoadGenerationGuardsStaleCallbacksAndErrorsInSameAccount() async {
        let rawRepo = ScriptedSessionLogRawRepository()
        let oldSession = makeSession(localState: .available)
        let newSession = makeSession(localState: .available)
        rawRepo.entriesBySession[oldSession.id] = [
            makeEntry(sequence: 1, pid: 0x0C, payload: [0x10, 0x20]),
            makeEntry(sequence: 2, pid: 0x0C, payload: [0x30, 0x40])
        ]
        rawRepo.entriesBySession[newSession.id] = [
            makeEntry(sequence: 10, pid: 0x0C, payload: [0x1A, 0xF8])
        ]
        let model = makeModel(rawRepo: rawRepo, definitions: [rpmDefinition()], batchSize: 1)
        var switched = false
        rawRepo.onEntriesFetch = { sessionID, afterSequence in
            guard sessionID == oldSession.id, afterSequence == 1, !switched else { return }
            switched = true
            model.send(.sessionSelected(newSession))
            throw ConnectionSessionRepositoryError.unavailable
        }
        model.send(.accountIdentifierChanged("account-a"))

        model.send(.sessionSelected(oldSession))
        await model.waitUntilIdle()

        XCTAssertTrue(switched)
        XCTAssertEqual(model.state.phase, .loaded)
        XCTAssertEqual(model.state.sessionID, newSession.id)
        XCTAssertEqual(model.state.timeline.map(\.sequence), [10])
        XCTAssertNil(model.state.failureKey)
    }

    /// `.sessionHidden` が一致 ID のみクリーンアップし、不一致 ID の遅延離脱を無視することを検証します。
    ///
    /// 責務: 他セッション ID 無視と一致 ID による実行中タスクキャンセル・状態リセットを確認します。
    func testSessionHiddenGuardsBySessionIDAndCancelsInFlightTask() async {
        let rawRepo = ScriptedSessionLogRawRepository()
        let session = makeSession(localState: .available)
        rawRepo.entriesBySession[session.id] = [
            makeEntry(sequence: 1, pid: 0x0C, payload: [0x1A, 0xF8]),
            makeEntry(sequence: 2, pid: 0x0C, payload: [0x20, 0x00])
        ]
        let model = makeModel(rawRepo: rawRepo, batchSize: 1)
        var didHide = false
        rawRepo.onEntriesFetch = { _, afterSequence in
            guard afterSequence == 1, !didHide else { return }
            didHide = true
            model.send(.sessionHidden(ConnectionSessionID()))
            XCTAssertEqual(model.state.sessionID, session.id)
            model.send(.sessionHidden(session.id))
            throw ConnectionSessionRepositoryError.unavailable
        }
        model.send(.accountIdentifierChanged("account-a"))

        model.send(.sessionSelected(session))
        await model.waitUntilIdle()
        await LocationRecordingBoundedWaiter.settle()

        XCTAssertTrue(didHide)
        XCTAssertEqual(model.state, SessionLogAnalysisState())
    }

    /// `waitUntilIdle()` が読込の置換後も最終完了まで待機することを検証します。
    ///
    /// 責務: タスク差し替え時に `waitUntilIdle()` が途中復帰せず、最後のタスク完了まで待つことを確認します。
    func testWaitUntilIdleWaitsForLoadingAndReplacedTask() async {
        let rawRepo = ScriptedSessionLogRawRepository()
        let first = makeSession(localState: .available)
        let second = makeSession(localState: .available)
        rawRepo.entriesBySession[first.id] = [
            makeEntry(sequence: 1, pid: 0x0C, payload: [0x10, 0x00]),
            makeEntry(sequence: 2, pid: 0x0C, payload: [0x11, 0x00])
        ]
        rawRepo.entriesBySession[second.id] = [
            makeEntry(sequence: 9, pid: 0x0C, payload: [0x1A, 0xF8])
        ]
        let model = makeModel(rawRepo: rawRepo, definitions: [rpmDefinition()], batchSize: 1)
        var replaced = false
        rawRepo.onEntriesFetch = { sessionID, afterSequence in
            guard sessionID == first.id, afterSequence == 1, !replaced else { return }
            replaced = true
            model.send(.sessionSelected(second))
        }
        model.send(.accountIdentifierChanged("account-a"))
        model.send(.sessionSelected(first))

        await model.waitUntilIdle()

        XCTAssertEqual(model.state.phase, .loaded)
        XCTAssertEqual(model.state.sessionID, second.id)
        XCTAssertEqual(model.state.timeline.map(\.sequence), [9])
    }

    private func makeModel(
        rawRepo: ScriptedSessionLogRawRepository,
        definitions: [OBDPIDDefinition] = [],
        batchSize: Int = 128,
        rawLogRestored: @escaping @MainActor () -> Void = {}
    ) -> SessionLogAnalysisModel {
        SessionLogAnalysisModel(
            state: .init(),
            decodeTimeline: DecodeSessionLogTimelineUseCase(
                rawLogRepository: rawRepo,
                definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: definitions),
                batchSize: batchSize
            ),
            prepareRawLog: nil,
            rawLogRestored: rawLogRestored
        )
    }

    private func makeSession(localState: ConnectionSessionLocalRawState) -> ConnectionSession {
        var session = ConnectionSession(accountIdentifier: "account-a", startedAt: Date(timeIntervalSince1970: 100))
        session.endedAt = Date(timeIntervalSince1970: 110)
        session.endReason = .userDisconnected
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 1,
            byteCount: 256,
            localState: localState,
            cloudState: .uploaded,
            manifestDigest: localState == .removed ? "manifest" : nil,
            macImportReceipt: nil
        )
        return session
    }

    private func makeEntry(sequence: Int64, pid: UInt8, payload: [UInt8]) -> ConnectionSessionRawLogEntry {
        ConnectionSessionRawLogEntry(
            sequence: sequence,
            observedAt: Date(timeIntervalSince1970: 100 + Double(sequence)),
            batchElapsedNanoseconds: UInt64(sequence),
            service: 0x01,
            pid: UInt16(pid),
            payload: payload
        )
    }

    private func rpmDefinition() -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: 0x01,
            pid: 0x0C,
            nameKey: "pid.rpm",
            requiredByteCount: 2,
            formula: "((A*256)+B)/4",
            unit: "rpm",
            minimumValue: 0,
            maximumValue: 16_383.75,
            sourceURI: "test://rpm",
            revision: 1
        )
    }

    private func makeTransfer(
        for session: ConnectionSession,
        entries: [ConnectionSessionRawLogEntry]? = nil
    ) -> VerifiedConnectionSessionTransfer {
        VerifiedConnectionSessionTransfer(
            package: ConnectionSessionTransferPackage(
                session: session,
                entries: entries ?? [makeEntry(sequence: 0, pid: 0x0C, payload: [0x1A, 0xF8])]
            ),
            manifestDigest: "manifest"
        )
    }
}
