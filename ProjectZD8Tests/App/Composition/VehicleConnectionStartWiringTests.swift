import Foundation
import XCTest
@testable import ProjectZD8

/// 接続開始の配線が、登録済み車両と未登録車両それぞれでセッションと取得を正しい車両の状態で始めることを検証します。
@MainActor
final class VehicleConnectionStartWiringTests: XCTestCase {
    /// 各テストのモデル部品です。
    private var telemetry: LiveTelemetryModelFixture?

    /// 動いている取得を止めます。
    ///
    /// 責務: テストごとに応答待ちの要求と取得Taskを片付けます。
    override func tearDown() async throws {
        await telemetry?.tearDown()
        telemetry = nil
        try await super.tearDown()
    }

    /// 未登録車両の接続開始は、車両なしのセッションを作り、未登録として取得を始めます。
    ///
    /// 責務: セッションの車両が無いことと、取得の車両状態が未登録であることを確認します。
    func testStartUnregisteredStartsSessionAndAcquisitionWithoutVehicle() throws {
        let (lifecycle, telemetry) = try makeModels()

        VehicleConnectionStartWiring.startUnregistered(
            endpoint: LiveTelemetryTestDefinitions.endpoint,
            lifecycle: lifecycle,
            liveTelemetry: telemetry.model
        )

        XCTAssertNotNil(lifecycle.activeSession)
        XCTAssertNil(lifecycle.activeSession?.vehicle)
        XCTAssertEqual(telemetry.model.state.vehicle, .unregistered)
        XCTAssertEqual(telemetry.model.state.endpoint, LiveTelemetryTestDefinitions.endpoint)
    }

    /// 登録済み車両の接続開始は、車両付きのセッションを作り、車両または識別がZD8なら型式付きで、そうでなければ型式なしで取得を始めます。
    ///
    /// 責務: セッションの車両と、取得の車両状態(ID・型式コード)を3通りの組み合わせで確認します。
    func testStartRegisteredStartsSessionAndAcquisitionWithVehicle() async throws {
        let zd8Vehicle = VehicleProfile(vin: "JF1ZD8TEST", name: "BRZ")
        let otherVehicle = VehicleProfile(vin: "JTEST000000000001", name: "Other")
        let cases: [(VehicleProfile, String?, String?)] = [
            (zd8Vehicle, "JF1ZD8TEST000001", ZD8VehicleModelPolicy.modelCode),
            (otherVehicle, "JTEST000000000001", nil),
            (otherVehicle, "JF1ZD8TEST000001", ZD8VehicleModelPolicy.modelCode)
        ]
        for (vehicle, vin, expectedCode) in cases {
            let (lifecycle, telemetry) = try makeModels()

            VehicleConnectionStartWiring.startRegistered(
                vehicle,
                endpoint: LiveTelemetryTestDefinitions.endpoint,
                identification: VehicleIdentificationSnapshot(vin: vin, fields: [], observedAt: Date(timeIntervalSince1970: 1)),
                lifecycle: lifecycle,
                liveTelemetry: telemetry.model
            )

            XCTAssertEqual(lifecycle.activeSession?.vehicle?.id, vehicle.id)
            XCTAssertEqual(telemetry.model.state.vehicle, .registered(vehicle.id, vehicleModelCode: expectedCode), "\(String(describing: vin))")
            await telemetry.tearDown()
        }
    }

    /// セッション必須(`.required`)でサインアウト状態等によりセッション作成に失敗した場合、取得を開始せず `false` を返します。
    ///
    /// 責務: macOS/iOS 共通開始配線のセッション失敗時ガードと、`.optional` との差異を確認します。
    func testRequiredSessionGuardBlocksTelemetryWhenSessionCannotStart() throws {
        let storage = try ConnectionSessionAcquisitionRecorderFixture(storage: .grdb)
        let lifecycle = ConnectionSessionLifecycleModel(repository: storage.sessions)
        let telemetry = LiveTelemetryModelFixture(catalog: LiveTelemetryTestDefinitions.standard([0x0C]))
        self.telemetry = telemetry
        let vehicle = VehicleProfile(vin: "JF1ZD8TEST", name: "BRZ")
        let snapshot = VehicleIdentificationSnapshot(vin: vehicle.vin, fields: [], observedAt: Date(timeIntervalSince1970: 1))

        let startedRequired = VehicleConnectionStartWiring.startRegistered(
            vehicle,
            endpoint: LiveTelemetryTestDefinitions.endpoint,
            identification: snapshot,
            requirement: .required,
            lifecycle: lifecycle,
            liveTelemetry: telemetry.model
        )
        XCTAssertFalse(startedRequired)
        XCTAssertNil(lifecycle.activeSession)
        XCTAssertEqual(telemetry.model.state.phase, .idle)

        let startedOptional = VehicleConnectionStartWiring.startUnregistered(
            endpoint: LiveTelemetryTestDefinitions.endpoint,
            identification: snapshot,
            requirement: .optional,
            lifecycle: lifecycle,
            liveTelemetry: telemetry.model
        )
        XCTAssertTrue(startedOptional)
        XCTAssertNil(lifecycle.activeSession)
        XCTAssertEqual(telemetry.model.state.phase, .reading)
    }

