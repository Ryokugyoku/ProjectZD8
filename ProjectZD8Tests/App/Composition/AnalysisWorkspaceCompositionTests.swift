import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `AnalysisWorkspaceComposition` および `ApplicationRootModels` との C1/C3 結合配線を検証します。
@MainActor
final class AnalysisWorkspaceCompositionTests: XCTestCase {
    private let account = "composition-workspace-account"

    /// `AnalysisWorkspaceComposition.makeModel` で組み立てたモデルが、
    /// `VehicleManagementModel` 経由の専用パッチ保存と `ApplicationRootModels` の同期キャンセル・ドレイン待機へ接続されることを検証します。
    func testCompositionWiresPreferencesPatchAndAccountDrain() async throws {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)
        let database = ApplicationDatabaseConnection()
        let vehicleRepo = try GRDBVehicleRepository(databaseQueue: queue)
        let sessionRepo = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let defRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)

        let vehicle = VehicleProfile(vin: "JF1ZD8COMP0000001", name: "Composition BRZ")
        try await vehicleRepo.saveVehicle(vehicle, for: account)

        let vehicleManagement = VehicleManagementModel(
            state: VehicleManagementState(),
            repository: vehicleRepo,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(
                identification: ScriptedVehicleIdentificationPort(result: .failure(VehicleIdentificationError.connectionFailed))
            ),
            photoImporter: GarageWorkflowPhotoImporterFake()
        )
        vehicleManagement.send(.accountIdentifierChanged(account))
        try await BLEBoundedWaiter.waitUntil("車両読込完了") { vehicleManagement.state.hasLoadedVehicles }

        let history = ConnectionHistoryModel(repository: sessionRepo)
        let coordinator = LogHistoryCloudSynchronizationCoordinator()
        let workspace = AnalysisWorkspaceComposition.makeModel(
            database: database,
            vehicleRepository: vehicleRepo,
            sessionStorage: sessionRepo,
            definitionRepository: defRepo,
            vehicleManagement: vehicleManagement,
            history: history,
            synchronizationCoordinator: coordinator,
            deletedSessionIDsProvider: { _ in [] }
        )

        workspace.send(.accountIdentifierChanged(account))
        workspace.send(.vehicleSelected(vehicle.id))
        await workspace.waitUntilIdle()
        XCTAssertEqual(workspace.state.phase, AnalysisWorkspaceState.Phase.loaded)

        // VehicleManagementModel のドラフト編集中でも専用パッチ保存が成功しドラフトを壊さない
        vehicleManagement.send(.editRequested(vehicle.id))
        let oil = OilThermalThresholdProfile.preset(for: .lowViscosity)
        workspace.send(.oilThermalProfileUpdated(oil))
        await workspace.waitUntilIdle()
        XCTAssertEqual(vehicleManagement.state.phase, VehicleManagementState.Phase.editing)
        XCTAssertEqual(workspace.state.vehicleProfile?.analysisPreferences?.oilThermalProfile, oil)

        // cancelAllWork + waitUntilIdle が安全に完了する
        workspace.cancelAllWork()
        await workspace.waitUntilIdle()
        XCTAssertEqual(workspace.state, AnalysisWorkspaceState())
    }

    /// `synchronizationCoordinator.isSuspended == true` の時、既定の `deletedSessionIDsProvider` が
    /// CloudKit 問い合わせを抑止し空集合を返してロード完了することを検証します。
    func testDefaultDeletedSessionIDsProviderSkipsCloudQueryWhenCoordinatorIsSuspended() async throws {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)
        let database = ApplicationDatabaseConnection()
        let vehicleRepo = try GRDBVehicleRepository(databaseQueue: queue)
        let sessionRepo = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let defRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)

        let vehicle = VehicleProfile(vin: "JF1ZD8COMP0000002", name: "Suspended BRZ")
        try await vehicleRepo.saveVehicle(vehicle, for: account)

        let vehicleManagement = VehicleManagementModel(
            state: VehicleManagementState(),
            repository: vehicleRepo,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(
                identification: ScriptedVehicleIdentificationPort(result: .failure(VehicleIdentificationError.connectionFailed))
            ),
            photoImporter: GarageWorkflowPhotoImporterFake()
        )
        let coordinator = LogHistoryCloudSynchronizationCoordinator()
        coordinator.beginSuspension()
        let workspace = AnalysisWorkspaceComposition.makeModel(
            database: database,
            vehicleRepository: vehicleRepo,
            sessionStorage: sessionRepo,
            definitionRepository: defRepo,
            vehicleManagement: vehicleManagement,
            history: ConnectionHistoryModel(repository: sessionRepo),
            synchronizationCoordinator: coordinator
        )

        workspace.send(.accountIdentifierChanged(account))
        workspace.send(.vehicleSelected(vehicle.id))
        await workspace.waitUntilIdle()

        XCTAssertEqual(workspace.state.phase, AnalysisWorkspaceState.Phase.loaded)
        XCTAssertNil(workspace.state.failureKey)
        XCTAssertEqual(workspace.state.snapshot?.totalVehicleSessionCount, 0)
    }
}
