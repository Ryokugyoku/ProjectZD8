#if os(macOS)
import XCTest
@testable import ProjectZD8

/// macOS AppShellが車両識別結果に応じて自動遷移する規則を検証します。
final class MacOSAppShellViewTests: XCTestCase {
    /// 登録済み車両への接続準備完了ではGarageへ遷移しないことを検証します。
    ///
    /// 責務: 登録済み車両の接続段階が自動遷移先を生成しないことを確認します。
    func testRegisteredVehicleDoesNotNavigateToGarage() {
        let destination = MacOSAppShellView.destination(forVehicleManagementPhase: .readyToConnect)

        XCTAssertNil(destination)
    }

    /// 未登録車両の識別確認ではGarageへ遷移することを検証します。
    ///
    /// 責務: 新規登録確認段階をGarage遷移へ変換することを確認します。
    func testUnregisteredVehicleNavigatesToGarage() {
        let destination = MacOSAppShellView.destination(forVehicleManagementPhase: .confirmingIdentification)

        XCTAssertEqual(destination, .garage)
    }

    /// 識別失敗では再試行操作を提供するGarageへ遷移することを検証します。
    ///
    /// 責務: 車両識別失敗段階をGarage遷移へ変換することを確認します。
    func testIdentificationFailureNavigatesToGarage() {
        let destination = MacOSAppShellView.destination(forVehicleManagementPhase: .failed)

        XCTAssertEqual(destination, .garage)
    }

    /// アカウント削除が `.idle` のときは車両管理段階の規則通りに遷移先を解決することを検証します。
    ///
    /// 責務: 通常状態では確認・登録・失敗のみ `.garage` へ遷移し、その他段階では `nil` を返すことを保証します。
    func testDestinationFollowsVehiclePhaseRulesWhenAccountDeletionIsIdle() {
        let garagePhases: [VehicleManagementState.Phase] = [.confirmingIdentification, .registering, .failed]
        let nonGaragePhases: [VehicleManagementState.Phase] = [.idle, .loading, .identifying, .editing, .readyToConnect]

        for phase in garagePhases {
            XCTAssertEqual(
                MacOSAppShellView.destination(forVehicleManagementPhase: phase, accountDeletionPhase: .idle),
                .garage
            )
        }
        for phase in nonGaragePhases {
            XCTAssertNil(
                MacOSAppShellView.destination(forVehicleManagementPhase: phase, accountDeletionPhase: .idle)
            )
        }
    }

    /// アカウント削除進行中の 4 段階では車両識別や失敗が発生しても自動遷移しないことを検証します。
    ///
    /// 責務: 削除フロー進行中に `.garage` への自動遷移が割り込んで進行・失敗表示を覆わないことを保証します。
    func testDestinationReturnsNilAcrossAllVehiclePhasesDuringAccountDeletion() {
        let deletionPhases: [AccountDeletionPhase] = [.warning, .reviewing, .deleting, .failed]
        let vehiclePhases: [VehicleManagementState.Phase] = [
            .idle,
            .loading,
            .identifying,
            .confirmingIdentification,
            .registering,
            .editing,
            .readyToConnect,
            .failed
        ]

        for deletionPhase in deletionPhases {
            for vehiclePhase in vehiclePhases {
                XCTAssertNil(
                    MacOSAppShellView.destination(
                        forVehicleManagementPhase: vehiclePhase,
                        accountDeletionPhase: deletionPhase
                    ),
                    "\(deletionPhase) 中は \(vehiclePhase) でも自動遷移してはいけません"
                )
            }
        }
    }
}
#endif
