import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleManagementModel` の Public DB 同期トリガー（保存時即時・一覧時スティール・編集非破壊・キャンセル）と 2B DID 表示設定を検証します。
@MainActor
final class VehicleManagementPublicMasterSyncTests: XCTestCase {
    /// 車両新規登録・`modelCode`/`modelYear` 変更時に即時同期が起動し、Public DB 失敗時でも登録・保存が成功することを検証します。
    ///
    /// 責務: 非ブロッキング同期の起動条件およびオフライン/リモート障害時の車両登録非阻害を確認します。
    func testSaveTriggersImmediateNonBlockingSyncAndSucceedsWhenRemoteFails() async throws {
        let queue = try DatabaseQueue()
        let defRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
        let syncRepo = try GRDBPublicPIDMasterSyncStateRepository(databaseQueue: queue)
        let remote = RecordingPublicPIDMasterRemote()
        await remote.setError(PublicPIDMasterRemoteError.rateLimited(retryAfterSeconds: 30, errorCode: "ck_7"))

        let syncUseCase = SynchronizePublicPIDMasterUseCase(
            remotePort: remote,
            syncStateRepository: syncRepo,
            definitionRepository: defRepo
        )
        let vehicleRepo = GarageWorkflowVehicleRepositoryFake()
        let model = makeModel(vehicleRepo: vehicleRepo, defRepo: defRepo, syncUseCase: syncUseCase)
        model.send(.accountIdentifierChanged("acc-1"))
        try await waitUntil { model.state.phase == .idle }

        model.send(.manualRegistrationRequested)
        let zd8 = VehicleProfile(
            id: VehicleID(),
            vin: "JF1ZD8A11P9000001",
            name: "BRZ",
            modelYear: 2024,
            modelCode: "ZD8"
        )
        model.send(.vehicleSaved(zd8))

        try await waitUntilAsync {
            let queries = await remote.queries
            return !model.state.isSaving && queries.contains { $0.vehicleModelCode == "ZD8" }
        }
        XCTAssertNil(model.state.editorFailureKey)
        XCTAssertEqual(model.state.vehicles.map(\.id), [zd8.id])

        // 同期完了後もタスク辞書はクリーンアップされ、次回の同車両・同属性保存では既に試み済みのため即時再同期しない
        try await waitUntil { model.publicMasterSyncTasks.isEmpty }
        let countBeforeSameSave = await remote.queries.count
        model.send(.editRequested(zd8.id))
        var renamed = zd8
        renamed.name = "BRZ Updated"
        model.send(.vehicleSaved(renamed))
        try await waitUntil { !model.state.isSaving && model.state.vehicles.first?.name == "BRZ Updated" }
        let countAfterSameSave = await remote.queries.count
        XCTAssertEqual(countAfterSameSave, countBeforeSameSave)
    }

    /// M-1: 既存車両の `modelCode`/`modelYear` 変更時は即時同期が起動し、完了後に `specialPIDModelCodeByVehicleID` が更新されることを検証します。
    ///
    /// 責務: 車両属性変更時の TTL 非依存即時同期と非同期同期完了後の `specialPIDModelCodeByVehicleID` 更新を確認します。
    func testExistingVehicleModelCodeOrModelYearChangeTriggersImmediateSyncAndUpdatesSettingsMap() async throws {
        let queue = try DatabaseQueue()
        let defRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
        let syncRepo = try GRDBPublicPIDMasterSyncStateRepository(databaseQueue: queue)
        let remote = RecordingPublicPIDMasterRemote()
        let syncUseCase = SynchronizePublicPIDMasterUseCase(
            remotePort: remote,
            syncStateRepository: syncRepo,
            definitionRepository: defRepo
        )
        let vehicle = VehicleProfile(vin: "JF1ZD8A11P9000001", name: "BRZ", modelYear: 2024, modelCode: "ZD8")
        let vehicleRepo = GarageWorkflowVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount["acc-1"] = [vehicle]
        let capRepo = ScriptedVehiclePIDCapabilityRepository(capabilitiesByVehicle: [
            vehicle.id: [
                VehiclePIDCapability(
                    vehicleID: vehicle.id,
                    request: OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0),
                    isCollectionEnabled: true,
                    discoveredAt: Date()
                )
            ]
        ])
        let capabilityModel = makeModel(
            vehicleRepo: vehicleRepo,
            defRepo: defRepo,
            syncUseCase: syncUseCase,
            pidCapabilityRepository: capRepo
        )
        capabilityModel.send(.accountIdentifierChanged("acc-1"))
        try await waitUntil { capabilityModel.state.vehicles.count == 1 && capabilityModel.publicMasterSyncTasks.isEmpty }
        let zn8Def = OBDPIDDefinition(
            service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8,
            vehicleModelCode: "ZN8", nameKey: "pid.zn8.1029",
            requiredByteCount: 2, formula: "s16(A, B)", unit: "deg",
            minimumValue: nil, maximumValue: nil, sourceURI: "projectzd8://test", revision: 1
        )
        await remote.setDefinitions([zn8Def])

        capabilityModel.send(.editRequested(vehicle.id))
        var modelCodeChanged = vehicle
        modelCodeChanged.modelCode = "ZN8"
        capabilityModel.send(.vehicleSaved(modelCodeChanged))
        try await waitUntilAsync {
            let queries = await remote.queries
            return queries.contains { $0.vehicleModelCode == "ZN8" } && capabilityModel.publicMasterSyncTasks.isEmpty
        }
        XCTAssertEqual(capabilityModel.state.specialPIDModelCodeByVehicleID[vehicle.id], "ZN8")

        // modelYear 変更時も同型式コードで即時同期が再起動されること
        let queriesBeforeYearChange = await remote.queries.count
        capabilityModel.send(.editRequested(vehicle.id))
        var modelYearChanged = modelCodeChanged
        modelYearChanged.modelYear = 2025
        capabilityModel.send(.vehicleSaved(modelYearChanged))
        try await waitUntilAsync {
            let count = await remote.queries.count
            return count == queriesBeforeYearChange + 1 && capabilityModel.publicMasterSyncTasks.isEmpty
        }
    }

    /// `loadVehicles` 完了後の `executeIfStale` が `state.editingVehicle` を破壊せず、アカウント切替時に進行中タスクをキャンセルすることを検証します。
    ///
    /// 責務: 編集中ドラフト非破壊、24h TTL スティール同期、アカウント切替時の `publicMasterSyncTasks` キャンセルを確認します。
    func testLoadVehiclesTriggersStaleSyncWithoutClobberingDraftAndCancelsOnAccountSwitch() async throws {
        let queue = try DatabaseQueue()
        let defRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
        let syncRepo = try GRDBPublicPIDMasterSyncStateRepository(databaseQueue: queue)
        let remote = RecordingPublicPIDMasterRemote()
        await remote.setHoldContinuation(true)

        let vehicle = VehicleProfile(vin: "JF1ZD8A11P9000001", name: "BRZ", modelYear: 2023, modelCode: "ZD8")
        let vehicleRepo = GarageWorkflowVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount["acc-1"] = [vehicle]

        let syncUseCase = SynchronizePublicPIDMasterUseCase(
            remotePort: remote,
            syncStateRepository: syncRepo,
            definitionRepository: defRepo
        )
        let model = makeModel(vehicleRepo: vehicleRepo, defRepo: defRepo, syncUseCase: syncUseCase)
        model.send(.accountIdentifierChanged("acc-1"))
        try await waitUntilAsync {
            let count = await remote.queries.count
            return count == 1 && !model.publicMasterSyncTasks.isEmpty
        }

        // 編集中ドラフトを保持した状態で同期を完了させても editingVehicle が保持される
        model.send(.editRequested(vehicle.id))
        var draft = try XCTUnwrap(model.state.editingVehicle)
        draft.name = "Unsaved Draft"
        model.state.editingVehicle = draft

        await remote.resumeHeld()
        try await waitUntil { model.publicMasterSyncTasks.isEmpty }
        XCTAssertEqual(model.state.editingVehicle?.name, "Unsaved Draft")

        // アカウント切替時は別アカウントタスクが残らない
        await remote.setHoldContinuation(true)
        model.send(.refreshRequested)
        model.send(.accountIdentifierChanged("acc-2"))
        XCTAssertTrue(model.publicMasterSyncTasks.isEmpty)
        await remote.resumeHeld()
    }

    /// `VehiclePIDSettingsFlow` が複数型式の同一 `OBDPIDRequest` 競合時に車両の `modelCode` 一致定義を優先し、2B DID を整形することを検証します。
    ///
    /// 責務: `code-reviewer M-2` の型式優先解決および `VehiclePIDSelectionContent` の 16bit DID / ECU ヘッダー表記を確認します。
    func testSettingsFlowPrioritizesVehicleModelCodeAndFormatsExtendedDID() throws {
        let vehicle = VehicleProfile(vin: "JF1ZN8A0000000001", name: "GR86", modelCode: "ZN8")
        let req = OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0)
        let zd8Def = OBDPIDDefinition(
            service: 0x22, pid: 0x1029, header: 0x7B0, vehicleModelCode: "ZD8",
            nameKey: "pid.zd8.1029", requiredByteCount: 2, formula: "s16(A, B)",
            unit: "deg", minimumValue: nil, maximumValue: nil, sourceURI: "projectzd8://test", revision: 5
        )
        let zn8Def = OBDPIDDefinition(
            service: 0x22, pid: 0x1029, header: 0x7B0, vehicleModelCode: "ZN8",
            nameKey: "pid.zn8.1029", requiredByteCount: 2, formula: "s16(A, B)",
            unit: "deg", minimumValue: nil, maximumValue: nil, sourceURI: "projectzd8://test", revision: 1
        )
        let capRepo = ScriptedVehiclePIDCapabilityRepository(capabilitiesByVehicle: [
            vehicle.id: [
                VehiclePIDCapability(vehicleID: vehicle.id, request: req, isCollectionEnabled: true, discoveredAt: Date())
            ]
        ])
        let defRepo = StubOBDPIDDefinitionRepository(definitions: [zd8Def, zn8Def])
        let flow = VehiclePIDSettingsFlow(pidCapabilityRepository: capRepo, pidDefinitionRepository: defRepo)

        var state = VehicleManagementState()
        state.vehicles = [vehicle]
        flow.apply(.pidSettingsRequested(vehicle.id), to: &state)
        XCTAssertEqual(state.pidSelectionItems.first?.nameKey, "pid.zn8.1029")
        XCTAssertEqual(state.pidSelectionItems.first?.vehicleModelCode, "ZN8")
        XCTAssertEqual(flow.specialModelCodes(for: [vehicle]), [vehicle.id: "ZN8"])

        let text = VehiclePIDSelectionContent.servicePIDText(req)
        XCTAssertTrue(text.contains("22"))
        XCTAssertTrue(text.contains("1029"))
        XCTAssertTrue(text.contains("7B0"))
    }

    private func makeModel(
        vehicleRepo: GarageWorkflowVehicleRepositoryFake,
        defRepo: GRDBOBDPIDDefinitionRepository,
        syncUseCase: SynchronizePublicPIDMasterUseCase,
        pidCapabilityRepository: (any VehiclePIDCapabilityRepository)? = nil
    ) -> VehicleManagementModel {
        let identify = IdentifyVehicleForConnectionUseCase(
            identification: DemoVehicleIdentificationAdapter()
        )
        return VehicleManagementModel(
            state: VehicleManagementState(),
            repository: vehicleRepo,
            identifyForConnection: identify,
            photoImporter: GarageWorkflowPhotoImporterFake(),
            specificationLookupPort: StubVehicleSpecificationLookupPort(),
            documentOCRPort: StubVehicleDocumentOCRPort(),
            specificationExtractionPort: StubVehicleSpecificationExtractionPort(),
            webPageTextFetchPort: StubVehicleWebPageTextFetchPort(),
            localeProvider: { Locale(identifier: "en_US") },
            pidCapabilityRepository: pidCapabilityRepository,
            pidDefinitionRepository: defRepo,
            synchronizePublicPIDMaster: syncUseCase
        )
    }

    private func waitUntil(
        timeoutSeconds: TimeInterval = 2,
        condition: @MainActor () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while !condition() {
            if Date() > deadline {
                XCTFail("非同期条件の待機がタイムアウトしました")
                return
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    private func waitUntilAsync(
        timeoutSeconds: TimeInterval = 2,
        condition: @MainActor () async -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while await !condition() {
            if Date() > deadline {
                XCTFail("非同期条件の待機がタイムアウトしました")
                return
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }
}

private actor RecordingPublicPIDMasterRemote: PublicPIDMasterRemotePort {
    private(set) var queries: [(vehicleModelCode: String, afterRevision: Int)] = []
    private var error: (any Error)?
    private var definitionsToReturn: [OBDPIDDefinition] = []
    private var holdContinuation = false
    private var continuations: [CheckedContinuation<Void, Never>] = []

    func setError(_ value: (any Error)?) {
        error = value
    }

    func setDefinitions(_ definitions: [OBDPIDDefinition]) {
        definitionsToReturn = definitions
    }

    func setHoldContinuation(_ value: Bool) {
        holdContinuation = value
    }

    func resumeHeld() {
        holdContinuation = false
        let pending = continuations
        continuations.removeAll()
        pending.forEach { $0.resume() }
    }

    func fetchDefinitions(vehicleModelCode: String, afterRevision: Int) async throws -> PublicPIDMasterFetchResult {
        queries.append((vehicleModelCode, afterRevision))
        if holdContinuation {
            await withCheckedContinuation { continuation in
                continuations.append(continuation)
            }
        }
        if let error { throw error }
        let matched = definitionsToReturn.filter { $0.vehicleModelCode == vehicleModelCode }
        return PublicPIDMasterFetchResult(validDefinitions: matched)
    }
}
