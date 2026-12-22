import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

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

    /// 車両・接続履歴・整備記録が変化しても旧 `vehicleConditionSummary` へ二重観測・自動再集計が発火しないことを検証します。
    ///
    /// 責務: Phase 2 の旧観測停止後も、`warnings` や `maintenance` 連携は維持されたまま旧総括モデルの再集計だけが抑制されることを確認します。
    func testObservationDriverDoesNotTriggerLegacyVehicleConditionSummaryOnDataChanges() async throws {
        let vehicle = VehicleProfile(vin: "JF1ZD8A11P9000001", name: "BRZ")
        let (harness, vehicleRepo, maintenanceRepo, summaryModel) = try makeSummaryObservationHarness(vehicle: vehicle)
        summaryModel.send(.accountIdentifierChanged(Self.account))
        summaryModel.send(.vehicleSelected(vehicle.id))
        await summaryModel.waitUntilIdle()
        XCTAssertEqual(summaryModel.state.phase, .loaded)
        XCTAssertEqual(summaryModel.state.profile?.totalSessionCount, 0)
        harness.driver.launch()

        // 1. セッション追加による履歴変化
        var session = ConnectionSession(
            accountIdentifier: Self.account,
            startedAt: Date(timeIntervalSince1970: 1_000),
            vehicle: ConnectionSessionVehicle(profile: vehicle)
        )
        session.endedAt = Date(timeIntervalSince1970: 2_000)
        session.endReason = .userDisconnected
        session.rawLogSummary = .empty
        try harness.sessionRepo.save(session)
        harness.connectionHistory.send(.localDataChanged)

        // 2. 整備記録追加によるメンテナンス変化
        let record = MaintenanceRecord(
            vehicleID: vehicle.id,
            title: "Oil Change",
            performedAt: Date(timeIntervalSince1970: 1_500),
            updatedAt: Date(timeIntervalSince1970: 1_500)
        )
        try await maintenanceRepo.save(record, for: Self.account)
        harness.maintenance.state.records = [record]

        // 3. 車両一覧変化（Maintenance 連携は引き続き発火し、旧総括には波及しない）
        vehicleRepo.vehiclesByAccount[Self.account] = []
        harness.vehicleManagement.state.vehicles = []
        await waitUntil { harness.maintenance.state.vehicles.isEmpty }
        await settle()
        await summaryModel.waitUntilIdle()

        XCTAssertEqual(summaryModel.state.phase, .loaded)
        XCTAssertEqual(summaryModel.state.profile?.totalSessionCount, 0)
        XCTAssertEqual(summaryModel.state.profile?.recentMaintenanceEvents.count, 0)
    }

    /// `warnings` 注入状態で `observeHistorySessions()` が稼働していても、履歴変化が旧 `vehicleConditionSummary` へ波及しないことを検証します。
    ///
    /// 責務: iOS 本番相当の `warnings != nil` 構成で `unassignedWarning` / `unknownWarning` が更新される一方、旧総括再集計が発火しないことを確認します。
    func testObservationDriverWithWarningsUpdatesWarningsWithoutTriggeringLegacyVehicleConditionSummary() async throws {
        let vehicle = VehicleProfile(vin: "JF1ZD8A11P9000001", name: "BRZ")
        let (harness, _, _, summaryModel) = try makeSummaryObservationHarness(vehicle: vehicle, includeWarnings: true)
        summaryModel.send(.accountIdentifierChanged(Self.account))
        summaryModel.send(.vehicleSelected(vehicle.id))
        await summaryModel.waitUntilIdle()
        XCTAssertEqual(summaryModel.state.phase, .loaded)
        XCTAssertEqual(summaryModel.state.profile?.totalSessionCount, 0)
        harness.driver.launch()

        var unassignedSession = ConnectionSession(
            accountIdentifier: Self.account,
            startedAt: Date(timeIntervalSince1970: 1_000),
            observedVIN: "JF1ZD8A11P9000099"
        )
        unassignedSession.endedAt = Date(timeIntervalSince1970: 1_100)
        unassignedSession.endReason = .userDisconnected
        unassignedSession.rawLogSummary = .empty
        try harness.sessionRepo.save(unassignedSession)

        var unknownSession = ConnectionSession(
            accountIdentifier: Self.account,
            startedAt: Date(timeIntervalSince1970: 1_200)
        )
        unknownSession.endedAt = Date(timeIntervalSince1970: 1_300)
        unknownSession.endReason = .userDisconnected
        unknownSession.rawLogSummary = .empty
        try harness.sessionRepo.save(unknownSession)

        var vehicleSession = ConnectionSession(
            accountIdentifier: Self.account,
            startedAt: Date(timeIntervalSince1970: 1_400),
            vehicle: ConnectionSessionVehicle(profile: vehicle)
        )
        vehicleSession.endedAt = Date(timeIntervalSince1970: 1_500)
        vehicleSession.endReason = .userDisconnected
        vehicleSession.rawLogSummary = .empty
        try harness.sessionRepo.save(vehicleSession)

        harness.connectionHistory.send(.localDataChanged)
        await waitUntil {
            harness.unassignedWarning.warning.isVisible && harness.unknownWarning.warning == .sessions(count: 1)
        }
        await settle()
        await summaryModel.waitUntilIdle()

        XCTAssertTrue(harness.unassignedWarning.warning.isVisible)
        XCTAssertEqual(harness.unknownWarning.warning, .sessions(count: 1))
        XCTAssertEqual(summaryModel.state.phase, .loaded)
        XCTAssertEqual(summaryModel.state.profile?.totalSessionCount, 0)
    }

    /// `analysisWorkspace` 配線時に、View 非表示のまま車両・履歴・整備記録の変更が自動通知されることを検証します。
    ///
    /// 責務: `observeVehicles()`・`observeHistorySessions()`・`observeMaintenanceRecords()` の 3 経路を実働確認します。
    func testObservationDriverPropagatesVehicleHistoryAndMaintenanceChangesToAnalysisWorkspace() async throws {
        var vehicle = VehicleProfile(vin: "JF1ZD8A11P9000001", name: "BRZ")
        let (harness, vehicleRepo, maintenanceRepo, workspace) = try makeWorkspaceObservationHarness(vehicle: vehicle)
        workspace.send(.accountIdentifierChanged(Self.account))
        workspace.send(.vehicleSelected(vehicle.id))
        await workspace.waitUntilIdle()
        XCTAssertEqual(workspace.state.phase, .loaded)
        XCTAssertEqual(workspace.state.snapshot?.totalVehicleSessionCount, 0)
        XCTAssertTrue(workspace.state.snapshot?.maintenanceSummary.recordItems.isEmpty ?? false)

        harness.driver.launch()

        // 1. 車両変更 -> observeVehicles() -> .vehiclesChanged
        vehicle.engineModel = "FA24"
        vehicleRepo.vehiclesByAccount[Self.account] = [vehicle]
        harness.vehicleManagement.state.vehicles = [vehicle]
        await waitUntil { workspace.state.vehicleProfile?.engineModel == "FA24" }
        await workspace.waitUntilIdle()
        XCTAssertEqual(workspace.state.availableVehicles.first?.engineModel, "FA24")

        // 2. 履歴変更 -> observeHistorySessions() -> .dataChanged(nil)
        var session = ConnectionSession(
            accountIdentifier: Self.account,
            startedAt: Date(timeIntervalSince1970: 1_000),
            vehicle: ConnectionSessionVehicle(profile: vehicle)
        )
        session.endedAt = Date(timeIntervalSince1970: 2_000)
        session.endReason = .userDisconnected
        session.rawLogSummary = .empty
        try harness.sessionRepo.save(session)
        harness.connectionHistory.send(.localDataChanged)
        await waitUntil { workspace.state.snapshot?.totalVehicleSessionCount == 1 }
        await workspace.waitUntilIdle()
        XCTAssertEqual(workspace.state.snapshot?.totalVehicleSessionCount, 1)

        // 3. 整備記録変更 -> observeMaintenanceRecords() -> .dataChanged(nil)
        let oilItem = MaintenanceTestFixtures.item(
            MaintenanceCatalogPartID(rawValue: "engine.lubrication.engine_oil"),
            fieldValues: [MaintenanceFieldID(rawValue: "viscosity"): .text("5W-40")]
        )
        let record = MaintenanceTestFixtures.record(
            vehicle: vehicle.id,
            at: Date(timeIntervalSince1970: 1_500),
            items: [oilItem]
        )
        try await maintenanceRepo.save(record, for: Self.account)
        harness.maintenance.state.records = [record]
        await waitUntil { workspace.state.snapshot?.maintenanceSummary.recordItems.count == 1 }
        await workspace.waitUntilIdle()
        XCTAssertEqual(workspace.state.snapshot?.maintenanceSummary.latestEngineOilMetadata?.viscosityCode, "5W-40")
        XCTAssertEqual(workspace.state.snapshot?.oilThermalResolution.profile, .preset(for: .highViscosity))
    }

    /// `analysisWorkspace` 連携テスト用ハーネスを構築します。
    private func makeWorkspaceObservationHarness(
        vehicle: VehicleProfile
    ) throws -> (DriverHarness, AccountScopedVehicleRepositoryFake, MaintenanceModelRepositoryFake, AnalysisWorkspaceModel) {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)
        let sessionRepo = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let vehicleRepo = AccountScopedVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount[Self.account] = [vehicle]
        let maintenanceRepo = MaintenanceModelRepositoryFake()
        let accountSettings = AccountSettingsModel(settings: AccountSettings(), useCase: AccountSettingsUseCase(store: ObservationAccountSettingsStoreFake()))
        let lifecycle = ConnectionSessionLifecycleModel(repository: sessionRepo)
        let connectionHistory = ConnectionHistoryModel(repository: sessionRepo)
        let vehicleManagement = VehicleManagementModel(
            state: VehicleManagementState(),
            repository: vehicleRepo,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(identification: DemoVehicleIdentificationAdapter()),
            photoImporter: ObservedVINRegistrationPhotoImportStub()
        )
        let maintenance = makeObservationMaintenanceModel(maintenanceRepo: maintenanceRepo)
        connectionHistory.send(.accountIdentifierChanged(Self.account))
        vehicleManagement.send(.accountIdentifierChanged(Self.account))
        vehicleManagement.state.vehicles = [vehicle]
        maintenance.send(.accountIdentifierChanged(Self.account))
        let workspace = AnalysisWorkspaceModel(
            loadWorkspace: LoadAnalysisWorkspaceDataUseCase(
                vehicleRepository: vehicleRepo,
                sessionRepository: sessionRepo,
                rawLogRepository: sessionRepo,
                definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: []),
                capabilityRepository: try GRDBVehiclePIDCapabilityRepository(databaseQueue: queue),
                environmentRepository: try GRDBDrivingEnvironmentSnapshotRepository(databaseQueue: queue),
                locationRepository: try GRDBConnectionSessionLocationRepository(databaseQueue: queue),
                maintenanceReadPort: AnalysisMaintenanceReadAdapter(repository: maintenanceRepo, catalog: MaintenanceTestFixtures.catalog()),
                roadRegulationPort: AnalysisRoadRegulationSummaryPortFake(),
                deletedSessionIDsProvider: { _ in [] }
            )
        )
        let unassigned = UnassignedObservedVINWarningModel(loadSessions: LoadUnassignedObservedVINConnectionSessionsUseCase(repository: sessionRepo))
        let unknown = VehicleUnknownSessionModel(
            loadSessions: LoadVehicleUnknownConnectionSessionsUseCase(repository: sessionRepo),
            assignVehicle: AssignVehicleToVehicleUnknownConnectionSessionsUseCase(repository: sessionRepo)
        )
        let driver = ApplicationModelObservationDriver(
            common: ApplicationModelObservationDriver.CommonTargets(
                accountSettings: accountSettings,
                connectionSessionLifecycle: lifecycle,
                connectionHistory: connectionHistory,
                vehicleManagement: vehicleManagement,
                maintenance: maintenance,
                analysisWorkspace: workspace
            )
        )
        let harness = DriverHarness(
            sessionRepo: sessionRepo, accountSettings: accountSettings, connectionHistory: connectionHistory,
            vehicleManagement: vehicleManagement, maintenance: maintenance,
            unassignedWarning: unassigned, unknownWarning: unknown, driver: driver
        )
        return (harness, vehicleRepo, maintenanceRepo, workspace)
    }

    /// 車両コンディション総括連動の検証用ハーネスを構築します。
    private func makeSummaryObservationHarness(
        vehicle: VehicleProfile,
        includeWarnings: Bool = false
    ) throws -> (DriverHarness, AccountScopedVehicleRepositoryFake, MaintenanceModelRepositoryFake, VehicleConditionSummaryModel) {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)
        let sessionRepo = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let vehicleRepo = AccountScopedVehicleRepositoryFake()
        let maintenanceRepo = MaintenanceModelRepositoryFake()
        vehicleRepo.vehiclesByAccount[Self.account] = [vehicle]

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
        let maintenance = makeObservationMaintenanceModel(maintenanceRepo: maintenanceRepo)
        connectionHistory.send(.accountIdentifierChanged(Self.account))
        vehicleManagement.send(.accountIdentifierChanged(Self.account))
        vehicleManagement.state.vehicles = [vehicle]
        maintenance.send(.accountIdentifierChanged(Self.account))
        let environmentRepo = try GRDBDrivingEnvironmentSnapshotRepository(databaseQueue: queue)
        let summaryModel = VehicleConditionSummaryModel(
            loadSummary: LoadVehicleConditionSummaryUseCase(
                vehicleRepository: vehicleRepo,
                sessionRepository: sessionRepo,
                rawLogRepository: sessionRepo,
                definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: []),
                environmentRepository: environmentRepo,
                maintenanceRepository: maintenanceRepo
            )
        )
        let unassignedWarning = UnassignedObservedVINWarningModel(
            loadSessions: LoadUnassignedObservedVINConnectionSessionsUseCase(repository: sessionRepo)
        )
        let unknownWarning = VehicleUnknownSessionModel(
            loadSessions: LoadVehicleUnknownConnectionSessionsUseCase(repository: sessionRepo),
            assignVehicle: AssignVehicleToVehicleUnknownConnectionSessionsUseCase(repository: sessionRepo)
        )
        unassignedWarning.send(.accountIdentifierChanged(Self.account))
        unknownWarning.send(.accountIdentifierChanged(Self.account))
        let warningTargets = includeWarnings
            ? ApplicationModelObservationDriver.WarningTargets(
                unassignedVINWarning: unassignedWarning,
                vehicleUnknownSessions: unknownWarning
            )
            : nil
        let driver = ApplicationModelObservationDriver(
            common: ApplicationModelObservationDriver.CommonTargets(
                accountSettings: accountSettings,
                connectionSessionLifecycle: lifecycle,
                connectionHistory: connectionHistory,
                vehicleManagement: vehicleManagement,
                maintenance: maintenance,
                vehicleConditionSummary: summaryModel
            ),
            warnings: warningTargets
        )
        let harness = DriverHarness(
            sessionRepo: sessionRepo,
            accountSettings: accountSettings,
            connectionHistory: connectionHistory,
            vehicleManagement: vehicleManagement,
            maintenance: maintenance,
            unassignedWarning: unassignedWarning,
            unknownWarning: unknownWarning,
            driver: driver
        )
        return (harness, vehicleRepo, maintenanceRepo, summaryModel)
    }

    /// 観測テスト用の整備モデルを構築します。
    private func makeObservationMaintenanceModel(maintenanceRepo: MaintenanceModelRepositoryFake) -> MaintenanceModel {
        MaintenanceModel(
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
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<2_000 where !condition() {
            await Task.yield()
        }
    }

    private func settle() async {
        for _ in 0..<40 {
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
