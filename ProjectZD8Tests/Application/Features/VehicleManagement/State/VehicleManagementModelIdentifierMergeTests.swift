import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleManagementModel` の確認待ち OBD 識別子を既存未紐づけ車両へマージするワークフローを検証します。
@MainActor
final class VehicleManagementModelIdentifierMergeTests: XCTestCase {
    private static let account = "identifier-merge-account"
    private static let endpoint = VehicleRecordingCoordinatorHarness.endpoint

    private enum StubError: Error {
        case sessionAssignmentFailed
    }

    /// モデルと録画用スパイ群を組み立て、サインイン完了状態まで待機します。
    private func makeSignedInModel(
        repository: GarageWorkflowVehicleRepositoryFake,
        remoteStore: GarageWorkflowRemoteStoreFake? = nil,
        snapshot: VehicleIdentificationSnapshot,
        initialVehicles: [VehicleProfile],
        pidCapabilityRepository: (any VehiclePIDCapabilityRepository)? = nil,
        pidDefinitionRepository: (any OBDPIDDefinitionRepository)? = nil,
        didResolve: @escaping @MainActor (VehicleProfile, OBDConnectionEndpoint, VehicleIdentificationSnapshot) -> Void = { _, _, _ in },
        didUpdateRegistered: @escaping @MainActor (VehicleProfile) -> Void = { _ in },
        didRegisterVehicle: @escaping @MainActor (VehicleProfile, String) throws -> Void = { _, _ in },
        willBeginIdentification: @escaping @MainActor () -> Void = {},
        didEndIdentification: @escaping @MainActor () -> Void = {}
    ) async throws -> VehicleManagementModel {
        repository.vehiclesByAccount[Self.account] = initialVehicles
        let syncUseCase = remoteStore.map { SynchronizeVehiclesUseCase(localRepository: repository, remoteStore: $0) }
        let port = ScriptedVehicleIdentificationPort(result: .success(snapshot))
        let model = VehicleManagementModel(
            state: VehicleManagementState(),
            repository: repository,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(identification: port),
            photoImporter: GarageWorkflowPhotoImporterFake(),
            pidCapabilityRepository: pidCapabilityRepository,
            pidDefinitionRepository: pidDefinitionRepository,
            synchronizeVehicles: syncUseCase,
            connectionVehicleDidResolve: didResolve,
            registeredVehicleDidUpdate: didUpdateRegistered,
            vehicleDidRegister: didRegisterVehicle,
            connectionIdentificationWillBegin: willBeginIdentification,
            connectionIdentificationDidEnd: didEndIdentification
        )
        model.send(.accountIdentifierChanged(Self.account))
        try await BLEBoundedWaiter.waitUntil("初回読込") { model.state.hasLoadedVehicles }
        return model
    }

    /// 観測 VIN ありの確認待ち識別子を既存車両へマージすると、保存後に `vehicleDidRegister` と
    /// `connectionVehicleDidResolve` のみが発火し、`registeredVehicleDidUpdate` が二重発火しないことを検証します。
    ///
    /// 責務: 実行順序、ID/プロフィール維持、`registeredVehicleDidUpdate` 非発火、アダプター占有解放を確認します。
    func testMergeWithObservedVINCallsVehicleDidRegisterAndResolvesWithoutRegisteredUpdate() async throws {
        let repo = GarageWorkflowVehicleRepositoryFake()
        let unlinked = VehicleProfile(
            id: VehicleID(),
            vin: "",
            obdIdentifier: nil,
            name: "Manual BRZ",
            updatedAt: Date(timeIntervalSince1970: 100),
            modelCode: "ZC6"
        )
        let snapshot = VehicleIdentificationSnapshot(
            vin: "JF1ZD8A11P9000001",
            obdIdentifier: "OBD-ZD8",
            fields: [],
            observedAt: Date(timeIntervalSince1970: 500)
        )
        var events: [String] = []
        var resolvedVehicle: VehicleProfile?
        var registeredVehicle: VehicleProfile?
        var updatedCount = 0

        let model = try await makeSignedInModel(
            repository: repo,
            snapshot: snapshot,
            initialVehicles: [unlinked],
            didResolve: { vehicle, _, _ in
                events.append("resolved")
                resolvedVehicle = vehicle
            },
            didUpdateRegistered: { _ in
                updatedCount += 1
                events.append("registeredUpdated")
            },
            didRegisterVehicle: { vehicle, _ in
                events.append("vehicleDidRegister")
                registeredVehicle = vehicle
            },
            willBeginIdentification: { events.append("willBegin") },
            didEndIdentification: { events.append("didEnd") }
        )

        model.send(.identifyRequested(Self.endpoint))
        try await BLEBoundedWaiter.waitUntil("確認待ち") { model.state.phase == .confirmingIdentification }

        model.send(.linkPendingIdentificationToExistingVehicle(unlinked.id))
        try await BLEBoundedWaiter.waitUntil("マージ完了") { model.state.phase == .readyToConnect }

        XCTAssertEqual(events, ["willBegin", "vehicleDidRegister", "resolved", "didEnd"])
        XCTAssertEqual(updatedCount, 0)
        XCTAssertEqual(resolvedVehicle?.id, unlinked.id)
        XCTAssertEqual(resolvedVehicle?.vin, "JF1ZD8A11P9000001")
        XCTAssertEqual(resolvedVehicle?.obdIdentifier, "OBD-ZD8")
        XCTAssertEqual(resolvedVehicle?.modelCode, "ZC6")
        XCTAssertEqual(registeredVehicle?.id, unlinked.id)
        XCTAssertEqual(model.state.connectionVehicle?.id, unlinked.id)
        XCTAssertNil(model.state.pendingIdentification)
        XCTAssertNil(model.state.connectionEndpoint)
        XCTAssertNil(model.state.failureKey)
        XCTAssertEqual(repo.vehiclesByAccount[Self.account]?.first?.vin, "JF1ZD8A11P9000001")
    }

    /// 非 VIN 識別子のマージでは `vehicleDidRegister` が呼ばれず、観測 VIN ありで紐付け失敗時は `garage.error.session_assignment` を保持することを検証します。
    ///
    /// 責務: 非 VIN 時のセッション紐付けスキップと、紐付け失敗時のエラーキー保持を確認します。
    func testNonVINMergeSkipsSessionAssignmentAndAssignmentFailureSetsErrorKey() async throws {
        // 1. 非 VIN の場合 vehicleDidRegister は呼ばれない
        let nonVINRepo = GarageWorkflowVehicleRepositoryFake()
        let unlinked1 = VehicleProfile(vin: "", obdIdentifier: nil, name: "Track")
        let nonVINSnapshot = VehicleIdentificationSnapshot(vin: nil, obdIdentifier: "OBD-TRACK", fields: [], observedAt: Date())
        var didRegisterCount = 0
        let nonVINModel = try await makeSignedInModel(
            repository: nonVINRepo,
            snapshot: nonVINSnapshot,
            initialVehicles: [unlinked1],
            didRegisterVehicle: { _, _ in didRegisterCount += 1 }
        )
        nonVINModel.send(.identifyRequested(Self.endpoint))
        try await BLEBoundedWaiter.waitUntil("確認待ち1") { nonVINModel.state.phase == .confirmingIdentification }
        nonVINModel.send(.linkPendingIdentificationToExistingVehicle(unlinked1.id))
        try await BLEBoundedWaiter.waitUntil("マージ完了1") { nonVINModel.state.phase == .readyToConnect }
        XCTAssertEqual(didRegisterCount, 0)
        XCTAssertNil(nonVINModel.state.failureKey)
        XCTAssertEqual(nonVINModel.state.connectionVehicle?.obdIdentifier, "OBD-TRACK")

        // 2. 観測 VIN ありで vehicleDidRegister が失敗した場合、同期失敗があっても garage.error.session_assignment を維持する
        let vinRepo = GarageWorkflowVehicleRepositoryFake()
        let remote = GarageWorkflowRemoteStoreFake()
        remote.error = GarageWorkflowRemoteStoreFake.StubError.syncFailed
        let unlinked2 = VehicleProfile(vin: "", obdIdentifier: nil, name: "Road")
        let vinSnapshot = VehicleIdentificationSnapshot(vin: "JF1ZD8A11P9000002", obdIdentifier: nil, fields: [], observedAt: Date())
        let vinModel = try await makeSignedInModel(
            repository: vinRepo,
            remoteStore: remote,
            snapshot: vinSnapshot,
            initialVehicles: [unlinked2],
            didRegisterVehicle: { _, _ in throw StubError.sessionAssignmentFailed }
        )
        vinModel.send(.identifyRequested(Self.endpoint))
        try await BLEBoundedWaiter.waitUntil("確認待ち2") { vinModel.state.phase == .confirmingIdentification }
        vinModel.send(.linkPendingIdentificationToExistingVehicle(unlinked2.id))
        try await BLEBoundedWaiter.waitUntil("マージ完了2") {
            vinModel.state.phase == .readyToConnect && vinModel.state.failureKey != nil
        }
        XCTAssertEqual(vinModel.state.failureKey, "garage.error.session_assignment")
    }

    /// 保存失敗や重複衝突時に `.confirmingIdentification`・識別情報・占有状態が維持され、二重送信がガードされ、再試行で成功することを検証します。
    ///
    /// 責務: 失敗時の先行状態更新なし、占有継続、`isPersistenceBusy` ガード、再試行成功を確認します。
    func testFailurePreservesConfirmationAndOccupancyAllowsRetryAndGuardsDoubleSubmit() async throws {
        let repo = GarageWorkflowVehicleRepositoryFake()
        let unlinked = VehicleProfile(vin: "", obdIdentifier: nil, name: "Manual")
        let alreadyLinked = VehicleProfile(vin: "TAKEN-VIN", obdIdentifier: nil, name: "Already Linked")
        let snapshot = VehicleIdentificationSnapshot(vin: "JF1ZD8A11P9000099", obdIdentifier: nil, fields: [], observedAt: Date())
        var endCount = 0

        let model = try await makeSignedInModel(
            repository: repo,
            snapshot: snapshot,
            initialVehicles: [unlinked, alreadyLinked],
            didEndIdentification: { endCount += 1 }
        )
        model.send(.identifyRequested(Self.endpoint))
        try await BLEBoundedWaiter.waitUntil("確認待ち") { model.state.phase == .confirmingIdentification }

        // 1. 既に VIN がある別車両を選ぶと衝突エラーとなり、確認待ち・占有が維持される
        model.send(.linkPendingIdentificationToExistingVehicle(alreadyLinked.id))
        try await BLEBoundedWaiter.waitUntil("衝突失敗") {
            !model.state.isSaving && model.state.failureKey == "garage.error.identifier_link"
        }
        XCTAssertEqual(model.state.phase, .confirmingIdentification)
        XCTAssertEqual(model.state.pendingIdentification, snapshot)
        XCTAssertEqual(model.state.connectionEndpoint, Self.endpoint)
        XCTAssertEqual(endCount, 0)

        // 2. 保存失敗時も確認待ち・占有が維持され、かつ保存中は二重送信を無視する
        repo.saveError = GarageWorkflowVehicleRepositoryFake.StubError.saveFailed
        var saveStarted = false
        repo.onSaveStarted = { saveStarted = true }
        model.send(.linkPendingIdentificationToExistingVehicle(unlinked.id))
        XCTAssertTrue(model.state.isSaving)
        try await BLEBoundedWaiter.waitUntil("保存開始") { saveStarted }

        model.send(.linkPendingIdentificationToExistingVehicle(unlinked.id))
        XCTAssertEqual(repo.saveCallCount, 1)

        repo.resumeSave()
        try await BLEBoundedWaiter.waitUntil("保存失敗") {
            !model.state.isSaving && model.state.failureKey == "garage.error.save"
        }
        XCTAssertEqual(model.state.phase, .confirmingIdentification)
        XCTAssertEqual(model.state.vehicles.first(where: { $0.id == unlinked.id })?.vin, "")
        XCTAssertEqual(endCount, 0)

        // 3. エラー解除後に再試行すると成功し、占有が終了する
        repo.saveError = nil
        model.send(.linkPendingIdentificationToExistingVehicle(unlinked.id))
        try await BLEBoundedWaiter.waitUntil("再試行成功") { model.state.phase == .readyToConnect }
        XCTAssertEqual(endCount, 1)
        XCTAssertNil(model.state.failureKey)
        XCTAssertEqual(model.state.vehicles.first(where: { $0.id == unlinked.id })?.vin, "JF1ZD8A11P9000099")
    }

    /// 未サインイン・非確認待ちフェーズ・キュー待機中の状態遷移でマージが誤実行されないことを検証します。
    ///
    /// 責務: アカウント不在ガード、確認待ち以外のフェーズガード、待機中遷移による `activeMergeContext` 中断を確認します。
    func testMergeGuardsRejectInvalidAccountOrPhaseAndAbortWhenPhaseChangesBeforeExecution() async throws {
        let repo = GarageWorkflowVehicleRepositoryFake()
        let unlinked = VehicleProfile(vin: "", obdIdentifier: nil, name: "Manual")
        let snapshot = VehicleIdentificationSnapshot(vin: "JF1ZD8A11P9000101", fields: [], observedAt: Date())

        // 1. 未サインイン時は実行しない
        let signedOutModel = VehicleManagementModel(
            state: VehicleManagementState(),
            repository: repo,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(
                identification: ScriptedVehicleIdentificationPort(result: .success(snapshot))
            ),
            photoImporter: GarageWorkflowPhotoImporterFake()
        )
        signedOutModel.send(.linkPendingIdentificationToExistingVehicle(unlinked.id))
        try await BLEBoundedWaiter.settle()
        XCTAssertEqual(repo.saveCallCount, 0)
        XCTAssertFalse(signedOutModel.state.isSaving)

        // 2. サインイン済みでも .idle フェーズでは無視し、待機中に .registering へ変わると保存せず終了する
        let model = try await makeSignedInModel(
            repository: repo,
            snapshot: snapshot,
            initialVehicles: [unlinked]
        )
        model.send(.linkPendingIdentificationToExistingVehicle(unlinked.id))
        try await BLEBoundedWaiter.settle()
        XCTAssertEqual(repo.saveCallCount, 0)

        var uploadStarted = false
        repo.onSaveStarted = { uploadStarted = true }
        model.startUploadTargets([unlinked], expectedAccount: Self.account, expectedGeneration: 1)
        try await BLEBoundedWaiter.waitUntil("アップロード待機") { uploadStarted }

        model.send(.identifyRequested(Self.endpoint))
        try await BLEBoundedWaiter.waitUntil("確認待ち") { model.state.phase == .confirmingIdentification }
        model.send(.linkPendingIdentificationToExistingVehicle(unlinked.id))
        XCTAssertTrue(model.state.isSaving)

        // 保存中は .identificationConfirmed もガードされ、確認待ちフェーズのままとなる
        model.send(.identificationConfirmed)
        XCTAssertEqual(model.state.phase, .confirmingIdentification)
        XCTAssertTrue(model.state.isSaving)

        // キュー待機中に別経路でフェーズが変化した場合、先行タスク解除後の activeMergeContext で中断し isSaving を解除する
        let pendingMergeTask = try XCTUnwrap(model.persistenceTask)
        model.state.phase = .idle
        repo.resumeSave()
        await pendingMergeTask.value
        XCTAssertFalse(model.state.isSaving)
        XCTAssertEqual(repo.saveCallCount, 1)
        XCTAssertEqual(model.state.phase, .idle)
        XCTAssertEqual(repo.vehiclesByAccount[Self.account]?.first?.vin, "")
    }

    /// 先行ストレージタスク待機中のアカウント切替で、キュー内マージが `activeMergeContext` で中断されることを検証します。
    ///
    /// 責務: 待機中のアカウント切替により `saveVehicle` が呼ばれず、新アカウント状態が汚染されないことを確認します。
    func testQueuedMergeAbortsWithoutSavingWhenAccountSwitchesBeforeExecution() async throws {
        let repo = GarageWorkflowVehicleRepositoryFake()
        let unlinked = VehicleProfile(vin: "", obdIdentifier: nil, name: "Manual")
        let otherAccountVehicle = VehicleProfile(vin: "OTHER-VIN", name: "Other Account")
        repo.vehiclesByAccount["other-account"] = [otherAccountVehicle]
        let snapshot = VehicleIdentificationSnapshot(vin: "JF1ZD8A11P9000104", fields: [], observedAt: Date())
        let model = try await makeSignedInModel(
            repository: repo,
            snapshot: snapshot,
            initialVehicles: [unlinked]
        )

        var uploadStarted = false
        repo.onSaveStarted = { uploadStarted = true }
        model.startUploadTargets([unlinked], expectedAccount: Self.account, expectedGeneration: 1)
        try await BLEBoundedWaiter.waitUntil("アップロード待機") { uploadStarted }

        model.send(.identifyRequested(Self.endpoint))
        try await BLEBoundedWaiter.waitUntil("確認待ち") { model.state.phase == .confirmingIdentification }
        model.send(.linkPendingIdentificationToExistingVehicle(unlinked.id))
        XCTAssertTrue(model.state.isSaving)
        let queuedTask = try XCTUnwrap(model.storageTasksByAccount[Self.account])

        model.send(.accountIdentifierChanged("other-account"))
        try await BLEBoundedWaiter.waitUntil("他アカウント読込") {
            model.state.hasLoadedVehicles && model.state.vehicles == [otherAccountVehicle]
        }

        repo.resumeSave()
        await queuedTask.value

        XCTAssertEqual(repo.saveCallCount, 1)
        XCTAssertEqual(repo.vehiclesByAccount[Self.account]?.first?.vin, "")
        XCTAssertEqual(model.state.vehicles, [otherAccountVehicle])
        XCTAssertEqual(model.state.phase, .idle)
        XCTAssertFalse(model.state.isSaving)
        XCTAssertNil(model.state.failureKey)
    }

    /// `CancellationError` 時とマージ保存中のアカウント切替時に旧アカウントの失敗や保存結果が新状態を汚染しないことを検証します。
    ///
    /// 責務: キャンセル時の `isSaving` 解除とエラー非表示、アカウント切替時の結果破棄と占有解放を確認します。
    func testMergeCancellationAndAccountSwitchDoNotPolluteState() async throws {
        let repo = GarageWorkflowVehicleRepositoryFake()
        let unlinked = VehicleProfile(vin: "", obdIdentifier: nil, name: "Manual")
        let snapshot = VehicleIdentificationSnapshot(vin: "JF1ZD8A11P9000102", fields: [], observedAt: Date())
        var endCount = 0
        let model = try await makeSignedInModel(
            repository: repo,
            snapshot: snapshot,
            initialVehicles: [unlinked],
            didEndIdentification: { endCount += 1 }
        )

        model.send(.identifyRequested(Self.endpoint))
        try await BLEBoundedWaiter.waitUntil("確認待ち") { model.state.phase == .confirmingIdentification }

        // 1. 同一アカウントで CancellationError 発生 → isSaving 解除・エラーなし・確認待ち維持
        repo.saveError = CancellationError()
        model.send(.linkPendingIdentificationToExistingVehicle(unlinked.id))
        try await BLEBoundedWaiter.waitUntil("キャンセル復帰") { !model.state.isSaving && repo.saveCallCount == 1 }
        XCTAssertEqual(model.state.phase, .confirmingIdentification)
        XCTAssertNil(model.state.failureKey)
        XCTAssertEqual(endCount, 0)

        // 2. 保存途中でアカウント切替 → 新アカウントの状態を一切汚染しない
        repo.saveError = nil
        let otherAccountVehicle = VehicleProfile(vin: "OTHER-VIN", name: "Other Account")
        repo.vehiclesByAccount["other-account"] = [otherAccountVehicle]
        var saveStarted = false
        repo.onSaveStarted = { saveStarted = true }
        model.send(.linkPendingIdentificationToExistingVehicle(unlinked.id))
        try await BLEBoundedWaiter.waitUntil("保存待機") { saveStarted }

        model.send(.accountIdentifierChanged("other-account"))
        try await BLEBoundedWaiter.waitUntil("他アカウント読込") {
            model.state.hasLoadedVehicles && model.state.vehicles == [otherAccountVehicle]
        }
        repo.resumeSave()
        try await BLEBoundedWaiter.settle()

        XCTAssertEqual(model.state.vehicles, [otherAccountVehicle])
        XCTAssertEqual(model.state.phase, .idle)
        XCTAssertFalse(model.state.isSaving)
        XCTAssertNil(model.state.failureKey)
        XCTAssertEqual(endCount, 1)
    }

    /// PID 定義・対応リポジトリ注入時に ZD8 VIN マージ後の `specialPIDModelCodeByVehicleID` が更新されることを検証します。
    ///
    /// 責務: `applyMergedVehicle` 内の車種専用 PID 型式解決パスが正しく状態へ反映されることを確認します。
    func testMergeUpdatesSpecialPIDModelCodesWhenPIDRepositoriesAreConfigured() async throws {
        let repo = GarageWorkflowVehicleRepositoryFake()
        let unlinked = VehicleProfile(vin: "", obdIdentifier: nil, name: "BRZ Manual")
        let zd8Request = OBDPIDRequest(service: 0x21, pid: 0x02)
        let pidCaps = ScriptedVehiclePIDCapabilityRepository(capabilitiesByVehicle: [
            unlinked.id: [
                VehiclePIDCapability(
                    vehicleID: unlinked.id,
                    request: zd8Request,
                    isCollectionEnabled: true,
                    discoveredAt: Date(timeIntervalSince1970: 1)
                )
            ]
        ])
        let pidDefs = StubOBDPIDDefinitionRepository(definitions: [
            OBDPIDDefinition(
                service: zd8Request.service,
                pid: zd8Request.pid,
                vehicleModelCode: "ZD8",
                nameKey: "test.zd8.pid",
                requiredByteCount: 1,
                formula: "A",
                unit: "unit",
                minimumValue: 0,
                maximumValue: 255,
                sourceURI: "test://zd8",
                revision: 1
            )
        ])
        let snapshot = VehicleIdentificationSnapshot(vin: "JF1ZD8A11P9000103", fields: [], observedAt: Date())
        let model = try await makeSignedInModel(
            repository: repo,
            snapshot: snapshot,
            initialVehicles: [unlinked],
            pidCapabilityRepository: pidCaps,
            pidDefinitionRepository: pidDefs
        )

        model.send(.identifyRequested(Self.endpoint))
        try await BLEBoundedWaiter.waitUntil("確認待ち") { model.state.phase == .confirmingIdentification }
        model.send(.linkPendingIdentificationToExistingVehicle(unlinked.id))
        try await BLEBoundedWaiter.waitUntil("マージ完了") { model.state.phase == .readyToConnect }

        XCTAssertEqual(model.state.specialPIDModelCodeByVehicleID[unlinked.id], "ZD8")
    }

    /// マージ後の事後同期成功時に `specialModelCodes` 更新クロージャが実行され状態へ反映されることを検証します。
    ///
    /// 責務: `applyPostSaveSyncOutcome` 経由で同期後の新規 ZD8 車両の専用 PID 型式が更新されることを確認します。
    func testMergePostSaveSyncSuccessUpdatesSpecialPIDModelCodes() async throws {
        let repo = GarageWorkflowVehicleRepositoryFake()
        let remote = GarageWorkflowRemoteStoreFake()
        let unlinked = VehicleProfile(
            id: VehicleID(),
            vin: "",
            obdIdentifier: nil,
            name: "Other Car",
            updatedAt: Date(timeIntervalSince1970: 100)
        )
        let remoteZD8 = VehicleProfile(
            id: VehicleID(),
            vin: "JF1ZD8A11P9000205",
            obdIdentifier: nil,
            name: "Remote BRZ",
            updatedAt: Date(timeIntervalSince1970: 200)
        )
        let zd8Request = OBDPIDRequest(service: 0x21, pid: 0x02)
        let pidCaps = ScriptedVehiclePIDCapabilityRepository(capabilitiesByVehicle: [
            remoteZD8.id: [
                VehiclePIDCapability(
                    vehicleID: remoteZD8.id,
                    request: zd8Request,
                    isCollectionEnabled: true,
                    discoveredAt: Date(timeIntervalSince1970: 1)
                )
            ]
        ])
        let pidDefs = StubOBDPIDDefinitionRepository(definitions: [
            OBDPIDDefinition(
                service: zd8Request.service,
                pid: zd8Request.pid,
                vehicleModelCode: "ZD8",
                nameKey: "test.zd8.pid",
                requiredByteCount: 1,
                formula: "A",
                unit: "unit",
                minimumValue: 0,
                maximumValue: 255,
                sourceURI: "test://zd8",
                revision: 1
            )
        ])
        let snapshot = VehicleIdentificationSnapshot(vin: "OTHERVIN000000205", fields: [], observedAt: Date())
        let model = try await makeSignedInModel(
            repository: repo,
            remoteStore: remote,
            snapshot: snapshot,
            initialVehicles: [unlinked],
            pidCapabilityRepository: pidCaps,
            pidDefinitionRepository: pidDefs
        )

        model.send(.identifyRequested(Self.endpoint))
        try await BLEBoundedWaiter.waitUntil("確認待ち") { model.state.phase == .confirmingIdentification }
        remote.snapshot = VehicleRemoteCatalogSnapshot(vehicles: [remoteZD8], changeTag: "tag-2")

        model.send(.linkPendingIdentificationToExistingVehicle(unlinked.id))
        let mergeTask = try XCTUnwrap(model.persistenceTask)
        await mergeTask.value

        XCTAssertEqual(model.state.phase, .readyToConnect)
        XCTAssertEqual(model.state.specialPIDModelCodeByVehicleID, [remoteZD8.id: "ZD8"])
        XCTAssertEqual(Set(model.state.vehicles.map(\.id)), Set([unlinked.id, remoteZD8.id]))
    }
}
