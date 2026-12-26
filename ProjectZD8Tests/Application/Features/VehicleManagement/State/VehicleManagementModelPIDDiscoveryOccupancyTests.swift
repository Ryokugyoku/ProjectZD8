import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleManagementModel` のライブ PID 探索（`.pidDiscovery`）と識別・再プローブ間の C-2 双方向排他を検証します。
@MainActor
final class VehicleManagementModelPIDDiscoveryOccupancyTests: XCTestCase {
    private static let account = "apple-account-occupancy"
    private static let vin = "JF1ZD8A11P9000001"
    private static let endpoint = OBDConnectionEndpoint(transport: .serial, systemIdentifier: "/dev/cu.test", displayName: "OBDLink EX")
    private let vehicle = VehicleProfile(vin: vin, name: "BRZ", modelCode: "ZD8")

    /// `.pidDiscovery(generation)` の取得・世代更新・旧世代解放無視・現世代解放の対称性を検証します。
    ///
    /// 責務: `willBegin` / `didEnd` が過不足なく1回ずつ通知され、古い世代での誤解放が起きないことを確認します。
    func testAcquireAndReleasePIDDiscoveryOccupancyRespectsGenerationAndSymmetry() async throws {
        var events: [String] = []
        let model = try await makeModel(
            onWillBegin: { events.append("willBegin") },
            onDidEnd: { events.append("didEnd") }
        )

        XCTAssertTrue(model.acquirePIDDiscoveryOccupancy(generation: 1))
        XCTAssertTrue(model.isPIDDiscoveryOccupancyOwner)
        XCTAssertEqual(model.adapterOccupancyOwner, .pidDiscovery(1))
        XCTAssertTrue(model.isConnectionIdentificationActive)
        XCTAssertEqual(events, ["willBegin"])

        XCTAssertTrue(model.acquirePIDDiscoveryOccupancy(generation: 2))
        XCTAssertEqual(model.adapterOccupancyOwner, .pidDiscovery(2))
        XCTAssertEqual(events, ["willBegin"])

        model.releasePIDDiscoveryOccupancy(generation: 1)
        XCTAssertTrue(model.isPIDDiscoveryOccupancyOwner)
        XCTAssertTrue(model.isConnectionIdentificationActive)
        XCTAssertEqual(events, ["willBegin"])

        model.releasePIDDiscoveryOccupancy(generation: 2)
        XCTAssertFalse(model.isPIDDiscoveryOccupancyOwner)
        XCTAssertNil(model.adapterOccupancyOwner)
        XCTAssertFalse(model.isConnectionIdentificationActive)
        XCTAssertEqual(events, ["willBegin", "didEnd"])
    }

    /// 車両識別中・確認待ち・登録編集中・手動再プローブ中・占有のみ活性中は `.pidDiscovery` 取得を拒否することを検証します。
    ///
    /// 責務: 識別または再プローブ占有が進行している間はライブ探索の割り込み取得を許さないことを確認します。
    func testAcquirePIDDiscoveryOccupancyBlockedWhileIdentificationOrReprobeActive() async throws {
        let idGate = AdapterLinkSupervisionScriptedResponses<Bool>()
        let snapshot = VehicleIdentificationSnapshot(vin: "UNREGISTERED99999", fields: [], observedAt: Date(timeIntervalSince1970: 0))
        let idPort = ScriptedVehicleIdentificationPort(result: .success(snapshot))
        idPort.gate = idGate
        let model = try await makeModel(identificationPort: idPort)

        model.send(.identifyRequested(Self.endpoint))
        try await BLEBoundedWaiter.waitUntil("識別待機") { idGate.pendingCount == 1 }
        XCTAssertFalse(model.acquirePIDDiscoveryOccupancy(generation: 1))
        XCTAssertFalse(model.isPIDDiscoveryOccupancyOwner)

        idGate.resumeOldest(with: .success(true))
        try await BLEBoundedWaiter.waitUntil("確認待ち到達") { model.state.phase == .confirmingIdentification }
        XCTAssertFalse(model.acquirePIDDiscoveryOccupancy(generation: 2))

        model.send(.identificationConfirmed)
        XCTAssertEqual(model.state.phase, .registering)
        XCTAssertFalse(model.acquirePIDDiscoveryOccupancy(generation: 3))
        model.send(.registrationCancelled)

        let reprobeGate = OccupancyGate()
        let reprobePort = OccupancyScriptedReprobePort(gate: reprobeGate)
        let reprobeModel = try await makeModel(reprobePort: reprobePort)
        reprobeModel.send(.pidSettingsRequested(vehicle.id))
        reprobeModel.send(.reprobeVehiclePIDs(vehicleID: vehicle.id, isConnectionActive: false))
        try await BLEBoundedWaiter.waitUntil("再プローブ待機") { reprobeGate.hasWaiter }
        XCTAssertFalse(reprobeModel.acquirePIDDiscoveryOccupancy(generation: 4))
        reprobeGate.resume()
        try await BLEBoundedWaiter.waitUntil("再プローブ終了") { !reprobeModel.state.isReprobingPIDs }

        reprobeModel.setConnectionIdentificationActive(true)
        reprobeModel.adapterOccupancyOwner = nil
        XCTAssertFalse(reprobeModel.acquirePIDDiscoveryOccupancy(generation: 5))
    }

    /// `isPIDDiscoveryActive() == true` の間は `releaseAdapterOccupancyIfUnused` が誤解放しないことを検証します。
    ///
    /// 責務: ライブ探索継続中に識別・再プローブ・探索自身の解放呼び出しが `didEnd` を誤発火しないことを確認します。
    func testReleaseAdapterOccupancyIfUnusedDoesNotReleaseWhileDiscoveryActive() async throws {
        var isDiscoveryActive = true
        var endCount = 0
        let model = try await makeModel(
            onDidEnd: { endCount += 1 },
            isPIDDiscoveryActive: { isDiscoveryActive }
        )

        model.beginAdapterOccupancy(for: .identification(1))
        model.releaseAdapterOccupancyIfUnused(owner: .identification(1))
        XCTAssertEqual(endCount, 0)
        XCTAssertTrue(model.isConnectionIdentificationActive)

        model.beginAdapterOccupancy(for: .pidDiscovery(10))
        model.releasePIDDiscoveryOccupancy(generation: 10)
        XCTAssertEqual(endCount, 0)
        XCTAssertTrue(model.isConnectionIdentificationActive)

        isDiscoveryActive = false
        model.releasePIDDiscoveryOccupancy(generation: 10)
        XCTAssertEqual(endCount, 1)
        XCTAssertFalse(model.isConnectionIdentificationActive)
    }

    /// `startIdentification` 実行時に `cancelPIDDiscoveryAndWait()` の完了を待ってから車両識別を開始することを検証します。
    ///
    /// 責務: ライブ探索の停止・ドレイン完了前に識別ポートが呼ばれないことと、全終了後の単一解放を確認します。
    func testStartIdentificationDrainsActivePIDDiscoveryBeforeIdentifying() async throws {
        var isDiscoveryActive = true
        let drainGate = OccupancyGate()
        var events: [String] = []
        let snapshot = VehicleIdentificationSnapshot(vin: Self.vin, fields: [], observedAt: Date(timeIntervalSince1970: 0))
        let idPort = ScriptedVehicleIdentificationPort(result: .success(snapshot))
        idPort.identificationDidStart = { events.append("identify") }

        let model = try await makeModel(
            identificationPort: idPort,
            onWillBegin: { events.append("willBegin") },
            onDidEnd: { events.append("didEnd") },
            isPIDDiscoveryActive: { isDiscoveryActive },
            cancelPIDDiscoveryAndWait: {
                events.append("drainStart")
                await drainGate.wait()
                isDiscoveryActive = false
                events.append("drainEnd")
            }
        )

        XCTAssertTrue(model.acquirePIDDiscoveryOccupancy(generation: 1))
        model.send(.identifyRequested(Self.endpoint))
        try await BLEBoundedWaiter.waitUntil("ドレイン待機") { drainGate.hasWaiter }
        XCTAssertEqual(idPort.callCount, 0)
        XCTAssertEqual(events, ["willBegin", "drainStart"])

        drainGate.resume()
        try await BLEBoundedWaiter.waitUntil("識別終了") { events.contains("didEnd") }
        XCTAssertEqual(idPort.callCount, 1)
        XCTAssertEqual(events, ["willBegin", "drainStart", "drainEnd", "identify", "didEnd"])
    }

    /// `startPIDReprobe` 実行時は `.pidDiscovery` 中でもブロックせず `cancelPIDDiscoveryAndWait()` 完了後に再プローブを引き継ぐことを検証します。
    ///
    /// 責務: ライブ探索占有中の再プローブ要求でドレイン後に `reprobe` 実行と単一解放が行われ、逆に識別占有中はブロックされることを確認します。
    func testStartPIDReprobeDrainsActivePIDDiscoveryWhileIdentificationBlocksReprobe() async throws {
        var isDiscoveryActive = true
        let drainGate = OccupancyGate()
        var events: [String] = []
        let reprobePort = OccupancyScriptedReprobePort(onStep: { events.append($0) })
        let model = try await makeModel(
            reprobePort: reprobePort,
            onWillBegin: { events.append("willBegin") },
            onDidEnd: { events.append("didEnd") },
            isPIDDiscoveryActive: { isDiscoveryActive },
            cancelPIDDiscoveryAndWait: {
                events.append("drainStart")
                await drainGate.wait()
                isDiscoveryActive = false
                events.append("drainEnd")
            }
        )

        XCTAssertTrue(model.acquirePIDDiscoveryOccupancy(generation: 7))
        model.send(.pidSettingsRequested(vehicle.id))
        model.send(.reprobeVehiclePIDs(vehicleID: vehicle.id, isConnectionActive: false))
        try await BLEBoundedWaiter.waitUntil("再プローブ前ドレイン待機") { drainGate.hasWaiter }
        XCTAssertEqual(reprobePort.callCount, 0)
        XCTAssertEqual(events, ["willBegin", "drainStart"])

        drainGate.resume()
        try await BLEBoundedWaiter.waitUntil("再プローブ終了") { events.contains("didEnd") }
        XCTAssertEqual(reprobePort.callCount, 1)
        XCTAssertEqual(events, ["willBegin", "drainStart", "drainEnd", "reprobeStart", "reprobeEnd", "didEnd"])

        model.beginAdapterOccupancy(for: .identification(99))
        model.send(.reprobeVehiclePIDs(vehicleID: vehicle.id, isConnectionActive: false))
        XCTAssertEqual(model.state.pidReprobeErrorKey, VehiclePIDReprobeError.notConnected.failureKey)
        XCTAssertEqual(reprobePort.callCount, 1)
    }

    private func makeModel(
        identificationPort: (any VehicleIdentificationPort)? = nil,
        reprobePort: (any VehiclePIDReprobePort)? = nil,
        onWillBegin: @escaping @MainActor () -> Void = {},
        onDidEnd: @escaping @MainActor () -> Void = {},
        isPIDDiscoveryActive: @escaping @MainActor () -> Bool = { false },
        cancelPIDDiscoveryAndWait: @escaping @MainActor () async -> Void = {}
    ) async throws -> VehicleManagementModel {
        let vehicleRepo = AccountScopedVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount[Self.account] = [vehicle]
        let capRepo = ScriptedVehiclePIDCapabilityRepository(capabilitiesByVehicle: [vehicle.id: []])
        let defRepo = StubOBDPIDDefinitionRepository(definitions: [])
        let resolvedIDPort = identificationPort
            ?? ScriptedVehicleIdentificationPort(result: .failure(VehicleIdentificationError.unavailable))
        let model = VehicleManagementModel(
            state: VehicleManagementState(),
            repository: vehicleRepo,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(identification: resolvedIDPort),
            photoImporter: ObservedVINRegistrationPhotoImportStub(),
            specificationLookupPort: StubVehicleSpecificationLookupPort(),
            documentOCRPort: StubVehicleDocumentOCRPort(),
            specificationExtractionPort: StubVehicleSpecificationExtractionPort(),
            webPageTextFetchPort: StubVehicleWebPageTextFetchPort(),
            localeProvider: { Locale(identifier: "ja_JP") },
            pidCapabilityRepository: capRepo,
            pidDefinitionRepository: defRepo,
            pidReprobePort: reprobePort,
            connectionIdentificationWillBegin: onWillBegin,
            connectionIdentificationDidEnd: onDidEnd,
            isPIDDiscoveryActive: isPIDDiscoveryActive,
            cancelPIDDiscoveryAndWait: cancelPIDDiscoveryAndWait
        )
        model.send(.accountIdentifierChanged(Self.account))
        try await BLEBoundedWaiter.waitUntil("車両一覧読込") { model.state.hasLoadedVehicles }
        return model
    }
}

@MainActor
private final class OccupancyGate: @unchecked Sendable {
    private var continuation: CheckedContinuation<Void, Never>?
    var hasWaiter: Bool { continuation != nil }
    func wait() async { await withCheckedContinuation { continuation = $0 } }
    func resume() { continuation?.resume(); continuation = nil }
}

private final class OccupancyScriptedReprobePort: VehiclePIDReprobePort, @unchecked Sendable {
    private let gate: OccupancyGate?
    private let onStep: (@MainActor (String) -> Void)?
    private(set) var callCount = 0

    init(gate: OccupancyGate? = nil, onStep: (@MainActor (String) -> Void)? = nil) {
        self.gate = gate
        self.onStep = onStep
    }

    func reprobe(for vehicle: VehicleProfile) async throws -> [VehiclePIDCapability] {
        callCount += 1
        await onStep?("reprobeStart")
        if let gate { await gate.wait() }
        await onStep?("reprobeEnd")
        return []
    }
}
