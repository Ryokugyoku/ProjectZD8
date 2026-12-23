import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `AnalysisWorkspaceModel.syncVehicleSelection(_:refreshIfLoaded:)` の同期分岐と再読込抑止を検証します。
@MainActor
final class AnalysisWorkspaceModelAppShellSyncTests: XCTestCase {
    private static let account = "app-shell-sync-account"
    private let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

    /// 既に未選択かつ `.idle` の状態で `nil` 同期を行っても不要な遷移や読込が発生しないことを検証します。
    ///
    /// 責務: `vehicleID == nil` かつ未選択・`.idle` 時の早期リターン動作を確かめます。
    func testSyncNilWhenAlreadyIdleAndUnselectedDoesNothing() async {
        let vehicleRepo = AnalysisWorkspaceVehicleRepositoryFake()
        let model = makeModel(vehicleRepo: vehicleRepo)
        model.send(.accountIdentifierChanged(Self.account))

        model.syncVehicleSelection(nil, refreshIfLoaded: false)
        await model.waitUntilIdle()

        XCTAssertEqual(model.state.phase, .idle)
        XCTAssertNil(model.state.selectedVehicleID)
        XCTAssertEqual(vehicleRepo.loadCallCount, 0)
    }

    /// サインアウト中に車両 ID のみ保持された `.idle` 状態でも `nil` 同期で選択解除されることを検証します。
    ///
    /// 責務: `state.selectedVehicleID != nil` 条件のみで `.vehicleSelected(nil)` が送信されることを確かめます。
    func testSyncNilClearsSelectedVehicleWhileIdleWithoutAccount() async {
        let vehicleRepo = AnalysisWorkspaceVehicleRepositoryFake()
        let model = makeModel(vehicleRepo: vehicleRepo)
        let vehicleID = VehicleID()

        model.syncVehicleSelection(vehicleID, refreshIfLoaded: false)
        XCTAssertEqual(model.state.phase, .idle)
        XCTAssertEqual(model.state.selectedVehicleID, vehicleID)

        model.syncVehicleSelection(nil, refreshIfLoaded: false)
        await model.waitUntilIdle()

        XCTAssertEqual(model.state.phase, .idle)
        XCTAssertNil(model.state.selectedVehicleID)
        XCTAssertEqual(vehicleRepo.loadCallCount, 0)
    }

    /// 読込完了後および読込中に `nil` 同期を行うと状態・スナップショット・進行中タスクが安全に解除されることを検証します。
    ///
    /// 責務: `state.phase != .idle` 条件での `.vehicleSelected(nil)` 送信とキャンセルを確かめます。
    func testSyncNilClearsLoadedAndLoadingState() async {
        let vehicle = VehicleProfile(vin: "JF1ZD8SYNC0000001", name: "Sync A")
        let vehicleRepo = AnalysisWorkspaceVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount[Self.account] = [vehicle]
        let model = makeModel(vehicleRepo: vehicleRepo)
        model.send(.accountIdentifierChanged(Self.account))

        model.syncVehicleSelection(vehicle.id, refreshIfLoaded: false)
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.phase, .loaded)
        XCTAssertNotNil(model.state.snapshot)

