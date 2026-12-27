#if os(iOS)
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `IOSVehicleUnknownAssignmentSheetTransition` の逐次モーダル遷移判定とスワイプ閉じガードを、全分岐で検証します。
final class IOSVehicleUnknownAssignmentSheetTransitionTests: XCTestCase {
    /// 共通の fixture です。
    private typealias F = VehicleUnknownSessionFixture

    /// 紐付けシート閉鎖時は、車両登録への一時退避フェーズのときだけ登録起動を許可します。
    ///
    /// 責務: 全3フェーズに対して `onAssignmentSheetDismiss` の返却値を確認します。
    func testOnAssignmentSheetDismiss() {
        XCTAssertFalse(
            IOSVehicleUnknownAssignmentSheetTransition.onAssignmentSheetDismiss(
                registrationFlowPhase: .idle
            )
        )
        XCTAssertTrue(
            IOSVehicleUnknownAssignmentSheetTransition.onAssignmentSheetDismiss(
                registrationFlowPhase: .suspendingSheetForRegistration
            )
        )
        XCTAssertFalse(
            IOSVehicleUnknownAssignmentSheetTransition.onAssignmentSheetDismiss(
                registrationFlowPhase: .awaitingRegistrationCompletion
            )
        )
    }

    /// 車両登録モーダルの起動結果に応じて、開始通知か即時復帰アクションを返します。
    ///
    /// 責務: `isEditorPresented` の `true`/`false` と車両一覧の受け渡しを確認します。
    func testResolveEditorStart() {
        XCTAssertEqual(
            IOSVehicleUnknownAssignmentSheetTransition.resolveEditorStart(
                isEditorPresented: true,
                vehicles: [F.vehicle]
            ),
            .vehicleRegistrationPresentationStarted
        )
        XCTAssertEqual(
            IOSVehicleUnknownAssignmentSheetTransition.resolveEditorStart(
                isEditorPresented: false,
                vehicles: [F.vehicle]
            ),
            .vehicleRegistrationFinished(vehicles: [F.vehicle])
        )
        XCTAssertEqual(
            IOSVehicleUnknownAssignmentSheetTransition.resolveEditorStart(
                isEditorPresented: false,
                vehicles: []
            ),
            .vehicleRegistrationFinished(vehicles: [])
        )
    }

    /// 車両登録モーダル閉鎖時は、紐付け画面からの完了待機フェーズのときだけ復帰通知を許可します。
    ///
    /// 責務: 全3フェーズに対して `onVehicleEditorDismiss` の返却値を確認します。
    func testOnVehicleEditorDismiss() {
        XCTAssertFalse(
            IOSVehicleUnknownAssignmentSheetTransition.onVehicleEditorDismiss(
                registrationFlowPhase: .idle
            )
        )
        XCTAssertFalse(
            IOSVehicleUnknownAssignmentSheetTransition.onVehicleEditorDismiss(
                registrationFlowPhase: .suspendingSheetForRegistration
            )
        )
        XCTAssertTrue(
            IOSVehicleUnknownAssignmentSheetTransition.onVehicleEditorDismiss(
                registrationFlowPhase: .awaitingRegistrationCompletion
            )
        )
    }

    /// スワイプ等による Binding の閉じる操作は、`isPresented == false` かつ `.idle` のときだけ許可します。
    ///
    /// 責務: `isPresented`（`true`/`false`）× 全3フェーズの全6組合せで `shouldDismissAssignmentInteractively` を確認します。
    func testShouldDismissAssignmentInteractively() {
        XCTAssertTrue(
            IOSVehicleUnknownAssignmentSheetTransition.shouldDismissAssignmentInteractively(
                isPresented: false,
                registrationFlowPhase: .idle
            )
        )
        XCTAssertFalse(
            IOSVehicleUnknownAssignmentSheetTransition.shouldDismissAssignmentInteractively(
                isPresented: false,
                registrationFlowPhase: .suspendingSheetForRegistration
            )
        )
        XCTAssertFalse(
            IOSVehicleUnknownAssignmentSheetTransition.shouldDismissAssignmentInteractively(
                isPresented: false,
                registrationFlowPhase: .awaitingRegistrationCompletion
            )
        )
        XCTAssertFalse(
            IOSVehicleUnknownAssignmentSheetTransition.shouldDismissAssignmentInteractively(
                isPresented: true,
                registrationFlowPhase: .idle
            )
        )
        XCTAssertFalse(
            IOSVehicleUnknownAssignmentSheetTransition.shouldDismissAssignmentInteractively(
                isPresented: true,
                registrationFlowPhase: .suspendingSheetForRegistration
            )
        )
        XCTAssertFalse(
            IOSVehicleUnknownAssignmentSheetTransition.shouldDismissAssignmentInteractively(
                isPresented: true,
                registrationFlowPhase: .awaitingRegistrationCompletion
            )
        )
    }
}
#endif
