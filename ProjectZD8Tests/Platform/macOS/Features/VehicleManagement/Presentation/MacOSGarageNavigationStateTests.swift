#if os(macOS)
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MacOSGarageNavigationState` の車両コンディション遷移・重複抑止・削除時ポップ整合を検証します。
@MainActor
final class MacOSGarageNavigationStateTests: XCTestCase {
    /// 総括画面の遷移要求で重複追加を防ぎ、存在車両の経路を維持することを検証します。
    ///
    /// 責務: `openVehicleCondition(for:)` の重複抑止と `reconcile` による有効経路維持を確認します。
    func testOpenAndReconcilePreservesExistingVehicleCondition() {
        let vehicleID = VehicleID()
        var subject = MacOSGarageNavigationState()

        subject.openVehicleCondition(for: vehicleID)
        subject.openVehicleCondition(for: vehicleID)

        XCTAssertEqual(subject.path, [.vehicleCondition(vehicleID)])

        let dismissedID = subject.reconcile(availableVehicleIDs: [vehicleID])

        XCTAssertNil(dismissedID)
        XCTAssertEqual(subject.path, [.vehicleCondition(vehicleID)])
    }

    /// 車両削除により対象車両が消滅したとき、総括画面を安全にポップし削除対象車両 ID を返すことを検証します。
    ///
    /// 責務: `reconcile` が無効になった総括ルートを取り除き、`.dismissed` 送出対象 ID を返すことを確認します。
    func testReconcilePopsDeletedVehicleAndReturnsDismissedVehicleID() {
        let deletedID = VehicleID()
        let remainingID = VehicleID()
        var subject = MacOSGarageNavigationState()
        subject.openVehicleCondition(for: deletedID)

        let dismissedID = subject.reconcile(availableVehicleIDs: [remainingID])

        XCTAssertEqual(dismissedID, deletedID)
        XCTAssertTrue(subject.path.isEmpty)
    }

    /// 編集・識別確認へ遷移するときは全ルートを取り除き、開いていた車両 ID を返すことを検証します。
    ///
    /// 責務: `dismissesAllRoutes == true` で現在経路がクリアされ、クリーンアップ対象が返されることを確認します。
    func testReconcileDismissesAllRoutesWhenEnteringEditorOrConfirmation() {
        let vehicleID = VehicleID()
        var subject = MacOSGarageNavigationState()
        subject.openVehicleCondition(for: vehicleID)

        let dismissedID = subject.reconcile(
            availableVehicleIDs: [vehicleID],
            dismissesAllRoutes: true
        )

        XCTAssertEqual(dismissedID, vehicleID)
        XCTAssertTrue(subject.path.isEmpty)

        XCTAssertNil(subject.reconcile(availableVehicleIDs: [vehicleID], dismissesAllRoutes: true))
        XCTAssertNil(subject.reconcile(availableVehicleIDs: []))
    }
}
#endif
