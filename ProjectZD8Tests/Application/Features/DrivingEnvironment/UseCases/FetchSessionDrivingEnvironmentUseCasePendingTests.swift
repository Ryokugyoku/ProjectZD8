import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `FetchSessionDrivingEnvironmentUseCase.executePending` のバッチ同期・削除除外・エラー集約を検証します。
@MainActor
final class FetchSessionDrivingEnvironmentUseCasePendingTests: XCTestCase {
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

    /// 責務: 削除墓石のセッションはローカルから消去され、保留再送・新規取得の対象から除外されることを確かめます。
    func testExecutePendingPurgesDeletedTombstonesAndExcludesFromUploadAndFetch() async throws {
        let deletedPendingUploadID = ConnectionSessionID()
        let deletedPendingFetchID = ConnectionSessionID()
        let deletedSnapshot = try fixture.makeSnapshot(sessionID: deletedPendingUploadID)
        fixture.repository.seed(deletedSnapshot, isPendingRemoteUpload: true)
        fixture.repository.setPendingFetchSessionIDs(
            [deletedPendingFetchID],
            for: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        try fixture.configureValidTrack(for: deletedPendingFetchID)
        fixture.deletionPort.setDeletedSessionIDs(
            [deletedPendingUploadID, deletedPendingFetchID],
            for: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        let useCase = fixture.makeFetchUseCase()

        try await useCase.executePending(for: DrivingEnvironmentUseCaseFixture.defaultAccount)

        XCTAssertNil(
            fixture.repository.storedEntry(
                sessionID: deletedPendingUploadID,
                accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
            )
        )
        XCTAssertTrue(fixture.remoteStore.savedSnapshots.isEmpty)
        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 0)
    }

    /// 責務: `pendingRemoteUploadSessionIDs` の再送時は WeatherKit を呼ばず CloudKit へ保存して保留を解除することを確かめます。
    func testExecutePendingRetriesPendingRemoteUploadsWithoutCallingWeatherProvider() async throws {
        let sessionID = ConnectionSessionID()
        let snapshot = try fixture.makeSnapshot(sessionID: sessionID)
        fixture.repository.seed(snapshot, isPendingRemoteUpload: true)
        let useCase = fixture.makeFetchUseCase()

        try await useCase.executePending(for: DrivingEnvironmentUseCaseFixture.defaultAccount)

        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 0)
        XCTAssertEqual(fixture.remoteStore.savedSnapshots, [snapshot])
        XCTAssertFalse(
            useCase.hasPendingRemoteUpload(
                sessionID: sessionID,
                accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
            )
        )
    }

    /// 責務: 設定 OFF 時は新規取得をスキップしつつ保留アップロード再送だけは実行し、再送失敗があれば送出することを確かめます。
    func testExecutePendingSkipsFetchWhenSettingsDisabledButRetriesUploads() async throws {
        let uploadID = ConnectionSessionID()
        let fetchID = ConnectionSessionID()
        let snapshot = try fixture.makeSnapshot(sessionID: uploadID)
        fixture.repository.seed(snapshot, isPendingRemoteUpload: true)
        fixture.repository.setPendingFetchSessionIDs([fetchID], for: DrivingEnvironmentUseCaseFixture.defaultAccount)
        try fixture.configureValidTrack(for: fetchID)
        fixture.settingsPort.setDefaultEnabled(false)
        let useCase = fixture.makeFetchUseCase()

        try await useCase.executePending(for: DrivingEnvironmentUseCaseFixture.defaultAccount)

        XCTAssertEqual(fixture.remoteStore.savedSnapshots, [snapshot])
        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 0)
        XCTAssertTrue(fixture.locationTrackPort.requestedSessionIDs.isEmpty)

