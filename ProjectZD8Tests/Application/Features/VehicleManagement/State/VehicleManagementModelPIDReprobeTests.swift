import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleManagementModel` の手動 PID 再プローブ（非記録中限定ガード・占有通知・キャンセル・アカウント切替破棄）を検証します。
@MainActor
final class VehicleManagementModelPIDReprobeTests: XCTestCase {
    private static let account = "apple-account-reprobe"
    private static let vin = "JF1ZD8A11P9000001"
    private let vehicle = VehicleProfile(vin: vin, name: "BRZ", modelCode: "ZD8")

    /// 継続取得中は手動再プローブを実行せず、記録停止後案内キーを設定することを検証します。
    ///
    /// 責務: `isConnectionActive == true` でポートを一切呼ばず Home タブの `phase` や `failureKey` も汚さないことを確認します。
    func testReprobeDuringActiveConnectionGuardsImmediatelyWithoutHijackingHome() async throws {
        let port = ScriptedVehiclePIDReprobePort(mode: .immediate([]))
        let model = try await makeSignedInModel(reprobePort: port)
        model.send(.pidSettingsRequested(vehicle.id))

        model.send(.reprobeVehiclePIDs(vehicleID: vehicle.id, isConnectionActive: true))

        XCTAssertFalse(model.state.isReprobingPIDs)
        XCTAssertEqual(model.state.pidReprobeErrorKey, "garage.pid_settings.reprobe.recording_active")
        XCTAssertNil(model.state.failureKey)
        XCTAssertEqual(model.state.phase, .idle)
        XCTAssertEqual(port.callCount, 0)
    }

    /// 正常な手動再プローブで占有通知が対称に呼ばれ、対応 PID 一覧と完了通知が更新されることを検証します。
    ///
    /// 責務: `willBegin` → 再プローブ実行 → `didEnd` の順序と最新一覧反映を確認します。
    func testReprobeSucceedsWithBalancedOccupancyAndUpdatesItems() async throws {
        let updatedCap = VehiclePIDCapability(
            vehicleID: vehicle.id,
            request: OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0),
            isCollectionEnabled: true,
            discoveredAt: Date(timeIntervalSince1970: 100)
        )
        var events: [String] = []
        let port = ScriptedVehiclePIDReprobePort(mode: .immediate([updatedCap]), onStart: {
            events.append("reprobe")
        })
        let model = try await makeSignedInModel(
            reprobePort: port,
            onWillBegin: { events.append("willBegin") },
            onDidEnd: { events.append("didEnd") }
        )
        model.send(.pidSettingsRequested(vehicle.id))

        model.send(.reprobeVehiclePIDs(vehicleID: vehicle.id, isConnectionActive: false))
        try await BLEBoundedWaiter.waitUntil("再プローブ完了") { !model.state.isReprobingPIDs }

        XCTAssertEqual(events, ["willBegin", "reprobe", "didEnd"])
        XCTAssertEqual(model.state.pidReprobeNoticeKey, "garage.pid_settings.reprobe.completed")
        XCTAssertNil(model.state.pidReprobeErrorKey)
        XCTAssertEqual(model.state.pidSelectionItems.map(\.id), [updatedCap.id.request])
    }

    /// 再プローブの失敗時はシート内 `pidReprobeErrorKey` のみを設定し Home 状態を乗っ取らないことを検証します。
    ///
    /// 責務: `.notConnected` およびポート未注入時が Home の `phase`/`failureKey` へ波及しないことを確認します。
    func testReprobeFailureSetsInlineErrorOnly() async throws {
        let noPortModel = try await makeSignedInModel(reprobePort: nil)
        noPortModel.send(.pidSettingsRequested(vehicle.id))
        noPortModel.send(.reprobeVehiclePIDs(vehicleID: vehicle.id, isConnectionActive: false))
        XCTAssertEqual(noPortModel.state.pidReprobeErrorKey, "garage.pid_settings.reprobe.adapter_unavailable")
        XCTAssertEqual(noPortModel.state.phase, .idle)
        XCTAssertNil(noPortModel.state.failureKey)

        let failingPort = ScriptedVehiclePIDReprobePort(mode: .failure(.notConnected))
        let model = try await makeSignedInModel(reprobePort: failingPort)
        model.send(.pidSettingsRequested(vehicle.id))
        model.send(.reprobeVehiclePIDs(vehicleID: vehicle.id, isConnectionActive: false))
        try await BLEBoundedWaiter.waitUntil("失敗通知") { !model.state.isReprobingPIDs }

        XCTAssertEqual(model.state.pidReprobeErrorKey, "garage.pid_settings.reprobe.not_connected")
        XCTAssertEqual(model.state.phase, .idle)
        XCTAssertNil(model.state.failureKey)
    }

    /// キャンセル時は通信停止・ドレイン完了後まで占有解放されないことと、アカウント切替時に古い結果を破棄することを検証します。
    ///
    /// 責務: キャンセル直後に同期解放されず `reprobe` 終了後に 1 回解放されること、および遅延結果の破棄を確認します。
    func testCancelAndAccountSwitchDiscardStaleReprobeOutcome() async throws {
        let gate = ReprobeGate()
        var beginCount = 0
        var endCount = 0
        let staleCap = VehiclePIDCapability(
            vehicleID: vehicle.id,
            request: OBDPIDRequest(service: 0x01, pid: 0x0C),
            isCollectionEnabled: true,
            discoveredAt: Date()
        )
        let port = ScriptedVehiclePIDReprobePort(mode: .gated(gate, [staleCap]))
        let model = try await makeSignedInModel(
            reprobePort: port,
            onWillBegin: { beginCount += 1 },
            onDidEnd: { endCount += 1 }
        )
        model.send(.pidSettingsRequested(vehicle.id))
        model.send(.reprobeVehiclePIDs(vehicleID: vehicle.id, isConnectionActive: false))
        try await BLEBoundedWaiter.waitUntil("再プローブ開始") { gate.hasWaiter }

        model.send(.cancelVehiclePIDReprobe)
        XCTAssertFalse(model.state.isReprobingPIDs)
        XCTAssertEqual(beginCount, 1)
        XCTAssertEqual(endCount, 0)

        gate.resume()
        try await BLEBoundedWaiter.waitUntil("ドレイン完了後に占有解放") { endCount == 1 }
        XCTAssertEqual(endCount, 1)
        XCTAssertTrue(model.state.pidSelectionItems.isEmpty)
        XCTAssertNil(model.state.pidReprobeNoticeKey)

        // アカウント切替による強制キャンセル検証
        let gate2 = ReprobeGate()
        let port2 = ScriptedVehiclePIDReprobePort(mode: .gated(gate2, [staleCap]))
        let model2 = try await makeSignedInModel(
            reprobePort: port2,
            onWillBegin: { beginCount += 1 },
            onDidEnd: { endCount += 1 }
        )
        model2.send(.pidSettingsRequested(vehicle.id))
        model2.send(.reprobeVehiclePIDs(vehicleID: vehicle.id, isConnectionActive: false))
        try await BLEBoundedWaiter.waitUntil("2回目開始") { gate2.hasWaiter }

        model2.send(.accountIdentifierChanged("other-account"))
        XCTAssertEqual(beginCount, 2)
        XCTAssertEqual(endCount, 2)
        gate2.resume()
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertTrue(model2.state.pidSelectionItems.isEmpty)
    }

    /// 再プローブのキャンセル直後に接続識別を開始した場合、ドレイン完了を待って識別が開始され占有がシームレスに引き継がれることを検証します。
    ///
    /// 責務: `reprobe` 終了・`endSession` 完了前に `identifyVehicle` が走らず、全終了時に `didEnd` が 1 回だけ呼ばれることを確認します。
    func testCancelDuringReprobeAndStartIdentificationSerializesDrainAndTransfersOccupancy() async throws {
        let gate = ReprobeGate()
        var events: [String] = []
        let reprobePort = ScriptedVehiclePIDReprobePort(
            mode: .gated(gate, []),
            onStart: { events.append("reprobeStart") },
            onEnd: { events.append("reprobeEnd") }
        )
        let snapshot = VehicleIdentificationSnapshot(vin: Self.vin, fields: [], observedAt: Date(timeIntervalSince1970: 0))
        let idPort = ScriptedVehicleIdentificationPort(result: .success(snapshot))
        idPort.identificationDidStart = { events.append("identify") }
        let endpoint = OBDConnectionEndpoint(transport: .serial, systemIdentifier: "/dev/cu.test", displayName: "OBDLink EX")

        let model = try await makeSignedInModel(
            reprobePort: reprobePort,
            identificationPort: idPort,
            onWillBegin: { events.append("willBegin") },
            onDidEnd: { events.append("didEnd") },
            onResolved: { events.append("resolved") }
        )
        model.send(.pidSettingsRequested(vehicle.id))
        model.send(.reprobeVehiclePIDs(vehicleID: vehicle.id, isConnectionActive: false))
        try await BLEBoundedWaiter.waitUntil("再プローブ待機") { gate.hasWaiter }

        model.send(.pidSettingsClosed)
        model.send(.identifyRequested(endpoint))
        try await BLEBoundedWaiter.settle()
        XCTAssertEqual(idPort.callCount, 0)
        XCTAssertEqual(events, ["willBegin", "reprobeStart"])

        gate.resume()
        try await BLEBoundedWaiter.waitUntil("識別終了") { events.contains("didEnd") }

        XCTAssertEqual(events, ["willBegin", "reprobeStart", "reprobeEnd", "identify", "resolved", "didEnd"])
        XCTAssertEqual(idPort.callCount, 1)
    }

    /// 車両識別中およびドレイン待機中の再プローブガードと、キャンセル直後の再プローブ再開始の直列化を検証します。
    ///
    /// 責務: 識別タスクと再プローブが競合せず、再キャンセル時のリークも起きないことを確認します。
    func testReprobeBlockedWhileIdentificationActiveAndSerializesRestartAfterCancel() async throws {
        // 1. 識別タスク進行中は再プローブをガード
        let idGate = AdapterLinkSupervisionScriptedResponses<Bool>()
        let snapshot = VehicleIdentificationSnapshot(vin: Self.vin, fields: [], observedAt: Date(timeIntervalSince1970: 0))
        let idPort = ScriptedVehicleIdentificationPort(result: .success(snapshot))
        idPort.gate = idGate
        let endpoint = OBDConnectionEndpoint(transport: .serial, systemIdentifier: "/dev/cu.test", displayName: "OBDLink EX")
        let guardedReprobePort = ScriptedVehiclePIDReprobePort(mode: .immediate([]))
        var endCount = 0
        let guardedModel = try await makeSignedInModel(
            reprobePort: guardedReprobePort,
            identificationPort: idPort,
            onDidEnd: { endCount += 1 }
        )
        guardedModel.send(.identifyRequested(endpoint))
        try await BLEBoundedWaiter.waitUntil("識別待機") { idGate.pendingCount == 1 }

        guardedModel.send(.pidSettingsRequested(vehicle.id))
        guardedModel.send(.reprobeVehiclePIDs(vehicleID: vehicle.id, isConnectionActive: false))
        XCTAssertEqual(guardedModel.state.pidReprobeErrorKey, "garage.pid_settings.reprobe.not_connected")
        XCTAssertEqual(guardedReprobePort.callCount, 0)
        idGate.resumeOldest(with: .success(true))
        try await BLEBoundedWaiter.waitUntil("識別完了") { endCount == 1 }

        // 2. キャンセル後のドレイン中に再開始し、2回目もキャンセルしたケースの直列化と単一解放
        let gate1 = ReprobeGate()
        let gate2 = ReprobeGate()
        var beginCount = 0
        var restartEndCount = 0
        var events: [String] = []
        let restartPort = SequentialGatedReprobePort(
            gates: [gate1, gate2],
            onStep: { events.append($0) }
        )
        let restartModel = try await makeSignedInModel(
            reprobePort: restartPort,
            onWillBegin: { beginCount += 1 },
            onDidEnd: { restartEndCount += 1 }
        )
        restartModel.send(.pidSettingsRequested(vehicle.id))
        restartModel.send(.reprobeVehiclePIDs(vehicleID: vehicle.id, isConnectionActive: false))
        try await BLEBoundedWaiter.waitUntil("1回目待機") { gate1.hasWaiter }

        restartModel.send(.cancelVehiclePIDReprobe)
        restartModel.send(.reprobeVehiclePIDs(vehicleID: vehicle.id, isConnectionActive: false))
        try await BLEBoundedWaiter.settle()
        XCTAssertEqual(restartPort.callCount, 1)
        XCTAssertEqual(beginCount, 1)
        XCTAssertEqual(restartEndCount, 0)

        restartModel.send(.cancelVehiclePIDReprobe)
        gate1.resume()
        try await BLEBoundedWaiter.waitUntil("直列解放") { restartEndCount == 1 }
        XCTAssertEqual(events, ["start-0", "end-0"])
        XCTAssertEqual(beginCount, 1)
        XCTAssertEqual(restartEndCount, 1)
    }

    private func makeSignedInModel(
        reprobePort: (any VehiclePIDReprobePort)?,
        identificationPort: (any VehicleIdentificationPort)? = nil,
        onWillBegin: @escaping @MainActor () -> Void = {},
        onDidEnd: @escaping @MainActor () -> Void = {},
        onResolved: @escaping @MainActor () -> Void = {}
    ) async throws -> VehicleManagementModel {
        let vehicleRepo = AccountScopedVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount[Self.account] = [vehicle]
        let capRepo = ScriptedVehiclePIDCapabilityRepository(capabilitiesByVehicle: [vehicle.id: []])
        let defRepo = StubOBDPIDDefinitionRepository(definitions: [
            OBDPIDDefinition(
                service: 0x22,
                pid: 0x1029,
                header: 0x7B0,
                vehicleModelCode: "ZD8",
                canonicalMetricKey: "steering_angle",
                nameKey: "pid.steer",
                requiredByteCount: 2,
                formula: "s16(A, B) * 0.1",
                unit: "°",
                minimumValue: -720,
                maximumValue: 720,
                sourceURI: "test://steer",
                revision: 1
            )
        ])
        let resolvedIdentificationPort = identificationPort
            ?? ScriptedVehicleIdentificationPort(result: .failure(VehicleIdentificationError.unavailable))
        let model = VehicleManagementModel(
            state: VehicleManagementState(),
            repository: vehicleRepo,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(
                identification: resolvedIdentificationPort
            ),
            photoImporter: ObservedVINRegistrationPhotoImportStub(),
            specificationLookupPort: StubVehicleSpecificationLookupPort(),
            documentOCRPort: StubVehicleDocumentOCRPort(),
            specificationExtractionPort: StubVehicleSpecificationExtractionPort(),
            webPageTextFetchPort: StubVehicleWebPageTextFetchPort(),
            localeProvider: { Locale(identifier: "ja_JP") },
            pidCapabilityRepository: capRepo,
            pidDefinitionRepository: defRepo,
            pidReprobePort: reprobePort,
            connectionVehicleDidResolve: { _, _, _ in onResolved() },
            connectionIdentificationWillBegin: onWillBegin,
            connectionIdentificationDidEnd: onDidEnd
        )
        model.send(.accountIdentifierChanged(Self.account))
        try await BLEBoundedWaiter.waitUntil("車両一覧読込") { model.state.hasLoadedVehicles }
        return model
    }
}

@MainActor
private final class ReprobeGate: @unchecked Sendable {
    private var continuation: CheckedContinuation<Void, Never>?

    var hasWaiter: Bool {
        continuation != nil
    }

    func wait() async {
        await withCheckedContinuation { continuation = $0 }
    }

    func resume() {
        continuation?.resume()
        continuation = nil
    }
}

private final class ScriptedVehiclePIDReprobePort: VehiclePIDReprobePort, @unchecked Sendable {
    enum Mode {
        case immediate([VehiclePIDCapability])
        case failure(VehiclePIDReprobeError)
        case gated(ReprobeGate, [VehiclePIDCapability])
    }

    private let mode: Mode
    private let onStart: (() -> Void)?
    private let onEnd: (() -> Void)?
    private(set) var callCount = 0

    init(mode: Mode, onStart: (() -> Void)? = nil, onEnd: (() -> Void)? = nil) {
        self.mode = mode
        self.onStart = onStart
        self.onEnd = onEnd
    }

    func reprobe(for vehicle: VehicleProfile) async throws -> [VehiclePIDCapability] {
        callCount += 1
        onStart?()
        defer { onEnd?() }
        switch mode {
        case let .immediate(capabilities):
            return capabilities
        case let .failure(error):
            throw error
        case let .gated(gate, capabilities):
            await gate.wait()
            try Task.checkCancellation()
            return capabilities
        }
    }
}

private final class SequentialGatedReprobePort: VehiclePIDReprobePort, @unchecked Sendable {
    private let gates: [ReprobeGate]
    private let onStep: (String) -> Void
    private(set) var callCount = 0

    init(gates: [ReprobeGate], onStep: @escaping (String) -> Void) {
        self.gates = gates
        self.onStep = onStep
    }

    func reprobe(for vehicle: VehicleProfile) async throws -> [VehiclePIDCapability] {
        let index = callCount
        callCount += 1
        onStep("start-\(index)")
        defer { onStep("end-\(index)") }
        if index < gates.count {
            await gates[index].wait()
        }
        try Task.checkCancellation()
        return []
    }
}
