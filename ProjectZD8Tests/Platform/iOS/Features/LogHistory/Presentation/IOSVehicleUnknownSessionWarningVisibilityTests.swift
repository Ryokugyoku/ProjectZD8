#if os(iOS)
import XCTest
@testable import ProjectZD8

/// iOS のホームとガレージで車両不明ログの警告を出すかどうか `IOSVehicleUnknownSessionWarningVisibility` を検証します。
@MainActor
final class IOSVehicleUnknownSessionWarningVisibilityTests: XCTestCase {
    /// 車両管理の全 8 段階です。
    private let allPhases: [VehicleManagementState.Phase] = [
        .idle, .loading, .identifying, .confirmingIdentification, .registering, .editing, .readyToConnect, .failed
    ]

    /// 警告を表示できる車両管理の 4 段階です。
    private let visiblePhases: [VehicleManagementState.Phase] = [
        .idle, .loading, .readyToConnect, .failed
    ]

    /// 警告を抑止する車両管理の 4 段階です。
    private let suppressedPhases: [VehicleManagementState.Phase] = [
        .identifying, .confirmingIdentification, .registering, .editing
    ]

    /// 警告なし（`.hidden`）は全 8 段階で表示しません。
    ///
    /// 責務: `.hidden` および 0 件生成で全段階が `false` になることを確認します。
    func testHiddenWarningIsNeverVisibleAcrossAllPhases() {
        for phase in allPhases {
            XCTAssertFalse(
                IOSVehicleUnknownSessionWarningVisibility.isVisible(warning: .hidden, vehiclePhase: phase),
                "\(phase)"
            )
            XCTAssertFalse(
                IOSVehicleUnknownSessionWarningVisibility.isVisible(warning: VehicleUnknownSessionWarning(count: 0), vehiclePhase: phase),
                "\(phase)"
            )
        }
    }

    /// 識別・登録・編集以外の 4 段階では、件数ありと照会失敗の両方を表示します。
    ///
    /// 責務: `.idle` / `.loading` / `.readyToConnect` / `.failed` で `.sessions` と `.loadFailed` が `true` になることを確認します。
    func testVisibleWarningsShownOutsideRegistrationFlow() {
        let warnings: [VehicleUnknownSessionWarning] = [.sessions(count: 1), .sessions(count: 3), .loadFailed]
        for phase in visiblePhases {
            for warning in warnings {
                XCTAssertTrue(
                    IOSVehicleUnknownSessionWarningVisibility.isVisible(warning: warning, vehiclePhase: phase),
                    "\(phase) - \(warning)"
                )
            }
        }
    }

    /// 識別・確認・登録・編集の 4 段階では、表示対象の警告でも抑止します。
    ///
    /// 責務: `.identifying` / `.confirmingIdentification` / `.registering` / `.editing` で `.sessions` と `.loadFailed` が `false` になることを確認します。
    func testVisibleWarningsSuppressedDuringRegistrationFlow() {
        let warnings: [VehicleUnknownSessionWarning] = [.sessions(count: 1), .sessions(count: 3), .loadFailed]
        for phase in suppressedPhases {
            for warning in warnings {
                XCTAssertFalse(
                    IOSVehicleUnknownSessionWarningVisibility.isVisible(warning: warning, vehiclePhase: phase),
                    "\(phase) - \(warning)"
                )
            }
        }
    }
}
#endif