        fixture.repository.seed(snapshot, isPendingRemoteUpload: true)
        fixture.remoteStore.saveError = DrivingEnvironmentError.remoteStoreFailed
        do {
            try await useCase.executePending(for: DrivingEnvironmentUseCaseFixture.defaultAccount)
            XCTFail("保留再送失敗が送出されるべきです")
        } catch let error as DrivingEnvironmentError {
            XCTAssertEqual(error, .remoteStoreFailed)
        }
    }

    /// 責務: 位置なしセッション（`.noLocationTrack`）はエラーにせずスキップし、後続の有効セッションを処理することを確かめます。
    func testExecutePendingSkipsNoLocationTrackWithoutThrowing() async throws {
        let noTrackID = ConnectionSessionID()
        let validID = ConnectionSessionID()
        try fixture.configureValidTrack(for: validID)
        fixture.repository.setPendingFetchSessionIDs(
            [noTrackID, validID],
            for: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        let useCase = fixture.makeFetchUseCase()

        try await useCase.executePending(for: DrivingEnvironmentUseCaseFixture.defaultAccount)

        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 1)
        XCTAssertNotNil(
            fixture.repository.storedEntry(
                sessionID: validID,
                accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
            )
        )
        XCTAssertNil(
            fixture.repository.storedEntry(
                sessionID: noTrackID,
                accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
            )
        )
    }

    /// 責務: 複数セッション処理中に 1 件失敗しても残りを完走させ、最初のエラーを送出することを確かめます。
    func testExecutePendingContinuesAllSessionsOnFailureAndThrowsFirstError() async throws {
        let failingID = ConnectionSessionID()
        let remoteRestoreID = ConnectionSessionID()
        let succeedingID = ConnectionSessionID()
        try fixture.configureValidTrack(for: failingID)
        try fixture.configureValidTrack(for: succeedingID)
        let remoteSnapshot = try fixture.makeSnapshot(sessionID: remoteRestoreID)
        fixture.remoteStore.seed(remoteSnapshot)
        fixture.repository.setPendingFetchSessionIDs(
            [failingID, remoteRestoreID, succeedingID],
            for: DrivingEnvironmentUseCaseFixture.defaultAccount
        )

        let firstError = DrivingEnvironmentError.weatherProviderUnavailable
        let weatherProvider = fixture.weatherProvider
        weatherProvider.customHandler = { points in
            if weatherProvider.fetchCallCount == 1 {
                throw firstError
            }
            return points.map { point in
                DrivingEnvironmentSample(
                    sequence: point.sequence,
                    coordinate: point.coordinate,
                    observedAt: point.observedAt,
                    distanceFromStartMeters: point.distanceFromStartMeters,
                    headingDegrees: point.headingDegrees,
                    temperatureCelsius: 19.0
                )
            }
        }
        let useCase = fixture.makeFetchUseCase()

        do {
            try await useCase.executePending(for: DrivingEnvironmentUseCaseFixture.defaultAccount)
            XCTFail("最初の失敗エラーが送出されるべきです")
        } catch let error as DrivingEnvironmentError {
            XCTAssertEqual(error, firstError)
        }

        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 2)
        XCTAssertNotNil(
            fixture.repository.storedEntry(
                sessionID: remoteRestoreID,
                accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
            )
        )
        XCTAssertNotNil(
            fixture.repository.storedEntry(
                sessionID: succeedingID,
                accountIdentifier: DrivingEnvironmentUseCaseFixture.defaultAccount
            )
        )
    }

    /// 責務: 保存直前またはループ中にキャンセルされた場合は保存せず即座に `CancellationError` を再送出することを確かめます。
    func testExecutePendingRethrowsCancellationErrorImmediatelyWithoutSaving() async throws {
        let sessionA = ConnectionSessionID()
        let sessionB = ConnectionSessionID()
        try fixture.configureValidTrack(for: sessionA)
        try fixture.configureValidTrack(for: sessionB)
        fixture.repository.setPendingFetchSessionIDs(
            [sessionA, sessionB],
            for: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        fixture.weatherProvider.onAfterFetch = {
            withUnsafeCurrentTask { $0?.cancel() }
        }
        let useCase = fixture.makeFetchUseCase()

        do {
            try await useCase.executePending(for: DrivingEnvironmentUseCaseFixture.defaultAccount)
            XCTFail("CancellationError が再送出されるべきです")
        } catch is CancellationError {
            // 期待通り
        }

        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 1)
        XCTAssertTrue(fixture.repository.saveCalls.isEmpty)
        XCTAssertTrue(fixture.remoteStore.savedSnapshots.isEmpty)
    }

    /// 責務: アカウント無効・削除中は即復帰し、外部委譲クロージャ使用時のスキップ判定が機能することを確かめます。
    func testExecutePendingRespectsInactiveAccountAndCustomProcessor() async throws {
        let sessionA = ConnectionSessionID()
        let sessionB = ConnectionSessionID()
        fixture.repository.setPendingFetchSessionIDs(
            [sessionA, sessionB],
            for: DrivingEnvironmentUseCaseFixture.defaultAccount
        )
        fixture.deletionPort.setAccountDeletionActive(true, for: DrivingEnvironmentUseCaseFixture.defaultAccount)
        let useCase = fixture.makeFetchUseCase()

        try await useCase.executePending(for: DrivingEnvironmentUseCaseFixture.defaultAccount)
        XCTAssertEqual(fixture.weatherProvider.fetchCallCount, 0)

        fixture.deletionPort.setAccountDeletionActive(false, for: DrivingEnvironmentUseCaseFixture.defaultAccount)
        let locationTrackPort = fixture.locationTrackPort
        try await useCase.executePending(for: DrivingEnvironmentUseCaseFixture.defaultAccount) { id, account in
            _ = try await locationTrackPort.loadTrack(sessionID: id, accountIdentifier: account)
            if id == sessionA {
                throw DrivingEnvironmentError.automaticFetchDisabled
            }
        }
        XCTAssertEqual(fixture.locationTrackPort.requestedSessionIDs, [sessionA, sessionB])
    }
}