        model.syncVehicleSelection(nil, refreshIfLoaded: false)
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.phase, .idle)
        XCTAssertNil(model.state.selectedVehicleID)
        XCTAssertNil(model.state.snapshot)

        vehicleRepo.holdsLoad = true
        model.syncVehicleSelection(vehicle.id, refreshIfLoaded: false)
        await LocationRecordingBoundedWaiter.waitUntil("loading 開始待機") { vehicleRepo.waitingCount == 1 }
        XCTAssertEqual(model.state.phase, .loading)

        model.syncVehicleSelection(nil, refreshIfLoaded: false)
        vehicleRepo.holdsLoad = false
        vehicleRepo.resumeAll(with: .success([vehicle]))
        await model.waitUntilIdle()

        XCTAssertEqual(model.state.phase, .idle)
        XCTAssertNil(model.state.selectedVehicleID)
        XCTAssertNil(model.state.snapshot)
    }

    /// 異なる車両 ID への切替時に即座に選択切替・読込が実行されることを検証します。
    ///
    /// 責務: `state.selectedVehicleID != vehicleID` 分岐で対象車両の切替が行われることを確かめます。
    func testSyncDifferentVehicleTransitionsAndLoadsSelectedVehicle() async {
        let vehicleA = VehicleProfile(vin: "JF1ZD8SYNC0000002", name: "Sync B")
        let vehicleB = VehicleProfile(vin: "JF1ZD8SYNC0000003", name: "Sync C")
        let vehicleRepo = AnalysisWorkspaceVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount[Self.account] = [vehicleA, vehicleB]
        let model = makeModel(vehicleRepo: vehicleRepo)
        model.send(.accountIdentifierChanged(Self.account))

        model.syncVehicleSelection(vehicleA.id, refreshIfLoaded: false)
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.selectedVehicleID, vehicleA.id)
        XCTAssertEqual(model.state.vehicleProfile?.id, vehicleA.id)
        XCTAssertEqual(vehicleRepo.loadCallCount, 1)

        model.syncVehicleSelection(vehicleB.id, refreshIfLoaded: false)
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.selectedVehicleID, vehicleB.id)
        XCTAssertEqual(model.state.vehicleProfile?.id, vehicleB.id)
        XCTAssertEqual(vehicleRepo.loadCallCount, 2)
    }

    /// 初回読込中（`.loading`）および再読込中（`isRefreshing`）は同一車両同期が無視されることを検証します。
    ///
    /// 責務: 進行中タスクの重複起動を抑止するガード分岐を確かめます。
    func testSyncSameVehicleSkipsWhileLoadingOrRefreshing() async {
        let vehicle = VehicleProfile(vin: "JF1ZD8SYNC0000004", name: "Sync D")
        let vehicleRepo = AnalysisWorkspaceVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount[Self.account] = [vehicle]
        let model = makeModel(vehicleRepo: vehicleRepo)
        model.send(.accountIdentifierChanged(Self.account))

        vehicleRepo.holdsLoad = true
        model.syncVehicleSelection(vehicle.id, refreshIfLoaded: true)
        await LocationRecordingBoundedWaiter.waitUntil("初回ロード待機") { vehicleRepo.waitingCount == 1 }
        XCTAssertEqual(model.state.phase, .loading)

        model.syncVehicleSelection(vehicle.id, refreshIfLoaded: true)
        XCTAssertEqual(vehicleRepo.loadCallCount, 1)

        vehicleRepo.holdsLoad = false
        vehicleRepo.resumeAll(with: .success([vehicle]))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.phase, .loaded)

        vehicleRepo.holdsLoad = true
        model.syncVehicleSelection(vehicle.id, refreshIfLoaded: true)
        await LocationRecordingBoundedWaiter.waitUntil("リフレッシュ待機") { vehicleRepo.waitingCount == 1 }
        XCTAssertTrue(model.state.isRefreshing)

        model.syncVehicleSelection(vehicle.id, refreshIfLoaded: true)
        XCTAssertEqual(vehicleRepo.loadCallCount, 2)

        vehicleRepo.holdsLoad = false
        vehicleRepo.resumeAll(with: .success([vehicle]))
        await model.waitUntilIdle()
        XCTAssertFalse(model.state.isRefreshing)
    }

    /// 同一車両選択時の `.idle` および `.failed` 状態で、サインイン済みの場合のみ読込が再試行されることを検証します。
    ///
    /// 責務: `shouldTriggerReloadForSameVehicle` の `.idle` / `.failed` 分岐とアカウント有無の判定を確かめます。
    func testSyncSameVehicleInIdleOrFailedDependsOnAccount() async {
        let vehicle = VehicleProfile(vin: "JF1ZD8SYNC0000005", name: "Sync E")
        let vehicleRepo = AnalysisWorkspaceVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount[Self.account] = [vehicle]
        let model = makeModel(vehicleRepo: vehicleRepo)

        // サインアウト中に車両選択だけ反映された状態（.idle）
        model.syncVehicleSelection(vehicle.id, refreshIfLoaded: false)
        model.syncVehicleSelection(vehicle.id, refreshIfLoaded: true)
        XCTAssertEqual(vehicleRepo.loadCallCount, 0)
        XCTAssertEqual(model.state.phase, .idle)

        // サインイン後に同一車両を再同期すると .idle -> .loaded へ進む
        vehicleRepo.loadError = AnalysisWorkspaceVehicleRepositoryFake.StubError.loadFailed
        model.send(.accountIdentifierChanged(Self.account))
        model.syncVehicleSelection(vehicle.id, refreshIfLoaded: false)
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.phase, .failed)
        XCTAssertEqual(vehicleRepo.loadCallCount, 1)

        // .failed 状態でもサインイン済みなら同一車両同期で再試行される
        vehicleRepo.loadError = nil
        model.syncVehicleSelection(vehicle.id, refreshIfLoaded: false)
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.phase, .loaded)
        XCTAssertEqual(vehicleRepo.loadCallCount, 2)

        // サインアウト状態で .failed に留まる場合は再同期されない
        model.send(.accountIdentifierChanged(nil))
        model.state.selectedVehicleID = vehicle.id
        model.state.phase = .failed
        model.syncVehicleSelection(vehicle.id, refreshIfLoaded: true)
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.phase, .failed)
        XCTAssertEqual(vehicleRepo.loadCallCount, 2)
    }

    /// `.loaded` 状態の同一車両同期で `refreshIfLoaded` の真偽に応じて再読込有無が切り替わることを検証します。
    ///
    /// 責務: `case .loaded: return refreshIfLoaded` 分岐を確かめます。
    func testSyncSameVehicleWhenLoadedRespectsRefreshIfLoadedFlag() async {
        let vehicle = VehicleProfile(vin: "JF1ZD8SYNC0000006", name: "Sync F")
        let vehicleRepo = AnalysisWorkspaceVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount[Self.account] = [vehicle]
        let model = makeModel(vehicleRepo: vehicleRepo)
        model.send(.accountIdentifierChanged(Self.account))

        model.syncVehicleSelection(vehicle.id, refreshIfLoaded: false)
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.phase, .loaded)
        XCTAssertEqual(vehicleRepo.loadCallCount, 1)

        model.syncVehicleSelection(vehicle.id, refreshIfLoaded: false)
        await model.waitUntilIdle()
        XCTAssertEqual(vehicleRepo.loadCallCount, 1)

        vehicleRepo.holdsLoad = true
        model.syncVehicleSelection(vehicle.id, refreshIfLoaded: true)
        await LocationRecordingBoundedWaiter.waitUntil("loaded リフレッシュ待機") { vehicleRepo.waitingCount == 1 }
        XCTAssertTrue(model.state.isRefreshing)
        XCTAssertEqual(vehicleRepo.loadCallCount, 2)

        vehicleRepo.holdsLoad = false
        vehicleRepo.resumeAll(with: .success([vehicle]))
        await model.waitUntilIdle()
        XCTAssertFalse(model.state.isRefreshing)
        XCTAssertEqual(model.state.phase, .loaded)
    }

    /// テスト対象の `AnalysisWorkspaceModel` を最小構成の Fake 群で組み立てます。
    ///
    /// 責務: AppShell 同期テストに必要な依存ユースケースを注入します。
    private func makeModel(vehicleRepo: AnalysisWorkspaceVehicleRepositoryFake) -> AnalysisWorkspaceModel {
        let loadUseCase = LoadAnalysisWorkspaceDataUseCase(
            vehicleRepository: vehicleRepo,
            sessionRepository: MutableConnectionSessionRepositoryFake(),
            rawLogRepository: ScriptedSessionLogRawRepository(),
            definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: []),
            capabilityRepository: AnalysisCapabilityRepositoryFake(),
            environmentRepository: AnalysisEnvironmentRepositoryFake(),
            locationRepository: AnalysisLocationRepositoryFake(),
            maintenanceReadPort: AnalysisMaintenanceReadPortFake(),
            roadRegulationPort: AnalysisRoadRegulationSummaryPortFake(),
            now: { [baseDate] in baseDate }
        )
        return AnalysisWorkspaceModel(loadWorkspace: loadUseCase)
    }
}
