#if os(macOS)
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MacOSGarageToolbarState` の表示条件・選択車両有無・同期中状態・各ボタン仕様・アクション変換を検証します。
@MainActor
final class MacOSGarageToolbarStateTests: XCTestCase {
    /// 選択車両なし・待機中では選択操作群が空になり、同期と追加のみ有効提示されることを検証します。
    ///
    /// 責務: 一覧全体操作群（同期・車両を追加）のラベルキー・ヘルプキー・シンボル・強調表示・識別子を確認します。
    func testToolbarStateWithoutSelectedVehicleWhenIdle() {
        let state = VehicleManagementState(phase: .idle)
        let subject = MacOSGarageToolbarState(state: state, selectedVehicle: nil)

        XCTAssertTrue(subject.isVisible)
        XCTAssertTrue(subject.selectionItems.isEmpty)
        XCTAssertEqual(subject.catalogItems.count, 2)

        let refreshItem = subject.catalogItems[0]
        XCTAssertEqual(refreshItem.id, "macos-garage-toolbar-refresh")
        XCTAssertEqual(refreshItem.titleKey, "garage.refresh")
        XCTAssertEqual(refreshItem.helpKey, "garage.refresh")
        XCTAssertEqual(refreshItem.symbolName, "arrow.clockwise")
        XCTAssertFalse(refreshItem.isProminent)
        XCTAssertTrue(refreshItem.isEnabled)
        XCTAssertEqual(refreshItem.accessibilityIdentifier, "macos-garage-toolbar-refresh")
        XCTAssertEqual(refreshItem.action, .refresh)

        let addItem = subject.catalogItems[1]
        XCTAssertEqual(addItem.id, "macos-garage-add")
        XCTAssertEqual(addItem.titleKey, "garage.add_vehicle")
        XCTAssertEqual(addItem.helpKey, "garage.add_vehicle")
        XCTAssertEqual(addItem.symbolName, "plus")
        XCTAssertTrue(addItem.isProminent)
        XCTAssertTrue(addItem.isEnabled)
        XCTAssertEqual(addItem.accessibilityIdentifier, "macos-garage-add")
        XCTAssertEqual(addItem.action, .manualRegistration)
    }

    /// 選択車両あり・待機中では編集と PID 設定が提示され、全 4 ボタンが有効であることを検証します。
    ///
    /// 責務: 選択車両操作群のラベルキー・ヘルプキー・シンボル・強調なし・ID紐付きアクションを確認します。
    func testToolbarStateWithSelectedVehicleWhenIdle() {
        let vehicle = VehicleProfile(vin: "JF1ZD8A11P9000001", name: "BRZ")
        let state = VehicleManagementState(phase: .idle, vehicles: [vehicle])
        let subject = MacOSGarageToolbarState(state: state, selectedVehicle: vehicle)

        XCTAssertTrue(subject.isVisible)
        XCTAssertEqual(subject.selectionItems.count, 2)
        XCTAssertEqual(subject.catalogItems.count, 2)

        let editItem = subject.selectionItems[0]
        XCTAssertEqual(editItem.id, "macos-garage-toolbar-edit")
        XCTAssertEqual(editItem.titleKey, "garage.toolbar.edit")
        XCTAssertEqual(editItem.helpKey, "garage.toolbar.edit")
        XCTAssertEqual(editItem.symbolName, "slider.horizontal.3")
        XCTAssertFalse(editItem.isProminent)
        XCTAssertTrue(editItem.isEnabled)
        XCTAssertEqual(editItem.accessibilityIdentifier, "macos-garage-toolbar-edit")
        XCTAssertEqual(editItem.action, .edit(vehicle.id))

        let pidItem = subject.selectionItems[1]
        XCTAssertEqual(pidItem.id, "macos-garage-toolbar-pid")
        XCTAssertEqual(pidItem.titleKey, "garage.toolbar.pid_settings")
        XCTAssertEqual(pidItem.helpKey, "garage.toolbar.pid_settings")
        XCTAssertEqual(pidItem.symbolName, "waveform.path.ecg")
        XCTAssertFalse(pidItem.isProminent)
        XCTAssertTrue(pidItem.isEnabled)
        XCTAssertEqual(pidItem.accessibilityIdentifier, "macos-garage-toolbar-pid")
        XCTAssertEqual(pidItem.action, .pidSettings(vehicle.id))

        XCTAssertTrue(subject.catalogItems.allSatisfy(\.isEnabled))
    }

    /// 同期中（`.loading`）では同期ボタンのみ無効化され、他の操作ボタンは有効のまま維持されることを検証します。
    ///
    /// 責務: `phase == .loading` における選択車両あり・なし双方での有効/無効状態を確認します。
    func testToolbarStateDuringLoadingDisablesOnlyRefresh() {
        let vehicle = VehicleProfile(vin: "JF1ZD8", name: "BRZ")
        let loadingState = VehicleManagementState(phase: .loading, vehicles: [vehicle])

        let withSelection = MacOSGarageToolbarState(state: loadingState, selectedVehicle: vehicle)
        XCTAssertTrue(withSelection.isVisible)
        XCTAssertEqual(withSelection.selectionItems.map(\.isEnabled), [true, true])
        XCTAssertEqual(withSelection.catalogItems.map(\.isEnabled), [false, true])

        let withoutSelection = MacOSGarageToolbarState(state: loadingState, selectedVehicle: nil)
        XCTAssertTrue(withoutSelection.isVisible)
        XCTAssertTrue(withoutSelection.selectionItems.isEmpty)
        XCTAssertEqual(withoutSelection.catalogItems.map(\.isEnabled), [false, true])
    }

    /// 編集中または識別確認中の状態ではツールバー全体が非表示になり、操作項目が空になることを検証します。
    ///
    /// 責務: `editingVehicle != nil` および `phase == .confirmingIdentification` での非表示ガードを確認します。
    func testToolbarStateIsHiddenWhileEditingOrConfirmingIdentification() {
        let vehicle = VehicleProfile(vin: "JF1ZD8", name: "BRZ")

        let editingState = VehicleManagementState(phase: .editing, editingVehicle: vehicle)
        let editingToolbar = MacOSGarageToolbarState(state: editingState, selectedVehicle: vehicle)
        XCTAssertFalse(editingToolbar.isVisible)
        XCTAssertTrue(editingToolbar.selectionItems.isEmpty)
        XCTAssertTrue(editingToolbar.catalogItems.isEmpty)

        let registeringState = VehicleManagementState(phase: .registering, editingVehicle: vehicle)
        let registeringToolbar = MacOSGarageToolbarState(state: registeringState, selectedVehicle: nil)
        XCTAssertFalse(registeringToolbar.isVisible)
        XCTAssertTrue(registeringToolbar.selectionItems.isEmpty)
        XCTAssertTrue(registeringToolbar.catalogItems.isEmpty)

        let confirmingState = VehicleManagementState(phase: .confirmingIdentification)
        let confirmingToolbar = MacOSGarageToolbarState(state: confirmingState, selectedVehicle: vehicle)
        XCTAssertFalse(confirmingToolbar.isVisible)
        XCTAssertTrue(confirmingToolbar.selectionItems.isEmpty)
        XCTAssertTrue(confirmingToolbar.catalogItems.isEmpty)
    }

    /// `Action.managementAction` が各ツールバー操作を対応する `VehicleManagementAction` へ変換することを検証します。
    ///
    /// 責務: 全 4 操作ケースのアクション変換結果を確認します。
    func testActionMapsToVehicleManagementAction() {
        let vehicleID = VehicleID()

        if case let .editRequested(resolvedID) = MacOSGarageToolbarState.Action.edit(vehicleID).managementAction {
            XCTAssertEqual(resolvedID, vehicleID)
        } else {
            XCTFail("edit が .editRequested へ変換されませんでした")
        }

        if case let .pidSettingsRequested(resolvedID) = MacOSGarageToolbarState.Action.pidSettings(vehicleID).managementAction {
            XCTAssertEqual(resolvedID, vehicleID)
        } else {
            XCTFail("pidSettings が .pidSettingsRequested へ変換されませんでした")
        }

        if case .refreshRequested = MacOSGarageToolbarState.Action.refresh.managementAction {
            // 期待通り
        } else {
            XCTFail("refresh が .refreshRequested へ変換されませんでした")
        }

        if case .manualRegistrationRequested = MacOSGarageToolbarState.Action.manualRegistration.managementAction {
            // 期待通り
        } else {
            XCTFail("manualRegistration が .manualRegistrationRequested へ変換されませんでした")
        }
    }
}
#endif
