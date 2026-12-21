import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `LoadSessionDrivingEnvironmentUseCase` の重複排除・キャンセル分離・ドレイン保証・削除ゲートを検証します。
@MainActor
final class LoadSessionDrivingEnvironmentUseCaseTests: XCTestCase {
    private var fixture: DrivingEnvironmentUseCaseFixture!

    /// 責務: 各テスト用にクリーンなフィクスチャを準備します。
    override func setUp() {
        super.setUp()
        fixture = DrivingEnvironmentUseCaseFixture()
    }

    /// 責務: ゲートで停止中のタスクを確実に解放します。
    override func tearDown() {
        fixture.releaseAll()
        fixture = nil
        super.tearDown()
    }

    /// 責務: `loadSaved` が WeatherKit を一切呼ばず CloudKit 復元時のみ GRDB へ保存することを確かめます。
    func testLoadSavedNeverCallsWeatherProviderAndSavesCloudKitRestoreToGRDB() async throws {
        let remoteID = ConnectionSessionID()
        let missingID = ConnectionSessionID()
        let remoteSnapshot = try fixture.makeSnapshot(sessionID: remoteID)
        fixture.remoteStore.seed(remoteSnapshot)
        try fixture.configureValidTrack(for: missingID)
        let useCase = fixture.makeLoadUseCase()

        async let first = useCase.loadSaved(sessionID: remoteID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)
        async let second = useCase.loadSaved(sessionID: remoteID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)
        let missing = await useCase.loadSaved(sessionID: missingID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)
        let (result1, result2) = await (first, second)

        XCTAssertEqual(result1, .available(remoteSnapshot))
        XCTAssertEqual(result2, .available(remoteSnapshot))
        XCTAssertEqual(missing, .unavailable(.notFetchedYet))
        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 0)
        XCTAssertEqual(
            fixture.repository.storedEntry(
                sessionID: remoteID,
                accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
            )?.isPendingRemoteUpload,
            false
        )
    }

    /// 責務: 同一セッションに対する `fetchAndSaveIfMissing` の並行呼出が 1 回の気象取得へ重複排除されることを確かめます。
    func testFetchAndSaveIfMissingDeduplicatesConcurrentRequests() async throws {
        let sessionID = ConnectionSessionID()
        try fixture.configureValidTrack(for: sessionID)
        fixture.weatherProvider.gate.hold()
        let useCase = fixture.makeLoadUseCase()

        let task1 = Task {
            await useCase.fetchAndSaveIfMissing(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)
        }
        let task2 = Task {
            await useCase.fetchAndSaveIfMissing(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)
        }
        await LocationRecordingBoundedWaiter.waitUntil("気象プロバイダ待機開始") {
            self.fixture.weatherProvider.gate.waitingCount == 1
        }
        await LocationRecordingBoundedWaiter.settle(polls: 10)
        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 1)

        fixture.weatherProvider.gate.releaseAll()
        let (result1, result2) = await (task1.value, task2.value)

        XCTAssertEqual(result1, result2)
        guard case .available(let snapshot) = result1 else {
            return XCTFail("両者とも利用可能スナップショットを受け取るべきです: \(result1)")
        }
        XCTAssertEqual(snapshot.sessionID, sessionID)
        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 1)
    }

    /// 責務: 並行待機中の片方 Task がキャンセルされても共有タスクは継続し、他方が正常結果を受け取れることを確かめます。
    func testCancellingOneCallerDoesNotAbortSharedFetchForOtherCaller() async throws {
        let sessionID = ConnectionSessionID()
        try fixture.configureValidTrack(for: sessionID)
        fixture.weatherProvider.gate.hold()
        let useCase = fixture.makeLoadUseCase()

        let cancelledCaller = Task {
            await useCase.fetchAndSaveIfMissing(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)
        }
        let survivingCaller = Task {
            await useCase.fetchAndSaveIfMissing(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)
        }
        await LocationRecordingBoundedWaiter.waitUntil("気象プロバイダ待機開始") {
            self.fixture.weatherProvider.gate.waitingCount == 1
        }

        cancelledCaller.cancel()
        let cancelledResult = await cancelledCaller.value
        XCTAssertEqual(cancelledResult, .unavailable(.offlineOrFailed))
        XCTAssertEqual(fixture.weatherProvider.gate.cancelledCount, 0)

        fixture.weatherProvider.gate.releaseAll()
        let survivingResult = await survivingCaller.value

        guard case .available(let snapshot) = survivingResult else {
            return XCTFail("残った待機側は結果を受け取るべきです: \(survivingResult)")
        }
        XCTAssertEqual(snapshot.sessionID, sessionID)
        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 1)
    }

    /// 責務: `cancelWork(for:)` が対象アカウントの実行中タスク完了まで待ってから戻る（ドレイン保証）ことを確かめます。
    func testCancelWorkDrainsInFlightTaskBeforeReturning() async throws {
        let sessionID = ConnectionSessionID()
        try fixture.configureValidTrack(for: sessionID)
        fixture.weatherProvider.gate.hold(holdDrainOnCancel: true)
        let useCase = fixture.makeLoadUseCase()

        let callerTask = Task {
            await useCase.fetchAndSaveIfMissing(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)
        }
        await LocationRecordingBoundedWaiter.waitUntil("気象プロバイダ待機開始") {
            self.fixture.weatherProvider.gate.waitingCount == 1
        }

        var drainCompleted = false
        let drainTask = Task { @MainActor in
            await useCase.cancelWork(for: DrivingEnvironmentUseCaseFixture.defaultAccount)
            drainCompleted = true
        }
        await LocationRecordingBoundedWaiter.waitUntil("ドレイン待機到達") {
            self.fixture.weatherProvider.gate.drainWaitingCount == 1
        }
        await LocationRecordingBoundedWaiter.settle(polls: 10)
        XCTAssertFalse(drainCompleted)
        XCTAssertEqual(fixture.weatherProvider.gate.cancelledCount, 1)

        fixture.weatherProvider.gate.releaseDrain()
        await drainTask.value
        let callerResult = await callerTask.value

        XCTAssertTrue(drainCompleted)
        XCTAssertEqual(callerResult, .unavailable(.offlineOrFailed))
        XCTAssertTrue(fixture.repository.saveCalls.isEmpty)
    }

    /// 責務: `cancelWork(for:)` は他アカウントの実行中タスクを停止せず、対象アカウントだけを終了させることを確かめます。
    func testCancelWorkLeavesOtherAccountTaskRunning() async throws {
        let sessionA = ConnectionSessionID()
        let sessionB = ConnectionSessionID()
        let accountA = "account-a"
        let accountB = "account-b"
        try fixture.configureValidTrack(for: sessionA)
        try fixture.configureValidTrack(for: sessionB)
        let useCase = fixture.makeLoadUseCase()

        defer { fixture.releaseAll() }

        fixture.remoteStore.saveGate.hold()
        let taskB = Task {
            await useCase.fetchAndSaveIfMissing(sessionID: sessionB, accountIdentifier: accountB)
        }
        await LocationRecordingBoundedWaiter.waitUntil("accountB の遠隔保存ゲート到達") {
            self.fixture.remoteStore.saveGate.waitingCount == 1
        }

        fixture.weatherProvider.gate.hold()
        let taskA = Task {
            await useCase.fetchAndSaveIfMissing(sessionID: sessionA, accountIdentifier: accountA)
        }
        await LocationRecordingBoundedWaiter.waitUntil("accountA の気象ゲート到達") {
            self.fixture.weatherProvider.gate.waitingCount == 1
        }

        await useCase.cancelWork(for: accountA)
        let resultA = await taskA.value
        XCTAssertEqual(resultA, .unavailable(.offlineOrFailed))
        XCTAssertEqual(fixture.remoteStore.saveGate.cancelledCount, 0)

        fixture.remoteStore.saveGate.releaseAll()
        let resultB = await taskB.value
        fixture.releaseAll()
        guard case .available(let snapshotB) = resultB else {
            return XCTFail("別アカウントは継続して完了するはずです: \(resultB)")
        }
        XCTAssertEqual(snapshotB.accountIdentifier, accountB)
    }

    /// 責務: `cancelAllWork()` が全アカウントの実行中タスク完了まで待機してから戻ることを確かめます。
    func testCancelAllWorkDrainsAllInFlightTasksBeforeReturning() async throws {
        let sessionA = ConnectionSessionID()
        let sessionB = ConnectionSessionID()
        try fixture.configureValidTrack(for: sessionA)
        try fixture.configureValidTrack(for: sessionB)
        fixture.weatherProvider.gate.hold(holdDrainOnCancel: true)
        let useCase = fixture.makeLoadUseCase()

        let taskA = Task { await useCase.fetchAndSaveIfMissing(sessionID: sessionA, accountIdentifier: "account-a") }
        let taskB = Task { await useCase.fetchAndSaveIfMissing(sessionID: sessionB, accountIdentifier: "account-b") }
        await LocationRecordingBoundedWaiter.waitUntil("2 件の気象プロバイダ待機") {
            self.fixture.weatherProvider.gate.waitingCount == 2
        }

        var drainCompleted = false
        let cancelAllTask = Task { @MainActor in
            await useCase.cancelAllWork()
            drainCompleted = true
        }
        await LocationRecordingBoundedWaiter.waitUntil("2 件のドレイン待機到達") {
            self.fixture.weatherProvider.gate.drainWaitingCount == 2
        }
        await LocationRecordingBoundedWaiter.settle(polls: 10)
        XCTAssertFalse(drainCompleted)

        fixture.weatherProvider.gate.releaseDrain()
        await cancelAllTask.value
        let (resultA, resultB) = await (taskA.value, taskB.value)

        XCTAssertTrue(drainCompleted)
        XCTAssertEqual(resultA, .unavailable(.offlineOrFailed))
        XCTAssertEqual(resultB, .unavailable(.offlineOrFailed))
    }

    /// 責務: 削除停止ゲート中および削除済みセッションは `loadSaved` と `fetchAndSaveIfMissing` の双方で拒否されることを確かめます。
    func testDeletionGateAndTombstoneRejectLoadAndFetch() async throws {
        let sessionID = ConnectionSessionID()
        try fixture.configureValidTrack(for: sessionID)
        let useCase = fixture.makeLoadUseCase()

        fixture.deletionPort.setAccountDeletionActive(true, for: DrivingEnvironmentUseCaseFixture.defaultAccount)
        let savedWhileDeleting = await useCase.loadSaved(
            sessionID: sessionID,
            accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        let fetchWhileDeleting = await useCase.fetchAndSaveIfMissing(
            sessionID: sessionID,
            accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        XCTAssertEqual(savedWhileDeleting, .unavailable(.sessionNotFound))
        XCTAssertEqual(fetchWhileDeleting, .unavailable(.sessionNotFound))

        fixture.deletionPort.setAccountDeletionActive(false, for: DrivingEnvironmentUseCaseFixture.defaultAccount)
        fixture.deletionPort.setDeletedSessionIDs([sessionID], for: DrivingEnvironmentUseCaseFixture.defaultAccount)
        let fetchDeleted = await useCase.fetchAndSaveIfMissing(
            sessionID: sessionID,
            accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        XCTAssertEqual(fetchDeleted, .unavailable(.sessionNotFound))
        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 0)
        XCTAssertTrue(fixture.repository.saveCalls.isEmpty)
    }

    /// 責務: 呼び出し時点でキャンセル済みの Task では共有タスクを起動せず `.unavailable(.offlineOrFailed)` を返すことを確かめます。
    func testPreCancelledCallerSkipsSharedExecution() async throws {
        let sessionID = ConnectionSessionID()
        try fixture.configureValidTrack(for: sessionID)
        let useCase = fixture.makeLoadUseCase()

        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await useCase.fetchAndSaveIfMissing(
                sessionID: sessionID,
                accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
            )
        }
        let result = await task.value

        XCTAssertEqual(result, .unavailable(.offlineOrFailed))
        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 0)
    }

    /// 責務: `fetchPendingBatch` が位置不足を正常スキップし、遠隔未完了や各種取得エラーを適切なドメインエラーへ変換することを確かめます。
    func testFetchPendingBatchMapsSkipAndFailureReasons() async throws {
        let noTrackID = ConnectionSessionID()
        let validID = ConnectionSessionID()
        try fixture.configureValidTrack(for: validID)
        fixture.repository.setPendingFetchSessionIDs(
            [noTrackID, validID],
            for: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        let useCase = fixture.makeLoadUseCase()

        try await useCase.fetchPendingBatch(for: DrivingEnvironmentUseCaseFixture.defaultAccount)
        XCTAssertNotNil(
            fixture.repository.storedEntry(
                sessionID: validID,
                accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
            )
        )

        let remoteFailID = ConnectionSessionID()
        try fixture.configureValidTrack(for: remoteFailID)
        fixture.repository.setPendingFetchSessionIDs([remoteFailID], for: DrivingEnvironmentUseCaseFixture.defaultAccount)
        fixture.remoteStore.saveError = DrivingEnvironmentError.remoteStoreFailed
        do {
            try await useCase.fetchPendingBatch(for: DrivingEnvironmentUseCaseFixture.defaultAccount)
            XCTFail("遠隔未同期エラーが送出されるべきです")
        } catch let error as DrivingEnvironmentError {
            XCTAssertEqual(error, .remoteStoreFailed)
        }

        let weatherFailID = ConnectionSessionID()
        try fixture.configureValidTrack(for: weatherFailID)
        fixture.repository.setPendingFetchSessionIDs([weatherFailID], for: DrivingEnvironmentUseCaseFixture.defaultAccount)
        fixture.remoteStore.saveError = nil
        fixture.weatherProvider.fetchError = DrivingEnvironmentError.weatherFetchFailed
        do {
            try await useCase.fetchPendingBatch(for: DrivingEnvironmentUseCaseFixture.defaultAccount)
            XCTFail("気象取得エラーが送出されるべきです")
        } catch let error as DrivingEnvironmentError {
            XCTAssertEqual(error, .weatherFetchFailed)
        }
    }

    /// 責務: `fetchPendingBatch` で `.disabledBySettings` が正常スキップされ、`.storageUnavailable` が `.persistenceUnavailable` へ変換されることを確かめます。
    func testFetchPendingBatchSkipsDisabledSettingsAndMapsStorageUnavailable() async throws {
        let skippedID = ConnectionSessionID()
        let validID = ConnectionSessionID()
        let account = DrivingEnvironmentUseCaseFixture.defaultAccount
        try fixture.configureValidTrack(for: skippedID)
        try fixture.configureValidTrack(for: validID)
        fixture.repository.setPendingFetchSessionIDs([skippedID, validID], for: account)
        let counter = LookupInvocationCounter()
        let settingsPort = fixture.settingsPort
        fixture.deletionPort.onDeletedLookup = {
            let count = counter.increment()
            if count == 2 {
                settingsPort.setEnabled(false, for: account)
            } else if count == 3 {
                settingsPort.setEnabled(true, for: account)
            }
        }
        let useCase = fixture.makeLoadUseCase()

        try await useCase.fetchPendingBatch(for: account)
        XCTAssertNil(fixture.repository.storedEntry(sessionID: skippedID, accountIdentifier: account))
        XCTAssertNotNil(fixture.repository.storedEntry(sessionID: validID, accountIdentifier: account))
        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 1)

        let storageFailID = ConnectionSessionID()
        fixture.deletionPort.onDeletedLookup = nil
        fixture.settingsPort.setEnabled(true, for: account)
        fixture.repository.setPendingFetchSessionIDs([storageFailID], for: account)
        fixture.repository.snapshotLookupError = DrivingEnvironmentError.persistenceUnavailable
        do {
            try await useCase.fetchPendingBatch(for: account)
            XCTFail("永続化利用不能エラーが送出されるべきです")
        } catch let error as DrivingEnvironmentError {
            XCTAssertEqual(error, .persistenceUnavailable)
        }
    }

    /// 責務: `fetchPendingBatch` でバッチ実行中に墓石登録され `.sessionNotFound` となった場合、`.invalidSession` が送出されることを確かめます。
    func testFetchPendingBatchMapsSessionNotFoundToInvalidSession() async throws {
        let sessionID = ConnectionSessionID()
        let account = DrivingEnvironmentUseCaseFixture.defaultAccount
        try fixture.configureValidTrack(for: sessionID)
        fixture.repository.setPendingFetchSessionIDs([sessionID], for: account)
        let counter = LookupInvocationCounter()
        let deletionPort = fixture.deletionPort
        fixture.deletionPort.onDeletedLookup = {
            if counter.increment() == 1 {
                deletionPort.setDeletedSessionIDs([sessionID], for: account)
            }
        }
        let useCase = fixture.makeLoadUseCase()

        do {
            try await useCase.fetchPendingBatch(for: account)
            XCTFail("セッション不在エラーが送出されるべきです")
        } catch let error as DrivingEnvironmentError {
            XCTAssertEqual(error, .invalidSession)
        }
        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 0)
    }
}

/// テスト用フックの呼び出し回数をスレッド安全に記録するカウンターです。
private nonisolated final class LookupInvocationCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    /// 呼び出し回数を 1 増やして更新後の値を返します。
    ///
    /// 責務: 複数回の照会タイミングを順序付けてテスト条件を切り替えます。
    func increment() -> Int {
        lock.withLock {
            count += 1
            return count
        }
    }
}
