import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SessionLogAnalysisModel` のアカウントスコープ管理・読込/取得確認/失敗遷移・世代不一致破棄を検証します。
@MainActor
final class SessionLogAnalysisModelTests: XCTestCase {
    /// 待機の上限回数です。実時間は待たずに `Task.yield()` で完了を待ちます。
    private static let maximumYields = 2_000

    /// アカウント未設定時・`nil` 設定時・空文字正規化後はセッション選択とダウンロード確認が無視されることを検証します。
    ///
    /// 責務: `accountIdentifier == nil` の状態で `.sessionSelected`（ローカル/.removed）と `.downloadConfirmed` が拒否され、状態が変わらないことを確認します。
    func testSelectionAndDownloadConfirmedAreIgnoredWithoutAccount() async throws {
        let local = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let transferRepo = ScriptedSessionLogTransferRepository()
        let model = makeModel(local: local, transferRepository: transferRepo)
        let localSession = makeSession(account: "account-a", localState: .available)
        let removedSession = makeSession(account: "account-a", localState: .removed)

        model.send(.sessionSelected(localSession))
        model.send(.sessionSelected(removedSession))
        model.send(.downloadConfirmed)
        await settle()

        XCTAssertEqual(model.state, SessionLogAnalysisState())
        XCTAssertEqual(transferRepo.downloadCallCount, 0)

        model.send(.accountIdentifierChanged("account-a"))
        model.send(.accountIdentifierChanged(""))
        model.send(.sessionSelected(localSession))
        await settle()

        XCTAssertEqual(model.state, SessionLogAnalysisState())
    }

    /// 通常のローカル Raw ログ読み込みが `.loading` → `.loaded` へ遷移し、時系列と可視化結果を構築することを検証します。
    ///
    /// 責務: `beginLoading` 分割後の `runLoading` / `prepareRawLogIfNeeded` / `decodeSessionTimeline` / `applyVisualization` の正常経路を確認します。
    func testLocalSessionLoadsTimelineAndVisualization() async throws {
        let local = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let activeSession = ConnectionSession(accountIdentifier: "account-a", startedAt: Date(timeIntervalSince1970: 100))
        try local.save(activeSession)
        let appender = GRDBConnectionSessionRawLogTestAppender(queue: local.databaseQueue)
        try appender.append(
            OBDRawResponseObservation(
                observedAt: Date(timeIntervalSince1970: 101),
                batchElapsedNanoseconds: 1_000,
                request: OBDPIDRequest(service: 0x01, pid: 0x0C),
                payload: [0x1A, 0xF8]
            ),
            to: activeSession.id
        )
        var endedSession = activeSession
        endedSession.endedAt = Date(timeIntervalSince1970: 110)
        endedSession.endReason = .userDisconnected
        try local.save(endedSession)
        let session = try XCTUnwrap(local.sessions(for: "account-a").first)
        let rpmDefinition = OBDPIDDefinition(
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
        let model = makeModel(local: local, definitions: [rpmDefinition])
        model.send(.accountIdentifierChanged("account-a"))

        model.send(.sessionSelected(session))
        await assertWaitUntil("解析読込が完了しませんでした。") { model.state.phase == .loaded }

        XCTAssertEqual(model.state.sessionID, session.id)
        XCTAssertEqual(model.state.totalSampleCount, 1)
        XCTAssertEqual(model.state.decodedSampleCount, 1)
        XCTAssertEqual(model.state.timeline.count, 1)
        XCTAssertEqual(try XCTUnwrap(model.state.timeline.first?.value), 1726.0, accuracy: 0.01)
        XCTAssertFalse(model.state.pidSeries.isEmpty)
        XCTAssertNil(model.state.failureKey)
    }

    /// 同じセッションを再度選択しても読込中は重複起動せず、`.failed` 時のみ再読込できることを検証します。
    ///
    /// 責務: `state.sessionID != session.id || state.phase == .failed` の分岐と失敗後の再試行を確認します。
    func testLoadingFailureAllowsRetryWhenSameSessionIsSelectedAgain() async throws {
        let rawRepo = ScriptedSessionLogRawRepository()
        rawRepo.entryCountError = ConnectionSessionRepositoryError.unavailable
        let model = SessionLogAnalysisModel(
            state: .init(),
            decodeTimeline: DecodeSessionLogTimelineUseCase(
                rawLogRepository: rawRepo,
                definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: [])
            )
        )
        let session = makeSession(account: "account-a", localState: .available)
        model.send(.accountIdentifierChanged("account-a"))

        model.send(.sessionSelected(session))
        await assertWaitUntil { model.state.phase == .failed }
        XCTAssertEqual(model.state.failureKey, "analysis.timeline.error.storage")
        let firstCount = rawRepo.entryCountCalls

        rawRepo.entryCountError = nil
        model.send(.sessionSelected(session))
        await assertWaitUntil { model.state.phase == .loaded }

        XCTAssertGreaterThan(rawRepo.entryCountCalls, firstCount)
        XCTAssertEqual(model.state.sessionID, session.id)
    }

    /// 読込中（`.loading`）・取得中（`.downloading`）・読込済み（`.loaded`）の同一セッション再選択では重複起動しないことを検証します。
    ///
    /// 責務: `state.sessionID == session.id && state.phase != .failed` 時に再選択を無視し、再デコードや再ダウンロードが走らないことを確認します。
    func testReselectingSameSessionWhileLoadingLoadedOrDownloadingDoesNotRestart() async throws {
        let rawRepo = ScriptedSessionLogRawRepository()
        let session = makeSession(account: "account-a", localState: .available)
        rawRepo.entriesBySession[session.id] = [
            makeEntry(sequence: 1, pid: 0x0C, payload: [0x10]),
            makeEntry(sequence: 2, pid: 0x0C, payload: [0x20])
        ]
        let model = SessionLogAnalysisModel(
            state: .init(),
            decodeTimeline: DecodeSessionLogTimelineUseCase(
                rawLogRepository: rawRepo,
                definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: []),
                batchSize: 1
            )
        )
        var reselectedWhileLoading = false
        rawRepo.onEntriesFetch = { _, afterSequence in
            guard afterSequence == 1, !reselectedWhileLoading else { return }
            reselectedWhileLoading = true
            XCTAssertEqual(model.state.phase, .loading)
            model.send(.sessionSelected(session))
        }
        model.send(.accountIdentifierChanged("account-a"))
        model.send(.sessionSelected(session))

        await assertWaitUntil { model.state.phase == .loaded }
        XCTAssertTrue(reselectedWhileLoading)
        XCTAssertEqual(rawRepo.entryCountCalls, 1)

        model.send(.sessionSelected(session))
        await settle()
        XCTAssertEqual(rawRepo.entryCountCalls, 1)
        XCTAssertEqual(model.state.phase, .loaded)

        let local = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let removedSession = makeSession(account: "account-a", localState: .removed)
        try local.importCloudMetadata(ConnectionSessionCloudMetadata(session: removedSession, manifestDigest: "manifest"))
        let transferRepo = ScriptedSessionLogTransferRepository()
        transferRepo.holdsDownload = true
        let downloadModel = makeModel(local: local, transferRepository: transferRepo)
        downloadModel.send(.accountIdentifierChanged("account-a"))
        downloadModel.send(.sessionSelected(removedSession))
        downloadModel.send(.downloadConfirmed)
        await assertWaitUntil { transferRepo.isWaitingDownload }

        downloadModel.send(.sessionSelected(removedSession))
        await settle()
        XCTAssertEqual(downloadModel.state.phase, .downloading)
        XCTAssertEqual(transferRepo.downloadCallCount, 1)
        transferRepo.resumeDownload(with: .failure(ConnectionSessionRepositoryError.unavailable))
        await settle()
    }

    /// `.removed` セッションのダウンロード確認から進捗クランプ更新・デコード完了までを検証します。
    ///
    /// 責務: `.awaitingDownloadConfirmation` → `.downloading` → `.loading` → `.loaded` の状態遷移と進捗境界値を確認します。
    func testDownloadConfirmationStreamsClampedProgressAndLoadsSession() async throws {
        let local = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let session = makeSession(account: "account-a", localState: .removed)
        try local.importCloudMetadata(ConnectionSessionCloudMetadata(session: session, manifestDigest: "manifest"))
        let transfer = VerifiedConnectionSessionTransfer(
            package: ConnectionSessionTransferPackage(session: session, entries: [makeEntry(sequence: 0, pid: 0x0C, payload: [0x1A, 0xF8])]),
            manifestDigest: "manifest"
        )
        let transferRepo = ScriptedSessionLogTransferRepository()
        transferRepo.holdsDownload = true
        let model = makeModel(local: local, transferRepository: transferRepo)
        model.send(.accountIdentifierChanged("account-a"))

        model.send(.sessionSelected(session))
        XCTAssertEqual(model.state.phase, .awaitingDownloadConfirmation)
        XCTAssertEqual(model.state.downloadPrompt?.sessionID, session.id)

        model.send(.downloadConfirmed)
        XCTAssertEqual(model.state.phase, .downloading)
        XCTAssertEqual(model.state.downloadProgress, 0)
        await assertWaitUntil { transferRepo.isWaitingDownload }

        transferRepo.emitProgress(-0.2)
        XCTAssertEqual(model.state.downloadProgress, 0)
        transferRepo.emitProgress(0.45)
        XCTAssertEqual(model.state.downloadProgress, 0.45)
        transferRepo.emitProgress(1.8)
        XCTAssertEqual(model.state.downloadProgress, 1)

        transferRepo.resumeDownload(with: .success(transfer))
        await assertWaitUntil { model.state.phase == .loaded }
        XCTAssertNil(model.state.downloadPrompt)
        XCTAssertNil(model.state.downloadProgress)
        XCTAssertEqual(model.state.timeline.count, 1)
    }

    /// アカウント切替で保留中ダウンロードセッションと進行中タスク・全解析状態が初期化され、同一識別子再送では消えないことを検証します。
    ///
    /// 責務: `.accountIdentifierChanged` 時の `pendingDownloadSession` 破棄・全状態リセット・同値ガードを確認します。
    func testAccountChangeResetsPendingDownloadAndLoadedStateWhileSameIdentifierKeepsState() async throws {
        let local = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let transferRepo = ScriptedSessionLogTransferRepository()
        let model = makeModel(local: local, transferRepository: transferRepo)
        let removedSession = makeSession(account: "account-a", localState: .removed)

        model.send(.accountIdentifierChanged("account-a"))
        model.send(.sessionSelected(removedSession))
        XCTAssertEqual(model.state.phase, .awaitingDownloadConfirmation)

        model.send(.accountIdentifierChanged("account-a"))
        XCTAssertEqual(model.state.phase, .awaitingDownloadConfirmation)
        XCTAssertEqual(model.state.sessionID, removedSession.id)

        model.send(.accountIdentifierChanged("account-b"))
        XCTAssertEqual(model.state, SessionLogAnalysisState())

        model.send(.downloadConfirmed)
        await settle()
        XCTAssertEqual(model.state, SessionLogAnalysisState())
        XCTAssertEqual(transferRepo.downloadCallCount, 0)
    }

    /// 旧アカウントで進行中だった Raw ダウンロードの遅延進捗・遅延完了・遅延エラーが新アカウント状態を汚染しないことを検証します。
    ///
    /// 責務: `prepareRawLog` のコールバックおよび `await` 後の世代検証が旧世代の進捗と結果を破棄することを確認します。
    func testStalePrepareRawLogCallbacksAndErrorsDoNotPolluteNewAccount() async throws {
        let cases: [Result<VerifiedConnectionSessionTransfer, Error>] = [
            .failure(ConnectionSessionRepositoryError.unavailable),
            .success(makeTransfer(account: "account-a"))
        ]
        for outcome in cases {
            let local = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
            let oldSession = makeSession(account: "account-a", localState: .removed)
            let newSession = makeSession(account: "account-b", localState: .available)
            try local.importCloudMetadata(ConnectionSessionCloudMetadata(session: oldSession, manifestDigest: "m-old"))
            try local.save(newSession)
            let transferRepo = ScriptedSessionLogTransferRepository()
            transferRepo.holdsDownload = true
            let model = makeModel(local: local, transferRepository: transferRepo)

            model.send(.accountIdentifierChanged("account-a"))
            model.send(.sessionSelected(oldSession))
            model.send(.downloadConfirmed)
            await assertWaitUntil { transferRepo.isWaitingDownload }

            model.send(.accountIdentifierChanged("account-b"))
            model.send(.sessionSelected(newSession))
            await assertWaitUntil { model.state.phase == .loaded }
            let newStateBeforeStale = model.state

            transferRepo.emitProgress(0.75)
            XCTAssertEqual(model.state, newStateBeforeStale)

            switch outcome {
            case let .success(transfer):
                let matched = VerifiedConnectionSessionTransfer(
                    package: ConnectionSessionTransferPackage(session: oldSession, entries: transfer.package.entries),
                    manifestDigest: "m-old"
                )
                transferRepo.resumeDownload(with: .success(matched))
            case let .failure(error):
                transferRepo.resumeDownload(with: .failure(error))
            }
            await settle()

            XCTAssertEqual(model.state, newStateBeforeStale)
            XCTAssertEqual(model.state.sessionID, newSession.id)
            XCTAssertNil(model.state.failureKey)
        }
    }

    /// 旧アカウントで進行中だったデコード結果やバッチ・エラーがアカウント切替後の新状態を汚染しないことを検証します。
    ///
    /// 責務: `decodeTimeline` の途中でアカウント切替が発生した場合、旧タスクが返したバッチ結果・エラーがいずれも新状態へ混入しないことを確認します。
    func testStaleDecodeCallbacksAndErrorsDoNotPolluteNewAccount() async throws {
        for shouldThrowOnSecondFetch in [false, true] {
            let rawRepo = ScriptedSessionLogRawRepository()
            let oldSession = makeSession(account: "account-a", localState: .available)
            let newSession = makeSession(account: "account-b", localState: .available)
            rawRepo.entriesBySession[oldSession.id] = [
                makeEntry(sequence: 1, pid: 0x0C, payload: [0x10, 0x20]),
                makeEntry(sequence: 2, pid: 0x0C, payload: [0x30, 0x40])
            ]
            rawRepo.entriesBySession[newSession.id] = [
                makeEntry(sequence: 10, pid: 0x0D, payload: [0x50])
            ]
            let model = SessionLogAnalysisModel(
                state: .init(),
                decodeTimeline: DecodeSessionLogTimelineUseCase(
                    rawLogRepository: rawRepo,
                    definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: []),
                    batchSize: 1
                )
            )
            var didSwitchAccount = false
            rawRepo.onEntriesFetch = { sessionID, afterSequence in
                guard sessionID == oldSession.id, afterSequence == 1, !didSwitchAccount else { return }
                didSwitchAccount = true
                model.send(.accountIdentifierChanged("account-b"))
                if shouldThrowOnSecondFetch {
                    throw ConnectionSessionRepositoryError.unavailable
                }
            }

            model.send(.accountIdentifierChanged("account-a"))
            model.send(.sessionSelected(oldSession))
            await assertWaitUntil { didSwitchAccount }

            XCTAssertEqual(model.state, SessionLogAnalysisState())
            model.send(.sessionSelected(newSession))
            await assertWaitUntil { model.state.phase == .loaded }
            await settle()

            XCTAssertEqual(model.state.sessionID, newSession.id)
            XCTAssertEqual(model.state.timeline.map(\.sequence), [10])
            XCTAssertNil(model.state.failureKey)
        }
    }

    /// `.dismissed` により進行中タスクがキャンセルされ、その直後の旧返却やエラーでも状態が初期値のまま保たれることを検証します。
    ///
    /// 責務: 表示終了操作が `loadTask` を破棄し、進行中の `decodeTimeline` の後続バッチやエラーを無視することを確認します。
    func testDismissCancelsInFlightLoadingAndResetsState() async throws {
        let rawRepo = ScriptedSessionLogRawRepository()
        let session = makeSession(account: "account-a", localState: .available)
        rawRepo.entriesBySession[session.id] = [
            makeEntry(sequence: 1, pid: 0x0C, payload: [0x10, 0x20]),
            makeEntry(sequence: 2, pid: 0x0C, payload: [0x30, 0x40])
        ]
        let model = SessionLogAnalysisModel(
            state: .init(),
            decodeTimeline: DecodeSessionLogTimelineUseCase(
                rawLogRepository: rawRepo,
                definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: []),
                batchSize: 1
            )
        )
        var didDismiss = false
        rawRepo.onEntriesFetch = { _, afterSequence in
            guard afterSequence == 1, !didDismiss else { return }
            didDismiss = true
            model.send(.dismissed)
            throw ConnectionSessionRepositoryError.unavailable
        }

        model.send(.accountIdentifierChanged("account-a"))
        model.send(.sessionSelected(session))
        await assertWaitUntil { didDismiss }
        await settle()

        XCTAssertEqual(model.state, SessionLogAnalysisState())
    }

    private func makeModel(
        local: GRDBConnectionSessionRepository,
        definitions: [OBDPIDDefinition] = [],
        transferRepository: ScriptedSessionLogTransferRepository? = nil
    ) -> SessionLogAnalysisModel {
        let resolvedTransfer = transferRepository ?? ScriptedSessionLogTransferRepository()
        return SessionLogAnalysisModel(
            state: .init(),
            decodeTimeline: DecodeSessionLogTimelineUseCase(
                rawLogRepository: local,
                definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: definitions)
            ),
            prepareRawLog: PrepareConnectionSessionRawLogUseCase(
                sessionRepository: local,
                rawLogRepository: local,
                transferRepository: resolvedTransfer
            )
        )
    }

    private func makeSession(account: String, localState: ConnectionSessionLocalRawState) -> ConnectionSession {
        var session = ConnectionSession(accountIdentifier: account, startedAt: Date(timeIntervalSince1970: 100))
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

    private func makeTransfer(account: String) -> VerifiedConnectionSessionTransfer {
        let session = makeSession(account: account, localState: .removed)
        let entry = makeEntry(sequence: 0, pid: 0x0C, payload: [0x1A, 0xF8])
        return VerifiedConnectionSessionTransfer(
            package: ConnectionSessionTransferPackage(session: session, entries: [entry]),
            manifestDigest: "manifest"
        )
    }

    private func assertWaitUntil(
        _ message: String = "条件待機がタイムアウトしました。",
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: () -> Bool
    ) async {
        for _ in 0..<Self.maximumYields {
            if condition() { return }
            await Task.yield()
        }
        XCTAssertTrue(condition(), message, file: file, line: line)
    }

    private func settle() async {
        for _ in 0..<20 {
            await Task.yield()
        }
    }
}
