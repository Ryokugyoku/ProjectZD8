import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleManagementState` の画面ルーティング・操作可否・競合判定プロパティを検証します。
@MainActor
final class VehicleManagementStateTests: XCTestCase {
    /// `shouldPresentRegistrationInHome` が OBD 識別・確認・Home 由来登録・失敗時のみ `true` を返すことを検証します。
    ///
    /// 責務: Garage の一覧同期失敗・手動登録・編集・接続待機で Home タブを乗っ取らないことを確認します。
    func testShouldPresentRegistrationInHomeCoversAllPhasesAndOrigins() {
        var state = VehicleManagementState()
        for phase in [VehicleManagementState.Phase.identifying, .confirmingIdentification, .failed] {
            state.phase = phase
            XCTAssertTrue(state.shouldPresentRegistrationInHome, "\(phase)")
        }

        state.phase = .registering
        for origin in [VehicleManagementState.RegistrationOrigin.connectionIdentification, .observedVIN] {
            state.registrationOrigin = origin
            XCTAssertTrue(state.shouldPresentRegistrationInHome, "\(origin)")
        }
        for origin in [VehicleManagementState.RegistrationOrigin.garageManual, .unregisteredConnection] {
            state.registrationOrigin = origin
            XCTAssertFalse(state.shouldPresentRegistrationInHome, "\(origin)")
        }
        state.registrationOrigin = nil
        XCTAssertFalse(state.shouldPresentRegistrationInHome)

        for phase in [VehicleManagementState.Phase.idle, .loading, .editing, .readyToConnect] {
            state.phase = phase
            XCTAssertFalse(state.shouldPresentRegistrationInHome, "\(phase)")
        }
    }

    /// `isPersistenceBusy`, `isEditingOrRegistering`, `canStartRefresh`, `canApplyLoadedOutcome`, `isConnectionWorkflowActive` を検証します。
    ///
    /// 責務: 永続化競合防止・編集中保護・接続ワークフロー保護の全境界条件を確認します。
    func testConcurrencyAndWorkflowGuardProperties() {
        var state = VehicleManagementState()
        XCTAssertFalse(state.isPersistenceBusy)
        XCTAssertFalse(state.isEditingOrRegistering)
        XCTAssertTrue(state.canStartRefresh)
        XCTAssertTrue(state.canApplyLoadedOutcome)
        XCTAssertFalse(state.isConnectionWorkflowActive)

        state.isSaving = true
        XCTAssertTrue(state.isPersistenceBusy)
        XCTAssertFalse(state.canStartRefresh)
        state.isSaving = false
        state.isDeleting = true
        XCTAssertTrue(state.isPersistenceBusy)
        XCTAssertFalse(state.canStartRefresh)
        state.isDeleting = false

        state.phase = .editing
        XCTAssertTrue(state.isEditingOrRegistering)
        XCTAssertFalse(state.canStartRefresh)
        XCTAssertFalse(state.canApplyLoadedOutcome)

        state.phase = .loading
        XCTAssertTrue(state.canApplyLoadedOutcome)
        state.editingVehicle = VehicleProfile(vin: "V", name: "N")
        XCTAssertFalse(state.canApplyLoadedOutcome)
        state.editingVehicle = nil

        state.phase = .identifying
        XCTAssertTrue(state.isConnectionWorkflowActive)
        XCTAssertFalse(state.canApplyLoadedOutcome)

        state.phase = .confirmingIdentification
        XCTAssertTrue(state.isConnectionWorkflowActive)

        state.phase = .registering
        state.registrationOrigin = .connectionIdentification
        XCTAssertTrue(state.isConnectionWorkflowActive)
        XCTAssertTrue(state.isEditingOrRegistering)

        state.registrationOrigin = .garageManual
        XCTAssertFalse(state.isConnectionWorkflowActive)

        state.phase = .idle
        state.editingVehicle = nil
        XCTAssertTrue(state.canStartRefresh)
        XCTAssertTrue(state.canApplyLoadedOutcome)

        state.specificationLookup.isSheetPresented = true
        XCTAssertFalse(state.canStartRefresh)
        XCTAssertFalse(state.canApplyLoadedOutcome)
        state.specificationLookup.isSheetPresented = false

        state.specificationLookup.phase = .runningOCR
        XCTAssertFalse(state.canStartRefresh)
        XCTAssertFalse(state.canApplyLoadedOutcome)
    }
}
