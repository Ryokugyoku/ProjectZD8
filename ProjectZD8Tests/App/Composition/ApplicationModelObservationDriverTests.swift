import Foundation
import GRDB
import XCTest
@testable import ProjectZD8

/// `ApplicationModelObservationDriver` が画面表示(`.onAppear` / `.onChange`)なしでモデル間連携を駆動することを検証します。
@MainActor
final class ApplicationModelObservationDriverTests: XCTestCase {
    private static let account = "observation-driver-account"

    @MainActor
    private struct DriverHarness {
        let sessionRepo: GRDBConnectionSessionRepository
        let accountSettings: AccountSettingsModel
        let connectionHistory: ConnectionHistoryModel
        let vehicleManagement: VehicleManagementModel
        let maintenance: MaintenanceModel
        let unassignedWarning: UnassignedObservedVINWarningModel
        let unknownWarning: VehicleUnknownSessionModel
        let driver: ApplicationModelObservationDriver
    }

    private func makeHarness() throws -> DriverHarness {
        let queue = try DatabaseQueue()
        let sessionRepo = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let vehicleRepo = AccountScopedVehicleRepositoryFake()
        let maintenanceRepo = MaintenanceModelRepositoryFake()
        let accountSettings = AccountSettingsModel(
            settings: AccountSettings(),
            useCase: AccountSettingsUseCase(store: ObservationAccountSettingsStoreFake())
        )
        let lifecycle = ConnectionSessionLifecycleModel(repository: sessionRepo)
        let connectionHistory = ConnectionHistoryModel(repository: sessionRepo)
        let vehicleManagement = VehicleManagementModel(
            state: VehicleManagementState(),
            repository: vehicleRepo,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(identification: DemoVehicleIdentificationAdapter()),
            photoImporter: ObservedVINRegistrationPhotoImportStub()
        )
        let maintenance = MaintenanceModel(
            state: MaintenanceState(),
            repository: maintenanceRepo,
            synchronize: SynchronizeMaintenanceRecordsUseCase(
                localRepository: maintenanceRepo,
                remoteStore: ObservationMaintenanceRemoteFake(),
                photoStore: MaintenancePhotoRemoteStoreFake()
            ),
            photoImporter: MaintenanceModelPhotoImporterFake(),
            catalog: MaintenanceTestFixtures.catalog(),
            now: { MaintenanceModelHarness.now },
            calendar: MaintenanceTestFixtures.calendar
        )
        let unassignedWarning = UnassignedObservedVINWarningModel(
            loadSessions: LoadUnassignedObservedVINConnectionSessionsUseCase(repository: sessionRepo)
        )
        let unknownWarning = VehicleUnknownSessionModel(
            loadSessions: LoadVehicleUnknownConnectionSessionsUseCase(repository: sessionRepo),
            assignVehicle: AssignVehicleToVehicleUnknownConnectionSessionsUseCase(repository: sessionRepo)
        )
        accountSettings.send(.accountIdentifierChanged(Self.account))
        lifecycle.send(.accountIdentifierChanged(Self.account))
        connectionHistory.send(.accountIdentifierChanged(Self.account))
        vehicleManagement.send(.accountIdentifierChanged(Self.account))
        maintenance.send(.accountIdentifierChanged(Self.account))
        unassignedWarning.send(.accountIdentifierChanged(Self.account))
        unknownWarning.send(.accountIdentifierChanged(Self.account))
        let driver = ApplicationModelObservationDriver(
            common: ApplicationModelObservationDriver.CommonTargets(
                accountSettings: accountSettings,
                connectionSessionLifecycle: lifecycle,
                connectionHistory: connectionHistory,
                vehicleManagement: vehicleManagement,
                maintenance: maintenance
            ),
            warnings: ApplicationModelObservationDriver.WarningTargets(
                unassignedVINWarning: unassignedWarning,
                vehicleUnknownSessions: unknownWarning
            )
        )
        return DriverHarness(
            sessionRepo: sessionRepo,
            accountSettings: accountSettings,
            connectionHistory: connectionHistory,
            vehicleManagement: vehicleManagement,
            maintenance: maintenance,
            unassignedWarning: unassignedWarning,
            unknownWarning: unknownWarning,
            driver: driver
        )
    }

    /// 自動アップロード設定・車両一覧・走行距離・履歴の各種変更が View なしで伝播することを検証します。
    ///
    /// 責務: `launch()` の重複防止と、自動アップロード・車両・距離・警告モデルの非 `.onAppear` 連携を確認します。
    func testObservationDriverPropagatesChangesWithoutViews() async throws {
        let harness = try makeHarness()
        harness.driver.launch()
        harness.driver.launch()

        harness.accountSettings.send(.automaticSessionUploadChanged(true))
        await waitUntil { harness.connectionHistory.state.automaticUploadEnabled }
        XCTAssertTrue(harness.connectionHistory.state.automaticUploadEnabled)

        let vehicle = VehicleProfile(vin: "JF1ZD8A11P9000001", name: "BRZ")
        harness.vehicleManagement.state.vehicles = [vehicle]
        harness.vehicleManagement.state.activityByVehicleID = [
            vehicle.id: VehicleActivitySummary(latestOdometerKilometers: 12_345.0)
        ]
        await waitUntil {
            harness.maintenance.state.vehicles == [vehicle]
                && harness.maintenance.state.odometerReadings[vehicle.id] == 12_345.0
        }
        XCTAssertEqual(harness.maintenance.state.vehicles, [vehicle])
        XCTAssertEqual(harness.maintenance.state.odometerReadings[vehicle.id], 12_345.0)

        var unknownSession = ConnectionSession(accountIdentifier: Self.account, startedAt: Date(timeIntervalSince1970: 1_000))
        unknownSession.endedAt = Date(timeIntervalSince1970: 1_100)
        unknownSession.endReason = .userDisconnected
        try harness.sessionRepo.save(unknownSession)
        harness.connectionHistory.send(.refreshRequested)
        await waitUntil { harness.unknownWarning.warning == .sessions(count: 1) }
        XCTAssertEqual(harness.unknownWarning.warning, .sessions(count: 1))
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<2_000 where !condition() {
            await Task.yield()
        }
    }
}

@MainActor
private final class ObservationAccountSettingsStoreFake: AccountSettingsStorePort {
    private var storage: [String: AccountSettings] = [:]
    func load(for accountIdentifier: String) -> AccountSettings? { storage[accountIdentifier] }
    func save(_ settings: AccountSettings, for accountIdentifier: String) { storage[accountIdentifier] = settings }
    func startObserving(for _: String, receive _: @escaping (AccountSettings) -> Void) {}
    func stopObserving() {}
}

@MainActor
private final class ObservationMaintenanceRemoteFake: MaintenanceRemoteStore {
    func fetchCatalog(for _: String) async throws -> MaintenanceRemoteCatalogSnapshot {
        MaintenanceRemoteCatalogSnapshot(records: [], changeTag: nil)
    }
    func saveCatalog(_: [MaintenanceRecord], expectedChangeTag _: String?, for _: String) async throws {}
}
