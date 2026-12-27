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

    /// 選択車両あり・待機中では編集のみが提示され、全 3 ボタン（編集・同期・追加）が有効であることを検証します。
    ///
    /// 責務: 選択車両操作群が `edit` のみ（PID 設定を含まない）であることと、ラベルキー・ヘルプキー・シンボル・識別子・ID紐付きアクションを確認します。
    func testToolbarStateWithSelectedVehicleWhenIdle() {
        let vehicle = VehicleProfile(vin: "JF1ZD8A11P9000001", name: "BRZ")
        let state = VehicleManagementState(phase: .idle, vehicles: [vehicle])
        let subject = MacOSGarageToolbarState(state: state, selectedVehicle: vehicle)

        XCTAssertTrue(subject.isVisible)
        XCTAssertEqual(subject.selectionItems.count, 1)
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
        XCTAssertEqual(withSelection.selectionItems.map(\.isEnabled), [true])
        XCTAssertEqual(withSelection.catalogItems.map(\.isEnabled), [false, true])

        let withoutSelection = MacOSGarageToolbarState(state: loadingState, selectedVehicle: nil)
        XCTAssertTrue(withoutSelection.isVisible)
        XCTAssertTrue(withoutSelection.selectionItems.isEmpty)
        XCTAssertEqual(withoutSelection.catalogItems.map(\.isEnabled), [false, true])
    }

    /// 編集中または識別確認中の状態ではツールバー全体が非表示になり、操作項目が空になることを検証します。
    ///
    /// 責務: `editingVehicle != nil` および `phase == .confirmingIdentification` の各境界条件で非表示ガードが働くことを確認します。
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

        let idleWithDraftState = VehicleManagementState(phase: .idle, editingVehicle: vehicle)
        let idleWithDraftToolbar = MacOSGarageToolbarState(state: idleWithDraftState, selectedVehicle: vehicle)
        XCTAssertFalse(idleWithDraftToolbar.isVisible)
        XCTAssertTrue(idleWithDraftToolbar.selectionItems.isEmpty)
        XCTAssertTrue(idleWithDraftToolbar.catalogItems.isEmpty)

        let confirmingWithSelection = MacOSGarageToolbarState(
            state: VehicleManagementState(phase: .confirmingIdentification),
            selectedVehicle: vehicle
        )
        XCTAssertFalse(confirmingWithSelection.isVisible)
        XCTAssertTrue(confirmingWithSelection.selectionItems.isEmpty)
        XCTAssertTrue(confirmingWithSelection.catalogItems.isEmpty)

        let confirmingWithoutSelection = MacOSGarageToolbarState(
            state: VehicleManagementState(phase: .confirmingIdentification),
            selectedVehicle: nil
        )
        XCTAssertFalse(confirmingWithoutSelection.isVisible)
        XCTAssertTrue(confirmingWithoutSelection.selectionItems.isEmpty)
        XCTAssertTrue(confirmingWithoutSelection.catalogItems.isEmpty)
    }

    /// エラー状態やその他非編集フェーズ（`editingVehicle == nil`）ではツールバーが表示され全操作が有効であることを検証します。
    ///
    /// 責務: `.failed`・`.identifying`・`.readyToConnect` 状態および `editingVehicle == nil` 境界で再同期・編集が妨げられないことを確認します。
    func testToolbarStateRemainsVisibleAndEnabledInFailedAndOtherNonEditingPhases() {
        let vehicle = VehicleProfile(vin: "JF1ZD8", name: "BRZ")
        let phases: [VehicleManagementState.Phase] = [.failed, .identifying, .readyToConnect, .editing]

        for phase in phases {
            let state = VehicleManagementState(
                phase: phase,
                vehicles: [vehicle],
                editingVehicle: nil,
                failureKey: phase == .failed ? "garage.error" : nil
            )
            let subject = MacOSGarageToolbarState(state: state, selectedVehicle: vehicle)
            XCTAssertTrue(subject.isVisible, "phase=\(phase) で非表示になりました")
            XCTAssertEqual(subject.selectionItems.map(\.accessibilityIdentifier), ["macos-garage-toolbar-edit"])
            XCTAssertTrue(subject.selectionItems.allSatisfy(\.isEnabled))
            XCTAssertEqual(subject.catalogItems.map(\.isEnabled), [true, true])
        }
    }

    /// `Action.managementAction` が各ツールバー操作を対応する `VehicleManagementAction` へ変換することを検証します。
    ///
    /// 責務: 全 3 操作ケース（`.edit` / `.refresh` / `.manualRegistration`）のアクション変換結果を確認します。
    func testActionMapsToVehicleManagementAction() {
        let vehicleID = VehicleID()

        if case let .editRequested(resolvedID) = MacOSGarageToolbarState.Action.edit(vehicleID).managementAction {
            XCTAssertEqual(resolvedID, vehicleID)
        } else {
            XCTFail("edit が .editRequested へ変換されませんでした")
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
