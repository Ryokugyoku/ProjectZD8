#if os(iOS)
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `IOSAppShellVehicleSelectionResolver` の選択車両解決優先順位を検証します。
@MainActor
final class IOSAppShellVehicleSelectionResolverTests: XCTestCase {
    /// 既存選択維持・接続中車両優先・既定車両フォールバック・削除時クリアを検証します。
    ///
    /// 責務: iOS AppShell 共通の `selectedVehicleID` 解決規則の全分岐を確認します。
    func testResolveSelectedVehicleIDPriorityAndDeletionGuard() {
        let first = VehicleProfile(vin: "JF1ZD8A11P9000001", name: "BRZ", isDefault: false)
        let defaultVehicle = VehicleProfile(vin: "JF1ZD8A11P9000002", name: "GR86", isDefault: true)
        let connectedVehicle = VehicleProfile(vin: "JF1ZD8A11P9000003", name: "WRX", isDefault: false)
        let vehicles = [first, defaultVehicle, connectedVehicle]

        XCTAssertEqual(
            IOSAppShellVehicleSelectionResolver.resolveSelectedVehicleID(
                currentSelectedVehicleID: first.id,
                vehicles: vehicles,
                activeConnectionVehicleID: connectedVehicle.id,
                accountDeletionPhase: .idle
            ),
            first.id
        )

        XCTAssertEqual(
            IOSAppShellVehicleSelectionResolver.resolveSelectedVehicleID(
                currentSelectedVehicleID: VehicleID(),
                vehicles: vehicles,
                activeConnectionVehicleID: connectedVehicle.id,
                accountDeletionPhase: .idle
            ),
            connectedVehicle.id
        )

        XCTAssertEqual(
            IOSAppShellVehicleSelectionResolver.resolveSelectedVehicleID(
                currentSelectedVehicleID: nil,
                vehicles: vehicles,
                activeConnectionVehicleID: nil,
                accountDeletionPhase: .idle
            ),
            defaultVehicle.id
        )

        XCTAssertEqual(
            IOSAppShellVehicleSelectionResolver.resolveSelectedVehicleID(
                currentSelectedVehicleID: nil,
                vehicles: [first],
                activeConnectionVehicleID: nil,
                accountDeletionPhase: .idle
            ),
            first.id
        )
    }

    /// 無効な接続中車両 ID フォールバックとアカウント削除中・車両空配列時のクリアを検証します。
    ///
    /// 責務: `activeConnectionVehicleID` が存在しない場合、削除中、および車両未登録時の境界条件を確認します。
    func testResolveSelectedVehicleIDFallsBackOnInvalidActiveVehicleAndGuardsDeletion() {
        let first = VehicleProfile(vin: "JF1ZD8A11P9000001", name: "BRZ", isDefault: false)
        let defaultVehicle = VehicleProfile(vin: "JF1ZD8A11P9000002", name: "GR86", isDefault: true)
        let connectedVehicle = VehicleProfile(vin: "JF1ZD8A11P9000003", name: "WRX", isDefault: false)
        let vehicles = [first, defaultVehicle, connectedVehicle]

        XCTAssertEqual(
            IOSAppShellVehicleSelectionResolver.resolveSelectedVehicleID(
                currentSelectedVehicleID: nil,
                vehicles: vehicles,
                activeConnectionVehicleID: VehicleID(),
                accountDeletionPhase: .idle
            ),
            defaultVehicle.id
        )

        XCTAssertEqual(
            IOSAppShellVehicleSelectionResolver.resolveSelectedVehicleID(
                currentSelectedVehicleID: nil,
                vehicles: [first],
                activeConnectionVehicleID: VehicleID(),
                accountDeletionPhase: .idle
            ),
            first.id
        )

        for phase in [AccountDeletionPhase.warning, .reviewing, .deleting, .failed] {
            XCTAssertNil(
                IOSAppShellVehicleSelectionResolver.resolveSelectedVehicleID(
                    currentSelectedVehicleID: first.id,
                    vehicles: vehicles,
                    activeConnectionVehicleID: connectedVehicle.id,
                    accountDeletionPhase: phase
                )
            )
        }

        XCTAssertNil(
            IOSAppShellVehicleSelectionResolver.resolveSelectedVehicleID(
                currentSelectedVehicleID: first.id,
                vehicles: [],
                activeConnectionVehicleID: nil,
                accountDeletionPhase: .idle
            )
        )
    }
}
#endif