    /// 未登録開始後に途中登録または観測VIN一致登録を行うと、現在セッション・取得車両コンテキスト・保存済み過去セッションが同期更新されます。
    ///
    /// 責務: `applyUnregisteredConnectionVehicleRegistration` と `applyObservedVINVehicleRegistration` の配線整合を確認します。
    func testVehicleRegistrationUpdatesActiveSessionTelemetryAndStoredObservedVINSessions() async throws {
        let storage = try ConnectionSessionAcquisitionRecorderFixture(storage: .grdb)
        let lifecycle = ConnectionSessionLifecycleModel(repository: storage.sessions, now: { Date(timeIntervalSince1970: 2_000) })
        lifecycle.send(.accountIdentifierChanged("wiring"))
        let telemetry = LiveTelemetryModelFixture(catalog: LiveTelemetryTestDefinitions.standard([0x0C]))
        self.telemetry = telemetry
        let vin = "JF1ZD8TEST0000099"
        let vehicle = VehicleProfile(vin: vin, name: "BRZ")
        let assignUseCase = AssignVehicleToObservedVINConnectionSessionsUseCase(repository: storage.sessions)

        // 1. 未登録接続開始 → 途中登録反映
        VehicleConnectionStartWiring.startUnregistered(
            endpoint: LiveTelemetryTestDefinitions.endpoint,
            identification: VehicleIdentificationSnapshot(vin: vin, fields: [], observedAt: Date(timeIntervalSince1970: 1)),
            lifecycle: lifecycle,
            liveTelemetry: telemetry.model
        )
        XCTAssertEqual(lifecycle.activeSession?.observedVIN, vin)
        VehicleConnectionStartWiring.applyUnregisteredConnectionVehicleRegistration(
            vehicle,
            lifecycle: lifecycle,
            liveTelemetry: telemetry.model
        )
        XCTAssertEqual(lifecycle.activeSession?.vehicle?.id, vehicle.id)
        XCTAssertEqual(telemetry.model.state.vehicle, .registered(vehicle.id, vehicleModelCode: ZD8VehicleModelPolicy.modelCode))

        // 終了させて過去セッション(観測VIN付き)を作った後、再度未登録開始して観測VIN登録反映を検証
        lifecycle.send(.endRequested(.userDisconnected))
        telemetry.model.send(.stopRequested)
        await telemetry.tearDown()
        var pastUnassigned = ConnectionSession(
            accountIdentifier: "wiring",
            startedAt: Date(timeIntervalSince1970: 1_000),
            observedVIN: vin
        )
        pastUnassigned.endedAt = Date(timeIntervalSince1970: 1_100)
        pastUnassigned.endReason = .userDisconnected
        try storage.sessions.save(pastUnassigned)

        let telemetry2 = LiveTelemetryModelFixture(catalog: LiveTelemetryTestDefinitions.standard([0x0C]))
        self.telemetry = telemetry2
        VehicleConnectionStartWiring.startUnregistered(
            endpoint: LiveTelemetryTestDefinitions.endpoint,
            identification: VehicleIdentificationSnapshot(vin: vin, fields: [], observedAt: Date(timeIntervalSince1970: 2)),
            lifecycle: lifecycle,
            liveTelemetry: telemetry2.model
        )
        try VehicleConnectionStartWiring.applyObservedVINVehicleRegistration(
            vehicle,
            accountIdentifier: "wiring",
            lifecycle: lifecycle,
            liveTelemetry: telemetry2.model,
            assignSessions: assignUseCase
        )

        XCTAssertEqual(lifecycle.activeSession?.vehicle?.id, vehicle.id)
        XCTAssertEqual(telemetry2.model.state.vehicle, .registered(vehicle.id, vehicleModelCode: ZD8VehicleModelPolicy.modelCode))
        let savedPast = try storage.sessions.sessions(for: "wiring").first { $0.id == pastUnassigned.id }
        XCTAssertEqual(savedPast?.vehicle?.id, vehicle.id)
    }

    /// セッション記録と取得のモデルを作ります。
    ///
    /// 責務: メモリ上のGRDBのライフサイクルモデルと、通信を待たせる取得モデルを返し、取得モデルを後片付けの対象にします。
    /// - Returns: ライフサイクルモデルと取得モデルの部品。
    /// - Throws: DBの準備の失敗。
    private func makeModels() throws -> (ConnectionSessionLifecycleModel, LiveTelemetryModelFixture) {
        let storage = try ConnectionSessionAcquisitionRecorderFixture(storage: .grdb)
        let lifecycle = ConnectionSessionLifecycleModel(repository: storage.sessions, now: { Date(timeIntervalSince1970: 2_000) })
        lifecycle.send(.accountIdentifierChanged("wiring"))
        let telemetry = LiveTelemetryModelFixture(catalog: LiveTelemetryTestDefinitions.standard([0x0C]))
        self.telemetry = telemetry
        return (lifecycle, telemetry)
    }
}
