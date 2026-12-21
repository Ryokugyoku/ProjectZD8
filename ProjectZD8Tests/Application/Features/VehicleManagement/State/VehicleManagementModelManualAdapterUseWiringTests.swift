import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleManagementModel` の識別通知と車両確定を、App(`IOSApplicationRoot`)と同じ形で `VehicleRecordingCoordinator` へ結び付けた時、
/// 1回の手動使用につき「使い始めた」「使い終えた」が1回ずつ常駐リンク監視へ伝わることを検証します。
/// 未登録車両の識別では、識別の時点で車両なしの記録が始まり、登録後は新しい記録を始めず同じセッションへ車両を関連付けます。
///
/// iOS 専用の App 配線そのものは macOS のテストでコンパイルされないため、ここでは同じ結び付けをテスト内で組み立てます。
@MainActor
final class VehicleManagementModelManualAdapterUseWiringTests: XCTestCase {
    /// 登録済み車両のVINです。
    private static let vin = "JF1ZD8A11P9000001"

    /// 記録の調停役の組み立てです。
    private var harness: VehicleRecordingCoordinatorHarness!

    /// 調停役へ結び付けたモデルを作り、サインインして一覧の読込まで待ちます。
    ///
    /// 責務: 識別開始・識別終了・車両確定を調停役の入力へ結び付けます。
    /// - Parameters:
    ///   - result: 識別ポートが返す結果。
    ///   - registered: サインイン中アカウントの登録済み車両。
    ///   - wiresUnregisteredRegistration: `unregisteredConnectionVehicleDidRegister` を `.unregisteredVehicleRegistered` へつなぐか。
    ///   - wiresObservedVINRegistration: `vehicleDidRegister` を `.observedVINVehicleRegistered` へつなぐか。
    /// - Returns: 一覧表示中のモデル。
    private func wiredModel(
        result: Result<VehicleIdentificationSnapshot, any Error>,
        registered: [VehicleProfile] = [],
        wiresUnregisteredRegistration: Bool = true,
        wiresObservedVINRegistration: Bool = true
    ) async throws -> VehicleManagementModel {
        harness = VehicleRecordingCoordinatorHarness()
        harness.signIn()
        harness.register(registered)
        let coordinator: VehicleRecordingCoordinator = harness.coordinator
        let lifecycle = harness.lifecycle
        let model = VehicleManagementModel(
            state: VehicleManagementState(),
            repository: harness.vehicleRepository,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(identification: ScriptedVehicleIdentificationPort(result: result)),
            photoImporter: ObservedVINRegistrationPhotoImportStub(),
            connectionVehicleDidResolve: { vehicle, endpoint, identification in
                coordinator.startManualRecording(.manualConnection(vehicle: vehicle, endpoint: endpoint, identification: identification))
            },
            unregisteredConnectionDidStart: { endpoint, identification in
                coordinator.startManualRecording(.manualUnregisteredConnection(endpoint: endpoint, identification: identification))
            },
            unregisteredConnectionVehicleDidRegister: { vehicle in
                if wiresUnregisteredRegistration { lifecycle.send(.unregisteredVehicleRegistered(vehicle)) }
            },
            vehicleDidRegister: { vehicle, _ in
                if wiresObservedVINRegistration { lifecycle.send(.observedVINVehicleRegistered(vehicle)) }
            },
            connectionIdentificationWillBegin: { coordinator.manualConnectionIdentificationWillBegin() },
            connectionIdentificationDidEnd: { coordinator.manualConnectionIdentificationDidEnd() }
        )
        model.send(.accountIdentifierChanged(VehicleRecordingCoordinatorHarness.account))
        try await BLEBoundedWaiter.waitUntil("車両一覧の読込") { model.state.hasLoadedVehicles }
        return model
    }

    /// 識別を要求し、識別が終わる(準備完了か登録確認か失敗)まで上限付きで待ちます。
    ///
    /// 責務: 識別要求を送り、識別中でなくなるまで待ちます。
    /// - Parameter model: 一覧表示中のモデル。
    private func identify(_ model: VehicleManagementModel) async throws {
        model.send(.identifyRequested(VehicleRecordingCoordinatorHarness.endpoint))
        try await BLEBoundedWaiter.waitUntil("識別の終了") {
            [.readyToConnect, .confirmingIdentification, .failed].contains(model.state.phase)
        }
        try await BLEBoundedWaiter.settle()
    }

    /// 識別から記録へ続いた場合、「使い始めた」は1回で、記録が終わった時に「使い終えた」が1回伝わります。
    ///
    /// 責務: 識別終了の時点では終了が出ず、テレメトリ終了で1回出ることを確認します。
    func testIdentificationToRecordingIsOneManualUse() async throws {
        let snapshot = VehicleIdentificationSnapshot(vin: Self.vin, fields: [], observedAt: Date(timeIntervalSince1970: 0))
        let model = try await wiredModel(result: .success(snapshot), registered: [VehicleProfile(vin: Self.vin, name: "BRZ")])

        try await identify(model)
        XCTAssertEqual(model.state.phase, .readyToConnect)
        XCTAssertEqual(harness.manualUseBeganCount, 1)
        XCTAssertEqual(harness.manualUseEndedCount, 0)
        XCTAssertEqual(harness.telemetryRequests.count, 1)

        harness.telemetryDidEnd(reason: .userDisconnected)
        XCTAssertEqual(harness.manualUseBeganCount, 1)
        XCTAssertEqual(harness.manualUseEndedCount, 1)
    }

    /// 識別が失敗した場合、「使い始めた」と「使い終えた」が1回ずつ伝わり、記録は始まりません。
    ///
    /// 責務: 失敗の識別で開始・終了が1回ずつであることを確認します。
    func testFailedIdentificationIsOneManualUse() async throws {
        let model = try await wiredModel(result: .failure(VehicleIdentificationError.connectionFailed))

        try await identify(model)

        XCTAssertEqual(model.state.phase, .failed)
        XCTAssertEqual(harness.manualUseBeganCount, 1)
        XCTAssertEqual(harness.manualUseEndedCount, 1)
        XCTAssertTrue(harness.telemetryRequests.isEmpty)
    }

    /// 未登録で登録確認へ進んだ間は記録を開始せずアダプターを占有し、「登録せず接続」で車両なしの記録を1回開始し、
    /// その後の観測VIN登録で同じセッションに車両が入り、記録の終了で「使い終えた」が1回伝わります。
    ///
    /// 責務: 確認待ち先行記録の防止と、「登録せず接続」から登録・記録終了までが1回の手動使用になることを確認します。
    func testUnregisteredConfirmationWaitsBeforeRecordingAndConfirmedBindsLaterRegistration() async throws {
        let snapshot = VehicleIdentificationSnapshot(vin: Self.vin, fields: [], observedAt: Date(timeIntervalSince1970: 0))
        let model = try await wiredModel(result: .success(snapshot), wiresUnregisteredRegistration: false)

        try await identify(model)
        XCTAssertEqual(model.state.phase, .confirmingIdentification)
        XCTAssertEqual(harness.manualUseBeganCount, 1)
        XCTAssertEqual(harness.manualUseEndedCount, 0)
        XCTAssertTrue(harness.telemetryRequests.isEmpty, "確認待ち中に先行記録しない")
        XCTAssertNil(harness.lifecycle.activeSession)

        model.send(.unregisteredConnectionConfirmed)
        XCTAssertEqual(harness.telemetryRequests.map(\.vehicle), [nil])
        XCTAssertEqual(harness.telemetryRequests.first?.observedVIN, Self.vin)
        let session = try XCTUnwrap(harness.lifecycle.activeSession)
        XCTAssertEqual(harness.manualUseBeganCount, 1)
        XCTAssertEqual(harness.manualUseEndedCount, 0)

        model.send(.observedVINRegistrationRequested(Self.vin))
        var vehicle = try XCTUnwrap(model.state.editingVehicle)
        vehicle.name = "BRZ"
        model.send(.vehicleSaved(vehicle))
        try await BLEBoundedWaiter.waitUntil("登録の保存") { model.state.phase == .idle }
        try await BLEBoundedWaiter.settle()

        XCTAssertEqual(harness.telemetryRequests.count, 1)
        XCTAssertEqual(harness.lifecycle.activeSession?.id, session.id)
        XCTAssertEqual(harness.lifecycle.activeSession?.vehicle?.id, vehicle.id)
        XCTAssertEqual(harness.manualUseBeganCount, 1)
        XCTAssertEqual(harness.manualUseEndedCount, 0)
        harness.telemetryDidEnd(reason: .userDisconnected)
        XCTAssertEqual(harness.manualUseEndedCount, 1)
    }

    /// 未登録確認から「登録して接続」を保存した場合は、保存完了後に登録済み車両として1回だけ記録を開始します。
    ///
    /// 責務: 確認中非開始 → 保存完了で `connectionVehicleDidResolve` 経由の記録開始と1回の手動使用になることを確認します。
    func testUnregisteredPromptRegistrationStartsRegisteredRecordingOnceOnSave() async throws {
        let model = try await wiredModel(result: .success(unregisteredSnapshot()))

        try await identify(model)
        XCTAssertTrue(harness.telemetryRequests.isEmpty)
        XCTAssertEqual(harness.manualUseBeganCount, 1)
        XCTAssertEqual(harness.manualUseEndedCount, 0)

        model.send(.identificationConfirmed)
        var vehicle = try XCTUnwrap(model.state.editingVehicle)
        vehicle.name = "BRZ"
        model.send(.vehicleSaved(vehicle))
        try await BLEBoundedWaiter.waitUntil("登録の保存") { model.state.phase == .idle }
        try await BLEBoundedWaiter.settle()

        XCTAssertEqual(harness.telemetryRequests.count, 1)
        XCTAssertEqual(harness.telemetryRequests.first?.vehicle?.id, vehicle.id)
        XCTAssertEqual(harness.lifecycle.activeSession?.vehicle?.id, vehicle.id)
        XCTAssertEqual(harness.manualUseBeganCount, 1)
        XCTAssertEqual(harness.manualUseEndedCount, 0)

        harness.telemetryDidEnd(reason: .userDisconnected)
        XCTAssertEqual(harness.manualUseEndedCount, 1)
    }

    /// 未登録確認をキャンセルした場合は記録を始めず、手動使用を1回終了します。
    ///
    /// 責務: キャンセルで記録が0件のまま占有が解放されることを確認します。
    func testRegistrationCancellationReleasesManualUseWithoutRecording() async throws {
        let model = try await wiredModel(result: .success(unregisteredSnapshot()))

        try await identify(model)
        XCTAssertEqual(harness.manualUseBeganCount, 1)
        XCTAssertEqual(harness.manualUseEndedCount, 0)

        model.send(.registrationCancelled)

        XCTAssertTrue(harness.telemetryRequests.isEmpty)
        XCTAssertNil(harness.lifecycle.activeSession)
        XCTAssertEqual(harness.manualUseBeganCount, 1)
        XCTAssertEqual(harness.manualUseEndedCount, 1)
    }

    /// 未登録車両の識別観測です。
    ///
    /// 責務: 登録済み車両に無い代表VINを読めた識別観測を返します。
    /// - Returns: 識別観測。
    private func unregisteredSnapshot() -> VehicleIdentificationSnapshot {
        VehicleIdentificationSnapshot(vin: Self.vin, fields: [], observedAt: Date(timeIntervalSince1970: 0))
    }
}
