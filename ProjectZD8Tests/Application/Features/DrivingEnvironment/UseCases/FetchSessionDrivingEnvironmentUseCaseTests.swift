import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `FetchSessionDrivingEnvironmentUseCase` の単一取得・保存済み読込・キャンセル境界を検証します。
@MainActor
final class FetchSessionDrivingEnvironmentUseCaseTests: XCTestCase {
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

    /// 責務: GRDB 既取得かつ遠隔未送信時は WeatherKit を呼ばず CloudKit 再送と保留解除のみ行うことを確かめます。
    func testExecuteWhenAlreadyInGRDBWithPendingUploadSkipsWeatherAndSyncsRemote() async throws {
        let sessionID = ConnectionSessionID()
        let snapshot = try fixture.makeSnapshot(sessionID: sessionID)
        fixture.repository.seed(snapshot, isPendingRemoteUpload: true)
        let useCase = fixture.makeFetchUseCase()

        let result = await useCase.execute(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)

        XCTAssertEqual(result, .available(snapshot))
        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 0)
        XCTAssertEqual(fixture.remoteStore.savedSnapshots, [snapshot])
        XCTAssertFalse(useCase.hasPendingRemoteUpload(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount))
        XCTAssertEqual(
            fixture.repository.storedEntry(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)?.isPendingRemoteUpload,
            false
        )
    }

    /// 責務: GRDB 既取得の CloudKit 再送が失敗してもローカル保存と保留状態を維持して `.available` を返すことを確かめます。
    func testExecuteWhenPendingRemoteSyncFailsKeepsLocalAndPendingFlag() async throws {
        let sessionID = ConnectionSessionID()
        let snapshot = try fixture.makeSnapshot(sessionID: sessionID)
        fixture.repository.seed(snapshot, isPendingRemoteUpload: true)
        fixture.remoteStore.saveError = DrivingEnvironmentError.remoteStoreFailed
        let useCase = fixture.makeFetchUseCase()

        let result = await useCase.execute(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)

        XCTAssertEqual(result, .available(snapshot))
        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 0)
        XCTAssertTrue(useCase.hasPendingRemoteUpload(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount))
    }

    /// 責務: CloudKit 復元時は WeatherKit へ再通信せず GRDB へ非保留状態で保存することを確かめます。
    func testExecuteRestoresFromCloudKitSavesToGRDBWithoutWeatherFetch() async throws {
        let sessionID = ConnectionSessionID()
        let snapshot = try fixture.makeSnapshot(sessionID: sessionID)
        fixture.remoteStore.seed(snapshot)
        let useCase = fixture.makeFetchUseCase()

        let result = await useCase.execute(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)

        XCTAssertEqual(result, .available(snapshot))
        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 0)
        XCTAssertTrue(fixture.remoteStore.savedSnapshots.isEmpty)
        XCTAssertEqual(
            fixture.repository.saveCalls,
            [.init(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount, isPendingRemoteUpload: false)]
        )
    }

    /// 責務: 設定 OFF 時は自動取得を拒否するが `ignoresAutomaticFetchSetting: true` の手動取得では 1 回取得することを確かめます。
    func testExecuteRespectsDisabledSettingUnlessIgnoredForManualFetch() async throws {
        let sessionID = ConnectionSessionID()
        try fixture.configureValidTrack(for: sessionID)
        fixture.settingsPort.setDefaultEnabled(false)
        let useCase = fixture.makeFetchUseCase()

        let blocked = await useCase.execute(
            sessionID: sessionID,
            accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount,
            ignoresAutomaticFetchSetting: false
        )
        XCTAssertEqual(blocked, .unavailable(.disabledBySettings))
        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 0)
        XCTAssertTrue(fixture.repository.saveCalls.isEmpty)

        let manual = await useCase.execute(
            sessionID: sessionID,
            accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount,
            ignoresAutomaticFetchSetting: true
        )
        guard case .available(let snapshot) = manual else {
            return XCTFail("手動取得は成功するはずです: \(manual)")
        }
        XCTAssertEqual(snapshot.sessionID, sessionID)
        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 1)
        XCTAssertEqual(fixture.remoteStore.savedSnapshots.count, 1)
        XCTAssertFalse(useCase.hasPendingRemoteUpload(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount))
    }

    /// 責務: 削除墓石に含まれる場合はローカル残存を消去して保存せず `.unavailable(.sessionNotFound)` を返すことを確かめます。
    func testExecuteRejectsDeletedTombstoneAndPurgesLocalSnapshot() async throws {
        let sessionID = ConnectionSessionID()
        let snapshot = try fixture.makeSnapshot(sessionID: sessionID)
        fixture.repository.seed(snapshot, isPendingRemoteUpload: true)
        fixture.deletionPort.setDeletedSessionIDs([sessionID], for: DrivingEnvironmentUseCaseFixture.defaultAccount)
        let useCase = fixture.makeFetchUseCase()

        let result = await useCase.execute(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)

        XCTAssertEqual(result, .unavailable(.sessionNotFound))
        XCTAssertNil(fixture.repository.storedEntry(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount))
        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 0)
        XCTAssertTrue(fixture.remoteStore.savedSnapshots.isEmpty)
    }

    /// 責務: アカウント削除中または空アカウント時は取得・保存を行わず `.unavailable(.sessionNotFound)` を返すことを確かめます。
    func testExecuteRejectsActiveAccountDeletionAndEmptyAccount() async throws {
        let sessionID = ConnectionSessionID()
        try fixture.configureValidTrack(for: sessionID)
        fixture.deletionPort.setAccountDeletionActive(true, for: DrivingEnvironmentUseCaseFixture.defaultAccount)
        let useCase = fixture.makeFetchUseCase()

        let deletingResult = await useCase.execute(
            sessionID: sessionID,
            accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount,
            ignoresAutomaticFetchSetting: true
        )
        let emptyResult = await useCase.execute(sessionID: sessionID, accountIdentifier: "   ")

        XCTAssertEqual(deletingResult, .unavailable(.sessionNotFound))
        XCTAssertEqual(emptyResult, .unavailable(.sessionNotFound))
        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 0)
        XCTAssertTrue(fixture.repository.saveCalls.isEmpty)
        XCTAssertTrue(fixture.remoteStore.savedSnapshots.isEmpty)
    }

    /// 責務: 位置軌跡がない場合は `.unavailable(.noLocationTrack)` となり気象取得や保存を行わないことを確かめます。
    func testExecuteReturnsNoLocationTrackWhenTrackMissingOrInaccurate() async throws {
        let emptySessionID = ConnectionSessionID()
        let inaccurateSessionID = ConnectionSessionID()
        let inaccurateFix = try XCTUnwrap(
            LocationFix(
                latitude: 35.68,
                longitude: 139.76,
                altitudeMeters: nil,
                horizontalAccuracyMeters: 250,
                verticalAccuracyMeters: nil,
                speedMetersPerSecond: nil,
                courseDegrees: nil,
                observedAt: DrivingRouteTestValues.date(0),
                monotonicNanoseconds: 1_000_000_000
            )
        )
        fixture.locationTrackPort.setTrack([inaccurateFix], for: inaccurateSessionID)
        let useCase = fixture.makeFetchUseCase()

        let emptyResult = await useCase.execute(sessionID: emptySessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)
        let inaccurateResult = await useCase.execute(sessionID: inaccurateSessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)

        XCTAssertEqual(emptyResult, .unavailable(.noLocationTrack))
        XCTAssertEqual(inaccurateResult, .unavailable(.noLocationTrack))
        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 0)
        XCTAssertTrue(fixture.repository.saveCalls.isEmpty)
        XCTAssertTrue(fixture.remoteStore.savedSnapshots.isEmpty)
    }

    /// 責務: 気象プロバイダ失敗時および返却件数不一致時は DB／CloudKit へ保存せず `.unavailable(.offlineOrFailed)` を返すことを確かめます。
    func testExecuteReturnsOfflineOrFailedWithoutSavingWhenWeatherFetchFails() async throws {
        let sessionA = ConnectionSessionID()
        let sessionB = ConnectionSessionID()
        try fixture.configureValidTrack(for: sessionA)
        try fixture.configureValidTrack(for: sessionB)
        let useCase = fixture.makeFetchUseCase()

        fixture.weatherProvider.fetchError = DrivingEnvironmentError.weatherFetchFailed
        let errorResult = await useCase.execute(sessionID: sessionA, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)

        fixture.weatherProvider.fetchError = nil
        fixture.weatherProvider.customHandler = { _ in [] }
        let mismatchResult = await useCase.execute(sessionID: sessionB, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)

        XCTAssertEqual(errorResult, .unavailable(.offlineOrFailed))
        XCTAssertEqual(mismatchResult, .unavailable(.offlineOrFailed))
        XCTAssertTrue(fixture.repository.saveCalls.isEmpty)
        XCTAssertTrue(fixture.remoteStore.savedSnapshots.isEmpty)
    }

    /// 責務: WeatherKit 取得完了後かつ保存直前のタスクキャンセルでは DB／CloudKit へ保存しないことを確かめます。
    func testExecuteCancelledRightBeforeSaveDoesNotPersist() async throws {
        let sessionID = ConnectionSessionID()
        try fixture.configureValidTrack(for: sessionID)
        let useCase = fixture.makeFetchUseCase()
        fixture.weatherProvider.onAfterFetch = {
            withUnsafeCurrentTask { $0?.cancel() }
        }

        let result = await useCase.execute(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)

        XCTAssertEqual(result, .unavailable(.offlineOrFailed))
        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 1)
        XCTAssertTrue(fixture.repository.saveCalls.isEmpty)
        XCTAssertTrue(fixture.remoteStore.savedSnapshots.isEmpty)
    }

    /// 責務: 新規取得後の CloudKit 保存だけ失敗した場合はローカル保存を保留状態で維持し `.available` を返すことを確かめます。
    func testExecuteKeepsLocalAsPendingWhenRemoteSaveFailsAfterProviderFetch() async throws {
        let sessionID = ConnectionSessionID()
        try fixture.configureValidTrack(for: sessionID)
        fixture.remoteStore.saveError = DrivingEnvironmentError.remoteStoreFailed
        let useCase = fixture.makeFetchUseCase()

        let result = await useCase.execute(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)

        guard case .available = result else {
            return XCTFail("ローカル保存済みのため利用可能を返すはずです: \(result)")
        }
        XCTAssertTrue(useCase.hasPendingRemoteUpload(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount))
        XCTAssertEqual(fixture.repository.saveCalls.first?.isPendingRemoteUpload, true)
    }

    /// 責務: ストレージ障害・削除照会失敗・整合性違反の各エラーが対応する利用不能理由へ写像されることを確かめます。
    func testExecuteMapsStorageDeletionLookupAndDomainErrors() async throws {
        let sessionID = ConnectionSessionID()
        try fixture.configureValidTrack(for: sessionID)
        let useCase = fixture.makeFetchUseCase()

        fixture.repository.snapshotLookupError = DrivingEnvironmentError.persistenceUnavailable
        let storageResult = await useCase.execute(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)
        XCTAssertEqual(storageResult, .unavailable(.storageUnavailable))

        fixture.repository.snapshotLookupError = nil
        fixture.deletionPort.deletedLookupError = DrivingEnvironmentError.remoteStoreFailed
        let lookupFailResult = await useCase.execute(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)
        XCTAssertEqual(lookupFailResult, .unavailable(.offlineOrFailed))
        XCTAssertTrue(fixture.remoteStore.fetchCalls.isEmpty)

        fixture.deletionPort.deletedLookupError = nil
        fixture.remoteStore.fetchError = DrivingEnvironmentError.integrityConflict
        let conflictResult = await useCase.execute(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)
        XCTAssertEqual(conflictResult, .unavailable(.sessionNotFound))

        fixture.remoteStore.fetchError = nil
        fixture.weatherProvider.fetchError = DrivingEnvironmentError.weatherProviderUnavailable
        let providerUnavailable = await useCase.execute(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)
        XCTAssertEqual(providerUnavailable, .unavailable(.offlineOrFailed))
    }

    /// 責務: `loadSaved` は GRDB → CloudKit の順で既取得データのみを復元し、WeatherKit を一切呼ばないことを確かめます。
    func testLoadSavedRestoresLocalOrRemoteWithoutCallingWeatherProvider() async throws {
        let localID = ConnectionSessionID()
        let remoteID = ConnectionSessionID()
        let missingID = ConnectionSessionID()
        let deletedID = ConnectionSessionID()
        let localSnapshot = try fixture.makeSnapshot(sessionID: localID, temperatureCelsius: 15)
        let remoteSnapshot = try fixture.makeSnapshot(sessionID: remoteID, temperatureCelsius: 25)
        let deletedSnapshot = try fixture.makeSnapshot(sessionID: deletedID)
        fixture.repository.seed(localSnapshot, isPendingRemoteUpload: false)
        fixture.repository.seed(deletedSnapshot, isPendingRemoteUpload: false)
        fixture.remoteStore.seed(remoteSnapshot)
        fixture.deletionPort.setDeletedSessionIDs([deletedID], for: DrivingEnvironmentUseCaseFixture.defaultAccount)
        let useCase = fixture.makeFetchUseCase()

        let localResult = await useCase.loadSaved(sessionID: localID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)
        let remoteResult = await useCase.loadSaved(sessionID: remoteID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)
        let missingResult = await useCase.loadSaved(sessionID: missingID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)
        let deletedResult = await useCase.loadSaved(sessionID: deletedID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)

        XCTAssertEqual(localResult, .available(localSnapshot))
        XCTAssertEqual(remoteResult, .available(remoteSnapshot))
        XCTAssertEqual(missingResult, .unavailable(.notFetchedYet))
        XCTAssertEqual(deletedResult, .unavailable(.sessionNotFound))
        XCTAssertNil(fixture.repository.storedEntry(sessionID: deletedID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount))
        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 0)
        XCTAssertEqual(
            fixture.repository.storedEntry(sessionID: remoteID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)?.isPendingRemoteUpload,
            false
        )
    }

    /// 責務: `loadSaved` の事前キャンセル・アカウント削除中・ストレージ障害・削除照会失敗の分岐を確かめます。
    func testLoadSavedHandlesCancellationInactiveAccountAndLookupErrors() async {
        let sessionID = ConnectionSessionID()
        let useCase = fixture.makeFetchUseCase()

        fixture.deletionPort.setAccountDeletionActive(true, for: DrivingEnvironmentUseCaseFixture.defaultAccount)
        let inactive = await useCase.loadSaved(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)
        XCTAssertEqual(inactive, .unavailable(.sessionNotFound))

        fixture.deletionPort.setAccountDeletionActive(false, for: DrivingEnvironmentUseCaseFixture.defaultAccount)
        let cancelledTask = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await useCase.loadSaved(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)
        }
        let cancelled = await cancelledTask.value
        XCTAssertEqual(cancelled, .unavailable(.offlineOrFailed))

        fixture.repository.snapshotLookupError = DrivingEnvironmentError.persistenceUnavailable
        let storageError = await useCase.loadSaved(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)
        XCTAssertEqual(storageError, .unavailable(.storageUnavailable))

        fixture.repository.snapshotLookupError = nil
        fixture.deletionPort.deletedLookupError = DrivingEnvironmentError.remoteStoreFailed
        let lookupFailed = await useCase.loadSaved(sessionID: sessionID, accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount)
        XCTAssertEqual(lookupFailed, .unavailable(.offlineOrFailed))
    }
}
