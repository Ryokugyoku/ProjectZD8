import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 走行環境（気象データ）の非ブロック保留再送・一括クラウド同期・重複排除・バッチドレインを検証します。
@MainActor
final class DrivingEnvironmentCloudSyncTests: XCTestCase {
    private var fixture: DrivingEnvironmentUseCaseFixture!

    override func setUp() {
        super.setUp()
        fixture = DrivingEnvironmentUseCaseFixture()
    }

    override func tearDown() {
        fixture.releaseAll()
        fixture = nil
        super.tearDown()
    }

    /// ローカルヒットかつ `pendingRemoteUpload == 1` の `loadSaved` が即座に返却し、追跡タスクで重複なく再送・ドレインします。
    ///
    /// 責務: 描画をブロックせず即 `.available` を返し、WeatherKit 非呼出のままバックグラウンド再送・重複排除・完了および失敗保持を確認します。
    func testLoadSavedLocalHitTriggersNonBlockingDeduplicatedPendingSyncAndDrainsOnCancel() async throws {
        let sessionID = ConnectionSessionID()
        let snapshot = try fixture.makeSnapshot(sessionID: sessionID)
        fixture.repository.seed(snapshot, isPendingRemoteUpload: true)
        fixture.remoteStore.saveGate.hold()
        let useCase = fixture.makeLoadUseCase()

        async let first = useCase.loadSaved(
            sessionID: sessionID,
            accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        async let second = useCase.loadSaved(
            sessionID: sessionID,
            accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        let (result1, result2) = await (first, second)
        XCTAssertEqual(result1, .available(snapshot))
        XCTAssertEqual(result2, .available(snapshot))
        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 0)

        await LocationRecordingBoundedWaiter.waitUntil("保留再送が保存ゲートへ到達") {
            self.fixture.remoteStore.saveGate.waitingCount == 1
        }
        await LocationRecordingBoundedWaiter.settle(polls: 5)
        XCTAssertEqual(fixture.remoteStore.saveGate.waitingCount, 1)

        fixture.remoteStore.saveGate.releaseAll()
        await LocationRecordingBoundedWaiter.waitUntil("保留再送完了でフラグ解除") {
            self.fixture.repository.storedEntry(
                sessionID: sessionID,
                accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
            )?.isPendingRemoteUpload == false
        }
        XCTAssertEqual(fixture.remoteStore.savedSnapshots, [snapshot])

        // 失敗時のローカル保持と cancelWork による確実なドレイン
        let failingID = ConnectionSessionID()
        let failingSnapshot = try fixture.makeSnapshot(sessionID: failingID)
        fixture.repository.seed(failingSnapshot, isPendingRemoteUpload: true)
        fixture.remoteStore.saveError = DrivingEnvironmentError.remoteStoreFailed
        fixture.remoteStore.saveGate.hold(holdDrainOnCancel: true)

        let hit = await useCase.loadSaved(
            sessionID: failingID,
            accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        XCTAssertEqual(hit, .available(failingSnapshot))
        await LocationRecordingBoundedWaiter.waitUntil("2件目の保留再送が保存ゲートへ到達") {
            self.fixture.remoteStore.saveGate.waitingCount == 1
        }

        var drainDone = false
        let drainTask = Task { @MainActor in
            await useCase.cancelWork(for: DrivingEnvironmentUseCaseFixture.defaultAccount)
            drainDone = true
        }
        await LocationRecordingBoundedWaiter.waitUntil("保留再送ドレイン到達") {
            self.fixture.remoteStore.saveGate.drainWaitingCount == 1
        }
        XCTAssertFalse(drainDone)
        fixture.remoteStore.saveGate.releaseDrain()
        await drainTask.value
        XCTAssertTrue(drainDone)
        XCTAssertEqual(
            fixture.repository.storedEntry(
                sessionID: failingID,
                accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
            )?.isPendingRemoteUpload,
            true
        )
    }

    /// `restoreRemoteIfMissing` は削除墓石を再照会せず、ローカル既取得・ストレージ不可・遠隔復元・未存在・無効アカウントを返します。
    ///
    /// 責務: N+1 墓石照会なしでの各分岐戻り値を確認します。
    func testRestoreRemoteIfMissingBranchesWithoutTombstoneLookup() async throws {
        var deletionLookupCount = 0
        fixture.deletionPort.onDeletedLookup = { deletionLookupCount += 1 }
        let useCase = fixture.makeFetchUseCase()

        let invalid = await useCase.restoreRemoteIfMissing(sessionID: ConnectionSessionID(), accountIdentifier: " ")
        XCTAssertEqual(invalid, .unavailable(.sessionNotFound))

        let localID = ConnectionSessionID()
        let localSnapshot = try fixture.makeSnapshot(sessionID: localID)
        fixture.repository.seed(localSnapshot, isPendingRemoteUpload: false)
        let localResult = await useCase.restoreRemoteIfMissing(
            sessionID: localID,
            accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        XCTAssertEqual(localResult, .available(localSnapshot))

        let remoteID = ConnectionSessionID()
        let remoteSnapshot = try fixture.makeSnapshot(sessionID: remoteID)
        fixture.remoteStore.seed(remoteSnapshot)
        let remoteResult = await useCase.restoreRemoteIfMissing(
            sessionID: remoteID,
            accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        XCTAssertEqual(remoteResult, .available(remoteSnapshot))
        XCTAssertEqual(
            fixture.repository.storedEntry(
                sessionID: remoteID,
                accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
            )?.isPendingRemoteUpload,
            false
        )

        let missingID = ConnectionSessionID()
        let missingResult = await useCase.restoreRemoteIfMissing(
            sessionID: missingID,
            accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        XCTAssertEqual(missingResult, .unavailable(.notFetchedYet))

        fixture.repository.snapshotLookupError = DrivingEnvironmentError.persistenceUnavailable
        let storageErrorResult = await useCase.restoreRemoteIfMissing(
            sessionID: missingID,
            accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        XCTAssertEqual(storageErrorResult, .unavailable(.storageUnavailable))
        XCTAssertEqual(deletionLookupCount, 0)
    }

    /// `synchronizeCloudSnapshots` は自動気象取得 OFF でも保留再送と差分並列ダウンロードを行い、墓石を除外して WeatherKit を呼びません。
    ///
    /// 責務: 保留再送・`remoteSessionIDs ∩ endedSessionIDsWithoutSnapshot` ダウンロード・墓石削除と除外・N+1 回避を確認します。
    func testSynchronizeCloudSnapshotsSyncsPendingAndDownloadsMissingWithoutWeatherKit() async throws {
        fixture.settingsPort.setDefaultEnabled(false)
        let pendingID = ConnectionSessionID()
        let deletedID = ConnectionSessionID()
        let downloadID1 = ConnectionSessionID()
        let downloadID2 = ConnectionSessionID()
        let localOnlyMissingID = ConnectionSessionID()

        let pendingSnapshot = try fixture.makeSnapshot(sessionID: pendingID, temperatureCelsius: 15)
        let deletedSnapshot = try fixture.makeSnapshot(sessionID: deletedID, temperatureCelsius: 16)
        let remoteSnapshot1 = try fixture.makeSnapshot(sessionID: downloadID1, temperatureCelsius: 21)
        let remoteSnapshot2 = try fixture.makeSnapshot(sessionID: downloadID2, temperatureCelsius: 22)

        fixture.repository.seed(pendingSnapshot, isPendingRemoteUpload: true)
        fixture.repository.seed(deletedSnapshot, isPendingRemoteUpload: true)
        fixture.remoteStore.seed(remoteSnapshot1)
        fixture.remoteStore.seed(remoteSnapshot2)
        fixture.remoteStore.seed(deletedSnapshot)
        fixture.deletionPort.setDeletedSessionIDs([deletedID], for: DrivingEnvironmentUseCaseFixture.defaultAccount)
        fixture.repository.setEndedSessionIDsWithoutSnapshot(
            [downloadID1, downloadID2, deletedID, localOnlyMissingID],
            for: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        var deletionLookupCount = 0
        fixture.deletionPort.onDeletedLookup = { deletionLookupCount += 1 }

        let useCase = fixture.makeLoadUseCase()
        let outcome = try await useCase.synchronizeCloudSnapshots(
            for: DrivingEnvironmentUseCaseFixture.defaultAccount
        )

        XCTAssertEqual(outcome.downloadedCount, 2)
        XCTAssertNil(outcome.firstError)
        XCTAssertEqual(deletionLookupCount, 1)
        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 0)
        XCTAssertEqual(
            fixture.remoteStore.storedSnapshot(
                sessionID: pendingID,
                accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
            ),
            pendingSnapshot
        )
        XCTAssertNil(
            fixture.repository.storedEntry(
                sessionID: deletedID,
                accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
            )
        )
        XCTAssertEqual(
            fixture.repository.storedEntry(
                sessionID: downloadID1,
                accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
            )?.snapshot,
            remoteSnapshot1
        )
        XCTAssertEqual(
            fixture.repository.storedEntry(
                sessionID: downloadID2,
                accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
            )?.snapshot,
            remoteSnapshot2
        )
    }

    /// 保留再送や一部ダウンロードが失敗しても残りを継続し、最初のエラーと成功ダウンロード件数を返します。
    ///
    /// 責務: 部分失敗時の `firstError` 保持・成功件数集計、単一親不在スキップ、および再送後のアカウント無効化での早期終了を確認します。
    func testSynchronizeCloudSnapshotsHandlesPartialFailuresAndInvalidAccountEarlyExit() async throws {
        let pendingID = ConnectionSessionID()
        let missingParentID = ConnectionSessionID()
        let successID = ConnectionSessionID()
        let pendingSnapshot = try fixture.makeSnapshot(sessionID: pendingID)
        let successSnapshot = try fixture.makeSnapshot(sessionID: successID, temperatureCelsius: 25)

        fixture.repository.seed(pendingSnapshot, isPendingRemoteUpload: true)
        fixture.remoteStore.saveError = DrivingEnvironmentError.remoteStoreFailed
        fixture.remoteStore.seed(successSnapshot)
        fixture.remoteStore.remoteSessionIDsOverride[DrivingEnvironmentUseCaseFixture.defaultAccount] = [
            missingParentID,
            successID
        ]
        fixture.repository.setEndedSessionIDsWithoutSnapshot(
            [missingParentID, successID],
            for: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        fixture.repository.saveErrorBySessionID[missingParentID] = DrivingEnvironmentError.invalidSession
        let missingParentRemote = try fixture.makeSnapshot(sessionID: missingParentID)
        fixture.remoteStore.seed(missingParentRemote)

        let useCase = fixture.makeLoadUseCase()
        let partial = try await useCase.synchronizeCloudSnapshots(
            for: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        XCTAssertEqual(partial.downloadedCount, 1)
        XCTAssertEqual(partial.firstError as? DrivingEnvironmentError, .remoteStoreFailed)

        // 保留再送直後にアカウント無効化された場合は remoteSessionIDs を呼ばずに早期終了する
        let secondPendingID = ConnectionSessionID()
        fixture.repository.seed(try fixture.makeSnapshot(sessionID: secondPendingID), isPendingRemoteUpload: true)
        fixture.repository.onBeforeMarkRemoteUploaded = { [weak fixture] _, account in
            fixture?.deletionPort.setAccountDeletionActive(true, for: account)
        }
        fixture.remoteStore.saveError = nil
        let earlyExit = try await useCase.synchronizeCloudSnapshots(
            for: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        XCTAssertEqual(earlyExit.downloadedCount, 0)
        XCTAssertNil(earlyExit.firstError)
        XCTAssertEqual(fixture.remoteStore.remoteSessionIDsAccounts, [DrivingEnvironmentUseCaseFixture.defaultAccount])

        // アカウント削除進行中の .invalidSession は早期停止とエラー記録を行う
        fixture.deletionPort.setAccountDeletionActive(false, for: DrivingEnvironmentUseCaseFixture.defaultAccount)
        fixture.repository.onBeforeMarkRemoteUploaded = nil
        let interruptedID = ConnectionSessionID()
        let trailingID = ConnectionSessionID()
        fixture.remoteStore.seed(try fixture.makeSnapshot(sessionID: interruptedID))
        fixture.remoteStore.seed(try fixture.makeSnapshot(sessionID: trailingID))
        fixture.remoteStore.remoteSessionIDsOverride[DrivingEnvironmentUseCaseFixture.defaultAccount] = [
            interruptedID,
            trailingID
        ]
        fixture.repository.setEndedSessionIDsWithoutSnapshot(
            [interruptedID, trailingID],
            for: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        fixture.repository.saveErrorBySessionID[interruptedID] = DrivingEnvironmentError.invalidSession
        fixture.repository.onBeforeSave = { [weak fixture] snapshot, _ in
            if snapshot.sessionID == interruptedID {
                fixture?.deletionPort.setAccountDeletionActive(true, for: DrivingEnvironmentUseCaseFixture.defaultAccount)
            }
        }
        let deletionInterruptOutcome = try await useCase.synchronizeCloudSnapshots(
            for: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        XCTAssertEqual(deletionInterruptOutcome.firstError as? DrivingEnvironmentError, .invalidSession)
    }

    /// バッチ同期と UI `loadSaved` が同一セッションで重複排除され、バッチキャンセル時は UI 待機の有無に応じてドレイン／保護します。
    ///
    /// 責務: `externalWaiterIDs` 空時は `cancelAndDrainIfBatchOnly` で停止完了まで待機し、UI 待機あり時は共有タスクを道連れにしないことを確認します。
    func testBatchRestoreDeduplicatesWithUIAndDrainsOnlyWhenBatchOnlyOnCancel() async throws {
        let sessionBatchOnly = ConnectionSessionID()
        let sessionWithUI = ConnectionSessionID()
        let snapshotBatchOnly = try fixture.makeSnapshot(sessionID: sessionBatchOnly)
        let snapshotWithUI = try fixture.makeSnapshot(sessionID: sessionWithUI)
        fixture.remoteStore.seed(snapshotBatchOnly)
        fixture.remoteStore.seed(snapshotWithUI)
        fixture.repository.setEndedSessionIDsWithoutSnapshot(
            [sessionBatchOnly],
            for: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        let useCase = fixture.makeLoadUseCase()

        // 1. バッチ専用（UI 待機なし）でキャンセル -> cancelAndDrainIfBatchOnly がタスク完了まで待ってから抜ける
        fixture.remoteStore.fetchGate.hold(holdDrainOnCancel: true)
        let batchTask = Task {
            try await useCase.synchronizeCloudSnapshots(for: DrivingEnvironmentUseCaseFixture.defaultAccount)
        }
        await LocationRecordingBoundedWaiter.waitUntil("バッチ取得がゲート到達") {
            self.fixture.remoteStore.fetchGate.waitingCount == 1
        }
        batchTask.cancel()
        await LocationRecordingBoundedWaiter.waitUntil("バッチ専用タスクにキャンセル伝播") {
            self.fixture.remoteStore.fetchGate.drainWaitingCount == 1
        }
        var batchExited = false
        let monitor = Task {
            _ = try? await batchTask.value
            batchExited = true
        }
        await LocationRecordingBoundedWaiter.settle(polls: 10)
        XCTAssertFalse(batchExited)
        fixture.remoteStore.fetchGate.releaseDrain()
        await monitor.value
        XCTAssertTrue(batchExited)

        // 2. UI 待機とバッチが同一キーへ合流し、バッチキャンセル時も UI 待機者へ正常結果が届く
        fixture.remoteStore.fetchGate.hold()
        fixture.repository.setEndedSessionIDsWithoutSnapshot(
            [sessionWithUI],
            for: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        let uiTask = Task {
            await useCase.loadSaved(
                sessionID: sessionWithUI,
                accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
            )
        }
        await LocationRecordingBoundedWaiter.waitUntil("UI 読込がゲート到達") {
            self.fixture.remoteStore.fetchGate.waitingCount == 1
        }
        let batchMergedTask = Task {
            try await useCase.synchronizeCloudSnapshots(for: DrivingEnvironmentUseCaseFixture.defaultAccount)
        }
        await LocationRecordingBoundedWaiter.settle(polls: 5)
        XCTAssertEqual(fixture.remoteStore.fetchCalls.count, 2)

        batchMergedTask.cancel()
        _ = try? await batchMergedTask.value
        fixture.remoteStore.fetchGate.releaseAll()

        let uiResult = await uiTask.value
        XCTAssertEqual(uiResult, .available(snapshotWithUI))
    }

    /// 5 件以上の差分ターゲットでスライディングウィンドウが継続動作し、非キャンセルエラーや空ターゲット・無効アカウントも正しく処理します。
    ///
    /// 責務: `maxConcurrency == 4` 超過時のキュー投入、`restoreSession == nil` パス、`.remoteStoreFailed` 捕捉、空・無効アカウント早期終了を確認します。
    func testSlidingWindowBeyondMaxConcurrencyAndDirectFetchCloudSyncPaths() async throws {
        let fetchUseCase = fixture.makeFetchUseCase()

        // 1. 無効アカウント / キャンセル / 空ターゲット早期終了
        let emptyAccountOutcome = try await fetchUseCase.synchronizeCloudSnapshots(for: " ")
        XCTAssertEqual(emptyAccountOutcome.downloadedCount, 0)
        XCTAssertNil(emptyAccountOutcome.firstError)

        let noTargetOutcome = try await fetchUseCase.synchronizeCloudSnapshots(
            for: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        XCTAssertEqual(noTargetOutcome.downloadedCount, 0)
        XCTAssertNil(noTargetOutcome.firstError)

        // 2. syncPendingRemoteSnapshot の無効アカウント / 削除墓石 / ローカル不在ガード
        await fetchUseCase.syncPendingRemoteSnapshot(sessionID: ConnectionSessionID(), accountIdentifier: " ")
        let missingLocal = ConnectionSessionID()
        await fetchUseCase.syncPendingRemoteSnapshot(
            sessionID: missingLocal,
            accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        XCTAssertTrue(fixture.remoteStore.savedSnapshots.isEmpty)

        // 3. 6 件（> maxConcurrency 4）かつ 1 件は保存失敗（.persistenceUnavailable）
        var ids: [ConnectionSessionID] = []
        for idx in 0..<6 {
            let id = ConnectionSessionID()
            ids.append(id)
            fixture.remoteStore.seed(try fixture.makeSnapshot(sessionID: id, temperatureCelsius: Double(10 + idx)))
        }
        let failingID = ids[2]
        fixture.repository.saveErrorBySessionID[failingID] = DrivingEnvironmentError.persistenceUnavailable
        fixture.repository.setEndedSessionIDsWithoutSnapshot(
            ids,
            for: DrivingEnvironmentUseCaseFixture.defaultAccount
        )

        let batchOutcome = try await fetchUseCase.synchronizeCloudSnapshots(
            for: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        XCTAssertEqual(batchOutcome.downloadedCount, 5)
        XCTAssertEqual(batchOutcome.firstError as? DrivingEnvironmentError, .persistenceUnavailable)

        // 4. LoadUseCase 経由での remoteStoreFailed 写像およびポート互換デフォルト拡張
        let remoteErrorID = ConnectionSessionID()
        fixture.remoteStore.seed(try fixture.makeSnapshot(sessionID: remoteErrorID))
        fixture.remoteStore.fetchError = DrivingEnvironmentError.remoteStoreFailed
        fixture.repository.setEndedSessionIDsWithoutSnapshot(
            [remoteErrorID],
            for: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        let loadUseCase = fixture.makeLoadUseCase()
        let loadFailureOutcome = try await loadUseCase.synchronizeCloudSnapshots(
            for: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        XCTAssertEqual(loadFailureOutcome.downloadedCount, 0)
        XCTAssertEqual(loadFailureOutcome.firstError as? DrivingEnvironmentError, .remoteStoreFailed)

        let defaultRemote: any DrivingEnvironmentRemoteStorePort = DefaultRemoteStoreStub()
        let defaultWeather: any SessionEnvironmentWeatherPort = DefaultWeatherPortStub()
        let defaultIDs = try await defaultRemote.remoteSessionIDs(for: "account")
        let defaultSync = try await defaultWeather.synchronizeCloudSnapshots(for: "account")
        XCTAssertTrue(defaultIDs.isEmpty)
        XCTAssertEqual(defaultSync.downloadedCount, 0)
        XCTAssertNil(defaultSync.firstError)
    }
}

@MainActor
private final class DefaultRemoteStoreStub: DrivingEnvironmentRemoteStorePort {
    func save(_ snapshot: DrivingEnvironmentSnapshot) async throws {}
    func fetch(sessionID: ConnectionSessionID, accountIdentifier: String) async throws -> DrivingEnvironmentSnapshot? { nil }
    func delete(sessionID: ConnectionSessionID, accountIdentifier: String) async throws {}
    func deleteAll(for accountIdentifier: String) async throws {}
}

private final class DefaultWeatherPortStub: SessionEnvironmentWeatherPort {
    func loadSaved(sessionID: ConnectionSessionID, accountIdentifier: String) async -> SessionEnvironmentWeatherResult {
        .unavailable(.notFetchedYet)
    }
    func fetchAndSaveIfMissing(sessionID: ConnectionSessionID, accountIdentifier: String) async -> SessionEnvironmentWeatherResult {
        .unavailable(.notFetchedYet)
    }
    func cancelWork(for accountIdentifier: String) async {}
    func cancelAllWork() async {}
}
