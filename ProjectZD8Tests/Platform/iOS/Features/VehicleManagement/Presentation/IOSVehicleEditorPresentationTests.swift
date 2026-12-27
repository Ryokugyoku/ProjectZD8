#if os(iOS)
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `IOSVehicleEditorPresentation` のモーダル表示可否・スワイプ閉じ抑止・キャンセル分岐を検証します。
@MainActor
final class IOSVehicleEditorPresentationTests: XCTestCase {
    /// 車両管理の全段階です。
    private let allPhases: [VehicleManagementState.Phase] = [
        .idle, .loading, .identifying, .confirmingIdentification, .registering, .editing, .readyToConnect, .failed
    ]

    /// すべての新規登録開始導線（`nil` 含む）です。
    private let allRegistrationOrigins: [VehicleManagementState.RegistrationOrigin?] = [
        .connectionIdentification, .observedVIN, .garageManual, .unregisteredConnection, nil
    ]

    /// `isPresented(state:)` が `editingVehicle != nil` かつ `.registering` / `.editing` のときのみ `true` を返すことを検証します。
    ///
    /// 責務: 観測 VIN 登録を含む全登録導線と既存車両編集でモーダルが開き、対象不在や他段階では開かないことを確認します。
    func testIsPresentedRequiresEditingVehicleAndEditorPhase() {
        var stateWithoutVehicle = VehicleManagementState()
        stateWithoutVehicle.editingVehicle = nil
        for phase in allPhases {
            stateWithoutVehicle.phase = phase
            XCTAssertFalse(IOSVehicleEditorPresentation.isPresented(state: stateWithoutVehicle), "\(phase)")
        }

        var stateWithVehicle = VehicleManagementState()
        stateWithVehicle.editingVehicle = VehicleProfile(vin: "JF1ZD8A0000000001", name: "BRZ")

        for phase in allPhases where phase != .registering && phase != .editing {
            stateWithVehicle.phase = phase
            XCTAssertFalse(IOSVehicleEditorPresentation.isPresented(state: stateWithVehicle), "\(phase)")
        }

        stateWithVehicle.phase = .editing
        XCTAssertTrue(IOSVehicleEditorPresentation.isPresented(state: stateWithVehicle))

        stateWithVehicle.phase = .registering
        for origin in allRegistrationOrigins {
            stateWithVehicle.registrationOrigin = origin
            XCTAssertTrue(
                IOSVehicleEditorPresentation.isPresented(state: stateWithVehicle),
                "\(String(describing: origin))"
            )
        }
    }

    /// `isInteractiveDismissDisabled(hasUnsavedChanges:isSaving:)` の全 4 組合せを検証します。
    ///
    /// 責務: 未保存変更があるか保存処理中のどちらかを満たす場合にスワイプ閉じを抑止することを確認します。
    func testIsInteractiveDismissDisabledCoversAllCombinations() {
        XCTAssertFalse(IOSVehicleEditorPresentation.isInteractiveDismissDisabled(hasUnsavedChanges: false, isSaving: false))
        XCTAssertTrue(IOSVehicleEditorPresentation.isInteractiveDismissDisabled(hasUnsavedChanges: true, isSaving: false))
        XCTAssertTrue(IOSVehicleEditorPresentation.isInteractiveDismissDisabled(hasUnsavedChanges: false, isSaving: true))
        XCTAssertTrue(IOSVehicleEditorPresentation.isInteractiveDismissDisabled(hasUnsavedChanges: true, isSaving: true))
    }

    /// `decideCancelAction` と `CancelDecision.immediateAction` が全 8 組合せで期待通りの遷移方針を返すことを検証します。
    ///
    /// 責務: 保存中の操作無視、未保存変更あり時のアラート表示、未変更時の登録/編集別即時終了を網羅確認します。
    func testDecideCancelActionAndImmediateActionCoverAllCombinations() {
        for hasUnsavedChanges in [false, true] {
            for isRegistration in [false, true] {
                let savingDecision = IOSVehicleEditorPresentation.decideCancelAction(
                    hasUnsavedChanges: hasUnsavedChanges,
                    isSaving: true,
                    isRegistration: isRegistration
                )
                XCTAssertEqual(savingDecision, .ignored)
                XCTAssertNil(savingDecision.immediateAction)
            }
        }

        for isRegistration in [false, true] {
            let unsavedDecision = IOSVehicleEditorPresentation.decideCancelAction(
                hasUnsavedChanges: true,
                isSaving: false,
                isRegistration: isRegistration
            )
            XCTAssertEqual(unsavedDecision, .showDiscardAlert)
            XCTAssertNil(unsavedDecision.immediateAction)
        }

        let regDecision = IOSVehicleEditorPresentation.decideCancelAction(
            hasUnsavedChanges: false,
            isSaving: false,
            isRegistration: true
        )
        XCTAssertEqual(regDecision, .dismissRegistration)
        assertAction(regDecision.immediateAction, isRegistration: true)

        let editDecision = IOSVehicleEditorPresentation.decideCancelAction(
            hasUnsavedChanges: false,
            isSaving: false,
            isRegistration: false
        )
        XCTAssertEqual(editDecision, .dismissEdit)
        assertAction(editDecision.immediateAction, isRegistration: false)
    }

    /// `immediateAction` が登録/編集種別に応じたキャンセルアクションであることを検証する補助です。
    ///
    /// 責務: `VehicleManagementAction` の非 `Equatable` ケースをパターンマッチで厳密に確認します。
    private func assertAction(
        _ action: VehicleManagementAction?,
        isRegistration: Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        switch (action, isRegistration) {
        case (.some(.registrationCancelled), true), (.some(.editCancelled), false):
            break
        default:
            XCTFail("期待しないキャンセルアクションです: \(String(describing: action)) (isRegistration=\(isRegistration))", file: file, line: line)
        }
    }
}
#endif
