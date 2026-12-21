import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ApplicationModelObservationDriver` の自動アップロード OFF→ON 検知による即時再同期発火を検証します。
@MainActor
final class ApplicationModelObservationDriverAutomaticUploadTests: XCTestCase {
    private static let account = "observation-driver-account"

    /// 設定が OFF→ON へ変化したときのみ `.refreshRequested` を発火し、先行同期済み・ON→OFF・サインアウト中は発火しません。
    ///
    /// 責務: `observeAutomaticUpload` の差分ガードと認証・履歴未反映条件を確認します。
    func testObserveAutomaticUploadTriggersRefreshOnlyOnUnappliedOffToOnWhileSignedIn() async throws {
        let queue = try DatabaseQueue()
        let sessionRepo = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let transferSpy = StopReviewSyncTransferFake()
        let pending = makePendingSession(account: Self.account)
        try sessionRepo.save(pending)

        let syncUseCase = SynchronizeConnectionSessionsUseCase(
            sessionRepository: sessionRepo,
            rawLogRepository: sessionRepo,
            sessionErasureRepository: sessionRepo,
            transferRepository: transferSpy,
            role: .iPhone
        )
        let accountSettings = AccountSettingsModel(
            settings: AccountSettings(),
            useCase: AccountSettingsUseCase(store: ObservationAutoUploadSettingsStoreFake())
        )
        let connectionHistory = ConnectionHistoryModel(repository: sessionRepo, synchronizeSessions: syncUseCase)
        let driver = makeDriver(
            sessionRepo: sessionRepo,
            accountSettings: accountSettings,
            connectionHistory: connectionHistory
        )

        accountSettings.send(.accountIdentifierChanged(Self.account))
        connectionHistory.send(.accountIdentifierChanged(Self.account))
        await waitUntil { connectionHistory.syncTask == nil && connectionHistory.state.syncPhase != .syncing }
        XCTAssertEqual(transferSpy.deletedQueryCallCount, 1)
        XCTAssertTrue(transferSpy.uploadedSessionIDs.isEmpty)

        driver.launch()

        // 1. OFF -> ON トグルで即時 .refreshRequested が発火して未送信が送信される
        accountSettings.send(.automaticSessionUploadChanged(true))
        await waitUntil {
            transferSpy.deletedQueryCallCount == 2 && transferSpy.uploadedSessionIDs == [pending.id]
        }
        XCTAssertTrue(connectionHistory.state.automaticUploadEnabled)
        XCTAssertEqual(transferSpy.deletedQueryCallCount, 2)

        // 2. ON -> OFF では再同期しない
        accountSettings.send(.automaticSessionUploadChanged(false))
        await waitUntil { !connectionHistory.state.automaticUploadEnabled }
        for _ in 0..<10 { await Task.yield() }
        XCTAssertEqual(transferSpy.deletedQueryCallCount, 2)

        // 3. 既に connectionHistory 側が automaticUploadEnabled == true なら発火しない
        connectionHistory.send(.automaticUploadChanged(true))
        accountSettings.send(.automaticSessionUploadChanged(true))
        for _ in 0..<10 { await Task.yield() }
        XCTAssertEqual(transferSpy.deletedQueryCallCount, 2)

        // 4. サインアウト中（accountIdentifier == nil）の OFF -> ON は発火しない
        connectionHistory.send(.accountIdentifierChanged(nil))
        accountSettings.send(.automaticSessionUploadChanged(false))
        for _ in 0..<10 { await Task.yield() }
        accountSettings.send(.automaticSessionUploadChanged(true))
        for _ in 0..<10 { await Task.yield() }
        XCTAssertEqual(transferSpy.deletedQueryCallCount, 2)
    }

    private func makeDriver(
        sessionRepo: GRDBConnectionSessionRepository,
        accountSettings: AccountSettingsModel,
        connectionHistory: ConnectionHistoryModel
    ) -> ApplicationModelObservationDriver {
        let maintenanceRepo = MaintenanceModelRepositoryFake()
        let maintenance = MaintenanceModel(
            state: MaintenanceState(),
            repository: maintenanceRepo,
            synchronize: SynchronizeMaintenanceRecordsUseCase(
                localRepository: maintenanceRepo,
                remoteStore: ObservationAutoUploadMaintenanceFake(),
                photoStore: MaintenancePhotoRemoteStoreFake()
            ),
            photoImporter: MaintenanceModelPhotoImporterFake(),
            catalog: MaintenanceTestFixtures.catalog(),
            now: { MaintenanceModelHarness.now },
            calendar: MaintenanceTestFixtures.calendar
        )
        return ApplicationModelObservationDriver(
            common: ApplicationModelObservationDriver.CommonTargets(
                accountSettings: accountSettings,
                connectionSessionLifecycle: ConnectionSessionLifecycleModel(repository: sessionRepo),
                connectionHistory: connectionHistory,
                vehicleManagement: VehicleManagementModel(
                    state: VehicleManagementState(),
                    repository: AccountScopedVehicleRepositoryFake(),
                    identifyForConnection: IdentifyVehicleForConnectionUseCase(
                        identification: DemoVehicleIdentificationAdapter()
                    ),
                    photoImporter: ObservedVINRegistrationPhotoImportStub()
                ),
                maintenance: maintenance
            )
        )
    }

    private func makePendingSession(account: String) -> ConnectionSession {
        var session = ConnectionSession(accountIdentifier: account, startedAt: Date(timeIntervalSince1970: 500))
        session.endedAt = Date(timeIntervalSince1970: 600)
        session.endReason = .userDisconnected
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 1,
            byteCount: 1,
            localState: .available,
            cloudState: .notUploaded,
            manifestDigest: nil,
            macImportReceipt: nil,
            lastAccessedAt: nil
        )
        return session
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<2_000 where !condition() {
            await Task.yield()
        }
    }
}

@MainActor
private final class ObservationAutoUploadSettingsStoreFake: AccountSettingsStorePort {
    private var storage: [String: AccountSettings] = [:]
    func load(for accountIdentifier: String) -> AccountSettings? { storage[accountIdentifier] }
    func save(_ settings: AccountSettings, for accountIdentifier: String) { storage[accountIdentifier] = settings }
    func startObserving(for _: String, receive _: @escaping (AccountSettings) -> Void) {}
    func stopObserving() {}
}

@MainActor
private final class ObservationAutoUploadMaintenanceFake: MaintenanceRemoteStore {
    func fetchCatalog(for _: String) async throws -> MaintenanceRemoteCatalogSnapshot {
        MaintenanceRemoteCatalogSnapshot(records: [], changeTag: nil)
    }
    func saveCatalog(_: [MaintenanceRecord], expectedChangeTag _: String?, for _: String) async throws {}
}
