import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleManagementModel` の車両識別キャンセル・直列ドレイン・占有解放・再接続・アカウント切替競合を検証します。
@MainActor
final class VehicleManagementModelIdentificationCancellationTests: XCTestCase {
    private static let account = "apple-account-id-cancel"
    private static let secondAccount = "apple-account-id-cancel-other"
    private static let vin = "JF1ZD8A11P9000001"
    private static let endpoint = OBDConnectionEndpoint(
        transport: .bluetoothLowEnergy,
        systemIdentifier: "BLE-ID-CANCEL-TEST",
        displayName: "OBDLink CX"
    )

    private var repository = AccountScopedVehicleRepositoryFake()
    private var events: [String] = []
    private var gatesToResume: [AsyncSignalGate] = []

    /// テスト終了時に未解放の待機ゲートをすべて再開し、継続リークを防ぎます。
    override func tearDown() async throws {
        gatesToResume.forEach { $0.resume() }
        gatesToResume.removeAll()
        try await super.tearDown()
    }

    /// 識別中のキャンセルで即座に `.idle` へ復帰し、`transport.close()` 完了後に占有が1回だけ解放されることを検証します。
    ///
    /// 責務: 即時ホーム復帰・既接続車両維持・タスクキャンセル伝搬・クローズ完了後の単一 `didEnd` 発火を確認します。
    func testCancelDuringIdentificationReturnsToIdleImmediatelyAndReleasesOccupancyAfterClose() async throws {
        let existingVehicle = VehicleProfile(vin: Self.vin, name: "BRZ")
        repository.vehiclesByAccount[Self.account] = [existingVehicle]
        let closeGate = AsyncSignalGate()
        gatesToResume.append(closeGate)
        let port = CancellableScriptedIdentificationPort(
            steps: [IdentificationStepConfig(result: .failure(CancellationError()), waitForCancelSignal: true, closeGate: closeGate)],
            onEvent: { [weak self] in self?.events.append($0) }
        )
        let model = try await makeSignedInModel(identificationPort: port)
        model.state.connectionVehicle = existingVehicle

        model.send(.identifyRequested(Self.endpoint))
        try await BLEBoundedWaiter.waitUntil("識別開始") { events.contains("identifyStart-0") }
        XCTAssertTrue(model.state.canCancelIdentification)
        XCTAssertTrue(model.state.shouldPresentRegistrationInHome)

        model.send(.registrationCancelled)
        XCTAssertEqual(model.state.phase, .idle)
        XCTAssertFalse(model.state.canCancelIdentification)
        XCTAssertFalse(model.state.shouldPresentRegistrationInHome)
        XCTAssertNil(model.state.connectionEndpoint)
        XCTAssertNil(model.state.pendingIdentification)
        XCTAssertNil(model.state.failureKey)
        XCTAssertNil(model.state.identificationFailureStage)
        XCTAssertEqual(model.state.connectionVehicle, existingVehicle)
        XCTAssertTrue(model.isConnectionIdentificationActive)
        XCTAssertFalse(events.contains("didEnd"))

        try await BLEBoundedWaiter.waitUntil("クローズ待機到達") { closeGate.hasWaiter }
        XCTAssertNotNil(model.identificationTask)
        XCTAssertFalse(events.contains("didEnd"))

        closeGate.resume()
        try await BLEBoundedWaiter.waitUntil("クローズ完了後の占有解放") {
            events.contains("didEnd") && model.identificationTask == nil
        }

        XCTAssertEqual(events, ["willBegin", "identifyStart-0", "taskCancelled-0", "closeStart-0", "closeEnd-0", "didEnd"])
        XCTAssertFalse(model.isConnectionIdentificationActive)
        XCTAssertNil(model.adapterOccupancyOwner)
        XCTAssertEqual(model.state.phase, .idle)
    }

    /// ライブ PID 探索および再プローブのドレイン待機中にキャンセルした時、識別ポートを呼ばず1回だけ占有解放されることを検証します。
    ///
    /// 責務: ドレイン中の同期 `.identifying` からの即時 `.idle` 復帰と、先行停止完了後の占有解放対称性を確認します。
    func testCancelDuringPIDDiscoveryAndReprobeDrainSkipsPortAndReleasesOnce() async throws {
        var isDiscoveryActive = true
        let drainGate = AsyncSignalGate()
        gatesToResume.append(drainGate)
        let idPort1 = CancellableScriptedIdentificationPort(steps: [], onEvent: { [weak self] in self?.events.append($0) })
        let discoveryModel = try await makeSignedInModel(
            identificationPort: idPort1,
            isPIDDiscoveryActive: { isDiscoveryActive },
            cancelPIDDiscoveryAndWait: {
                await drainGate.wait()
                isDiscoveryActive = false
            }
        )
        XCTAssertTrue(discoveryModel.acquirePIDDiscoveryOccupancy(generation: 1))
        discoveryModel.send(.identifyRequested(Self.endpoint))
        try await BLEBoundedWaiter.waitUntil("PID 探索ドレイン待機") { drainGate.hasWaiter }
        XCTAssertEqual(discoveryModel.state.phase, .identifying)

        discoveryModel.send(.registrationCancelled)
        XCTAssertEqual(discoveryModel.state.phase, .idle)
        XCTAssertFalse(discoveryModel.state.shouldPresentRegistrationInHome)
        XCTAssertEqual(events.filter { $0 == "didEnd" }.count, 0)

        drainGate.resume()
        try await BLEBoundedWaiter.waitUntil("探索ドレイン完了後の解放") {
            events.filter { $0 == "didEnd" }.count == 1 && discoveryModel.identificationTask == nil
        }
        XCTAssertEqual(idPort1.callCount, 0)

        events = []
        let vehicle = VehicleProfile(vin: Self.vin, name: "BRZ", modelCode: "ZD8")
        repository.vehiclesByAccount[Self.account] = [vehicle]
        let reprobeGate = AsyncSignalGate()
        gatesToResume.append(reprobeGate)
        let idPort2 = CancellableScriptedIdentificationPort(steps: [], onEvent: { [weak self] in self?.events.append($0) })
        let reprobeModel = try await makeSignedInModel(
            identificationPort: idPort2,
            pidCapabilityRepository: ScriptedVehiclePIDCapabilityRepository(capabilitiesByVehicle: [vehicle.id: []]),
            pidDefinitionRepository: StubOBDPIDDefinitionRepository(definitions: []),
            reprobePort: GatedReprobePort(gate: reprobeGate)
        )
        reprobeModel.send(.pidSettingsRequested(vehicle.id))
        reprobeModel.send(.reprobeVehiclePIDs(vehicleID: vehicle.id, isConnectionActive: false))
        try await BLEBoundedWaiter.waitUntil("再プローブ待機") { reprobeGate.hasWaiter }

        reprobeModel.send(.pidSettingsClosed)
        reprobeModel.send(.identifyRequested(Self.endpoint))
        XCTAssertEqual(reprobeModel.state.phase, .identifying)
        reprobeModel.send(.registrationCancelled)
        XCTAssertEqual(reprobeModel.state.phase, .idle)
        XCTAssertEqual(events.filter { $0 == "didEnd" }.count, 0)

        reprobeGate.resume()
        try await BLEBoundedWaiter.waitUntil("再プローブドレイン完了後の解放") {
            events.filter { $0 == "didEnd" }.count == 1 && reprobeModel.identificationTask == nil
        }
        XCTAssertEqual(idPort2.callCount, 0)
        XCTAssertEqual(events, ["willBegin", "didEnd"])
    }

    /// キャンセル完了後に古い識別タスクが遅延成功（未登録/登録済み）またはエラーを返しても状態が上書きされないことを検証します。
    ///
    /// 責務: `isCurrentIdentificationSession` により遅延結果・遅延失敗がすべて無害破棄されることを確認します。
    func testCancelIgnoresDelayedSuccessAndFailureOutcomes() async throws {
        let registeredVehicle = VehicleProfile(vin: Self.vin, name: "BRZ")
        let outcomes: [Result<VehicleIdentificationSnapshot, any Error>] = [
            .success(Self.snapshot(vin: "UNREGISTERED99999")),
            .success(Self.snapshot(vin: Self.vin)),
            .failure(VehicleIdentificationError.stageFailed(.adapterReset, .responseTimedOut))
        ]
        for outcome in outcomes {
            events = []
            repository.vehiclesByAccount[Self.account] = [registeredVehicle]
            let waitGate = AsyncSignalGate()
            gatesToResume.append(waitGate)
            let port = CancellableScriptedIdentificationPort(
                steps: [IdentificationStepConfig(result: outcome, waitGate: waitGate)],
                onEvent: { [weak self] in self?.events.append($0) }
            )
            let model = try await makeSignedInModel(identificationPort: port)
            model.send(.identifyRequested(Self.endpoint))
            try await BLEBoundedWaiter.waitUntil("ポート応答保留") { waitGate.hasWaiter }

            model.send(.registrationCancelled)
            XCTAssertEqual(model.state.phase, .idle)
            waitGate.resume()
            try await BLEBoundedWaiter.waitUntil("遅延タスク完了") {
                events.contains("didEnd") && model.identificationTask == nil
            }
            try await BLEBoundedWaiter.settle(polls: 20)

            XCTAssertEqual(model.state.phase, .idle)
            XCTAssertNil(model.state.pendingIdentification)
            XCTAssertNil(model.state.failureKey)
            XCTAssertNil(model.state.identificationFailureStage)
            XCTAssertNil(model.state.connectionVehicle)
            XCTAssertFalse(events.contains("resolved"))
            XCTAssertEqual(events, ["willBegin", "identifyStart-0", "didEnd"])
        }
    }

    /// 非キャンセル時の `CancellationError` は従来どおり `.failed` へ遷移し、失敗後再試行とキャンセルも正常動作することを検証します。
    ///
    /// 責務: 既存 `CancellationError` 失敗回帰、終端なし再試行ガード、`.failed` からの同期解放および再試行成功を確認します。
    func testNonCancelledPortCancellationErrorAndRetryFromFailed() async throws {
        let registeredVehicle = VehicleProfile(vin: Self.vin, name: "BRZ")
        repository.vehiclesByAccount[Self.account] = [registeredVehicle]
        let port = CancellableScriptedIdentificationPort(
            steps: [
                IdentificationStepConfig(result: .failure(CancellationError())),
                IdentificationStepConfig(result: .success(Self.snapshot(vin: Self.vin)))
            ],
            onEvent: { [weak self] in self?.events.append($0) }
        )
        let model = try await makeSignedInModel(identificationPort: port)

        model.send(.identificationRetryRequested)
        try await BLEBoundedWaiter.settle(polls: 10)
        XCTAssertEqual(port.callCount, 0)
        XCTAssertEqual(model.state.phase, .idle)

        model.send(.identifyRequested(Self.endpoint))
        try await BLEBoundedWaiter.waitUntil("非キャンセル失敗") { model.state.phase == .failed }
        XCTAssertEqual(events, ["willBegin", "identifyStart-0", "didEnd"])
        XCTAssertNotNil(model.state.failureKey)

        model.send(.identificationRetryRequested)
        try await BLEBoundedWaiter.waitUntil("再試行完了") {
            model.state.phase == .readyToConnect && model.identificationTask == nil
        }
        XCTAssertEqual(events, ["willBegin", "identifyStart-0", "didEnd", "willBegin", "identifyStart-1", "resolved", "didEnd"])

        let failPort = CancellableScriptedIdentificationPort(
            steps: [IdentificationStepConfig(result: .failure(VehicleIdentificationError.connectionFailed))]
        )
        let failModel = try await makeSignedInModel(identificationPort: failPort)
        failModel.send(.identifyRequested(Self.endpoint))
        try await BLEBoundedWaiter.waitUntil("失敗状態到達") {
            failModel.state.phase == .failed && failModel.identificationTask == nil
        }
        failModel.send(.registrationCancelled)
        XCTAssertEqual(failModel.state.phase, .idle)
        XCTAssertNil(failModel.state.failureKey)
        XCTAssertNil(failModel.state.connectionEndpoint)
    }

    /// キャンセル直後のクローズ待機中に再接続要求した時、旧クローズ完了を直列待機してから新識別を開始することを検証します。
    ///
    /// 責務: `activeIdentificationTaskToken` によりタスク参照が誤消去されず、占有切れなく `willBegin` / `didEnd` が対になることを確認します。
    func testReconnectImmediatelyAfterCancelSerializesCloseAndTransfersOccupancy() async throws {
        let registeredVehicle = VehicleProfile(vin: Self.vin, name: "BRZ")
        repository.vehiclesByAccount[Self.account] = [registeredVehicle]
        let closeGate1 = AsyncSignalGate()
        gatesToResume.append(closeGate1)
        let port = CancellableScriptedIdentificationPort(
            steps: [
                IdentificationStepConfig(result: .failure(CancellationError()), waitForCancelSignal: true, closeGate: closeGate1),
                IdentificationStepConfig(result: .success(Self.snapshot(vin: Self.vin)))
            ],
            onEvent: { [weak self] in self?.events.append($0) }
        )
        let model = try await makeSignedInModel(identificationPort: port)

        model.send(.identifyRequested(Self.endpoint))
        try await BLEBoundedWaiter.waitUntil("1回目開始") { events.contains("identifyStart-0") }
        model.send(.registrationCancelled)
        try await BLEBoundedWaiter.waitUntil("1回目クローズ待機") { closeGate1.hasWaiter }

        model.send(.identifyRequested(Self.endpoint))
        XCTAssertEqual(model.state.phase, .identifying)
        XCTAssertTrue(model.state.canCancelIdentification)
        try await BLEBoundedWaiter.settle(polls: 20)
        XCTAssertEqual(port.callCount, 1)

        closeGate1.resume()
        try await BLEBoundedWaiter.waitUntil("2回目識別完了") {
            model.state.phase == .readyToConnect && model.identificationTask == nil
        }

        XCTAssertEqual(
            events,
            ["willBegin", "identifyStart-0", "taskCancelled-0", "closeStart-0", "closeEnd-0", "identifyStart-1", "resolved", "didEnd"]
        )
        XCTAssertEqual(port.callCount, 2)
        XCTAssertEqual(model.state.connectionVehicle, registeredVehicle)
        XCTAssertFalse(model.isConnectionIdentificationActive)
    }

    /// キャンセル直後の再接続待機中に再度キャンセルした時、2回目ポートを呼ばず1回だけ占有解放されることを検証します。
    ///
    /// 責務: 連続キャンセルでも `.idle` 復帰・タスク解放・単一 `didEnd` が保たれることを確認します。
    func testSecondCancelDuringReconnectDrainReleasesTaskAndOccupancyOnce() async throws {
        let closeGate1 = AsyncSignalGate()
        gatesToResume.append(closeGate1)
        let port = CancellableScriptedIdentificationPort(
            steps: [
                IdentificationStepConfig(result: .failure(CancellationError()), waitForCancelSignal: true, closeGate: closeGate1),
                IdentificationStepConfig(result: .success(Self.snapshot(vin: Self.vin)))
            ],
            onEvent: { [weak self] in self?.events.append($0) }
        )
        let model = try await makeSignedInModel(identificationPort: port)

        model.send(.identifyRequested(Self.endpoint))
        try await BLEBoundedWaiter.waitUntil("1回目開始") { events.contains("identifyStart-0") }
        model.send(.registrationCancelled)
        try await BLEBoundedWaiter.waitUntil("1回目クローズ待機") { closeGate1.hasWaiter }

        model.send(.identifyRequested(Self.endpoint))
        XCTAssertEqual(model.state.phase, .identifying)
        model.send(.registrationCancelled)
        XCTAssertEqual(model.state.phase, .idle)
        XCTAssertFalse(model.state.canCancelIdentification)
        XCTAssertFalse(events.contains("didEnd"))

        closeGate1.resume()
        try await BLEBoundedWaiter.waitUntil("連続キャンセル解放") {
            events.contains("didEnd") && model.identificationTask == nil
        }
        try await BLEBoundedWaiter.settle(polls: 20)

        XCTAssertEqual(events, ["willBegin", "identifyStart-0", "taskCancelled-0", "closeStart-0", "closeEnd-0", "didEnd"])
        XCTAssertEqual(port.callCount, 1)
        XCTAssertFalse(model.isConnectionIdentificationActive)
        XCTAssertNil(model.adapterOccupancyOwner)
    }

    /// 識別中は `refreshRequested` を抑止し、キャンセル直後は再び一覧再読込できることを検証します。
    ///
    /// 責務: `canStartRefresh` の状態保護とキャンセル後の即座の読込復帰を確認します。
    func testIdentifyingBlocksRefreshAndCancelReenablesRefresh() async throws {
        let initialVehicle = VehicleProfile(vin: Self.vin, name: "BRZ")
        let addedVehicle = VehicleProfile(vin: "JF1ZD8A11P9000002", name: "GR86")
        repository.vehiclesByAccount[Self.account] = [initialVehicle]
        let waitGate = AsyncSignalGate()
        gatesToResume.append(waitGate)
        let port = CancellableScriptedIdentificationPort(
            steps: [IdentificationStepConfig(result: .failure(CancellationError()), waitGate: waitGate)]
        )
        let model = try await makeSignedInModel(identificationPort: port)

        repository.vehiclesByAccount[Self.account] = [initialVehicle, addedVehicle]
        model.send(.identifyRequested(Self.endpoint))
        try await BLEBoundedWaiter.waitUntil("識別待機") { waitGate.hasWaiter }
        XCTAssertFalse(model.state.canStartRefresh)

        model.send(.refreshRequested)
        try await BLEBoundedWaiter.settle(polls: 15)
        XCTAssertEqual(model.state.vehicles, [initialVehicle])
        XCTAssertEqual(model.state.phase, .identifying)

        model.send(.registrationCancelled)
        XCTAssertTrue(model.state.canStartRefresh)
        waitGate.resume()
        try await BLEBoundedWaiter.waitUntil("旧タスク終了") { model.identificationTask == nil }

        model.send(.refreshRequested)
        try await BLEBoundedWaiter.waitUntil("再読込完了") { model.state.vehicles.count == 2 }
        XCTAssertEqual(Set(model.state.vehicles.map(\.id)), Set([initialVehicle.id, addedVehicle.id]))
        XCTAssertEqual(model.state.phase, .idle)
    }

    /// 識別中にアカウント切替が発生した場合、旧タスクが破棄され新アカウントの状態が汚染されないことを検証します。
    ///
    /// 責務: `activateAccount` による `identificationGeneration` / `activeIdentificationTaskToken` 更新と占有即時解放を確認します。
    func testAccountSwitchDuringIdentificationCancelsAndIgnoresStaleOutcomes() async throws {
        let vehicleA = VehicleProfile(vin: Self.vin, name: "BRZ-A")
        let vehicleB = VehicleProfile(vin: "JF1ZD8A11P9000099", name: "BRZ-B")
        repository.vehiclesByAccount[Self.account] = [vehicleA]
        repository.vehiclesByAccount[Self.secondAccount] = [vehicleB]
        let waitGate = AsyncSignalGate()
        gatesToResume.append(waitGate)
        let port = CancellableScriptedIdentificationPort(
            steps: [IdentificationStepConfig(result: .success(Self.snapshot(vin: Self.vin)), waitGate: waitGate)],
            onEvent: { [weak self] in self?.events.append($0) }
        )
        let model = try await makeSignedInModel(identificationPort: port)

        model.send(.identifyRequested(Self.endpoint))
        try await BLEBoundedWaiter.waitUntil("識別待機") { waitGate.hasWaiter }

        model.send(.accountIdentifierChanged(Self.secondAccount))
        try await BLEBoundedWaiter.waitUntil("切替後一覧読込") {
            model.state.hasLoadedVehicles && model.state.vehicles == [vehicleB]
        }
        XCTAssertEqual(events, ["willBegin", "identifyStart-0", "didEnd"])
        XCTAssertFalse(model.isConnectionIdentificationActive)

        waitGate.resume()
        try await BLEBoundedWaiter.settle(polls: 20)

        XCTAssertEqual(model.state.vehicles, [vehicleB])
        XCTAssertEqual(model.state.phase, .idle)
        XCTAssertNil(model.state.connectionVehicle)
        XCTAssertFalse(events.contains("resolved"))
        XCTAssertEqual(events.filter { $0 == "didEnd" }.count, 1)
    }

    /// 識別キャンセル後のクローズ完了前に Garage 手動登録等で `.registering` へ遷移しても占有が解放されることを検証します。
    ///
    /// 責務: `finishIdentificationTask` の世代・導線一致判定により別導線 `.registering` 中でも占有リークが起きないことを確認します。
    func testManualRegistrationDuringCancelCloseWaitStillReleasesAdapterOccupancy() async throws {
        let closeGate = AsyncSignalGate()
        gatesToResume.append(closeGate)
        let port = CancellableScriptedIdentificationPort(
            steps: [IdentificationStepConfig(result: .failure(CancellationError()), waitForCancelSignal: true, closeGate: closeGate)],
            onEvent: { [weak self] in self?.events.append($0) }
        )
        let model = try await makeSignedInModel(identificationPort: port)

        model.send(.identifyRequested(Self.endpoint))
        try await BLEBoundedWaiter.waitUntil("識別開始") { events.contains("identifyStart-0") }
        model.send(.registrationCancelled)
        try await BLEBoundedWaiter.waitUntil("クローズ待機到達") { closeGate.hasWaiter }

        model.send(.manualRegistrationRequested)
        XCTAssertEqual(model.state.phase, .registering)
        XCTAssertEqual(model.state.registrationOrigin, .garageManual)
        XCTAssertTrue(model.isConnectionIdentificationActive)

        closeGate.resume()
        try await BLEBoundedWaiter.waitUntil("手動登録中のクローズ完了占有解放") {
            events.contains("didEnd") && model.identificationTask == nil
        }

        XCTAssertEqual(events, ["willBegin", "identifyStart-0", "taskCancelled-0", "closeStart-0", "closeEnd-0", "didEnd"])
        XCTAssertFalse(model.isConnectionIdentificationActive)
        XCTAssertNil(model.adapterOccupancyOwner)

        let initialDraft = try XCTUnwrap(model.state.editingVehicle)
        let draft = VehicleProfile(id: initialDraft.id, vin: "JF1ZD8A11P9000777", name: "Manual BRZ")
        model.send(.vehicleSaved(draft))
        try await BLEBoundedWaiter.waitUntil("手動登録保存完了") {
            model.state.phase == .idle && model.state.vehicles.count == 1
        }
        XCTAssertEqual(events.filter { $0 == "didEnd" }.count, 1)
    }

    private func makeSignedInModel(
        identificationPort: any VehicleIdentificationPort,
        pidCapabilityRepository: (any VehiclePIDCapabilityRepository)? = nil,
        pidDefinitionRepository: (any OBDPIDDefinitionRepository)? = nil,
        reprobePort: (any VehiclePIDReprobePort)? = nil,
        isPIDDiscoveryActive: @escaping @MainActor () -> Bool = { false },
        cancelPIDDiscoveryAndWait: @escaping @MainActor () async -> Void = {}
    ) async throws -> VehicleManagementModel {
        let model = VehicleManagementModel(
            state: VehicleManagementState(),
            repository: repository,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(identification: identificationPort),
            photoImporter: ObservedVINRegistrationPhotoImportStub(),
            specificationLookupPort: StubVehicleSpecificationLookupPort(),
            documentOCRPort: StubVehicleDocumentOCRPort(),
            specificationExtractionPort: StubVehicleSpecificationExtractionPort(),
            webPageTextFetchPort: StubVehicleWebPageTextFetchPort(),
            localeProvider: { Locale(identifier: "ja_JP") },
            pidCapabilityRepository: pidCapabilityRepository,
            pidDefinitionRepository: pidDefinitionRepository,
            pidReprobePort: reprobePort,
            connectionVehicleDidResolve: { [weak self] _, _, _ in self?.events.append("resolved") },
            connectionIdentificationWillBegin: { [weak self] in self?.events.append("willBegin") },
            connectionIdentificationDidEnd: { [weak self] in self?.events.append("didEnd") },
            isPIDDiscoveryActive: isPIDDiscoveryActive,
            cancelPIDDiscoveryAndWait: cancelPIDDiscoveryAndWait
        )
        model.send(.accountIdentifierChanged(Self.account))
        try await BLEBoundedWaiter.waitUntil("車両一覧読込") { model.state.hasLoadedVehicles }
        return model
    }

    private static func snapshot(vin: String) -> VehicleIdentificationSnapshot {
        VehicleIdentificationSnapshot(vin: vin, fields: [], observedAt: Date(timeIntervalSince1970: 0))
    }
}
