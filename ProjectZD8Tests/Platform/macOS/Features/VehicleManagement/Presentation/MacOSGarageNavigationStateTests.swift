#if os(macOS)
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MacOSGarageNavigationState` の旧総括ルート廃止後の空経路維持と `reconcile` 整合を検証します。
@MainActor
final class MacOSGarageNavigationStateTests: XCTestCase {
    /// 初期状態で遷移経路が空であり、`reconcile` 呼び出し後も `nil` かつ空経路が維持されることを検証します。
    ///
    /// 責務: 旧 `.vehicleCondition` 廃止後の `reconcile` が通常時・編集移行時ともに安全に空経路と `nil` を返すことを確認します。
    func testReconcileKeepsEmptyPathAndReturnsNil() {
        let vehicleID = VehicleID()
        var subject = MacOSGarageNavigationState()

        XCTAssertTrue(subject.path.isEmpty)
        XCTAssertNil(subject.reconcile(availableVehicleIDs: [vehicleID]))
        XCTAssertTrue(subject.path.isEmpty)

        XCTAssertNil(subject.reconcile(availableVehicleIDs: [vehicleID], dismissesAllRoutes: true))
        XCTAssertTrue(subject.path.isEmpty)

        XCTAssertNil(subject.reconcile(availableVehicleIDs: []))
        XCTAssertTrue(subject.path.isEmpty)
    }
}
#endif
