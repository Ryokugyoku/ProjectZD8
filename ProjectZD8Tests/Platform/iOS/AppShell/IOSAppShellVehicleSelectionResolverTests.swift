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

    /// `preferActiveConnection` 指定時に有効な接続中車両を既存選択より優先し、無効・未接続・削除時は安全にフォールバックすることを検証します。
    ///
    /// 責務: 新規 OBD 接続確定時の自動追従と、無効な接続車両 ID・削除段階での誤追従防止を確認します。
    func testResolveSelectedVehicleIDWithPreferActiveConnection() {
        let current = VehicleProfile(vin: "JF1ZD8A11P9000001", name: "BRZ", isDefault: false)
        let defaultVehicle = VehicleProfile(vin: "JF1ZD8A11P9000002", name: "GR86", isDefault: true)
        let connected = VehicleProfile(vin: "JF1ZD8A11P9000003", name: "WRX", isDefault: false)
        let vehicles = [current, defaultVehicle, connected]

        // 有効な接続中車両がある場合は既存選択より優先する
        XCTAssertEqual(
            IOSAppShellVehicleSelectionResolver.resolveSelectedVehicleID(
                currentSelectedVehicleID: current.id,
                vehicles: vehicles,
                activeConnectionVehicleID: connected.id,
                accountDeletionPhase: .idle,
                preferActiveConnection: true
            ),
            connected.id
        )

        // 接続中車両が未登録 ID の場合は既存選択を維持する
        XCTAssertEqual(
            IOSAppShellVehicleSelectionResolver.resolveSelectedVehicleID(
                currentSelectedVehicleID: current.id,
                vehicles: vehicles,
                activeConnectionVehicleID: VehicleID(),
                accountDeletionPhase: .idle,
                preferActiveConnection: true
            ),
            current.id
        )

        // 接続中車両が nil の場合は既存選択、それも無ければ既定車両へフォールバックする
        XCTAssertEqual(
            IOSAppShellVehicleSelectionResolver.resolveSelectedVehicleID(
                currentSelectedVehicleID: current.id,
                vehicles: vehicles,
                activeConnectionVehicleID: nil,
                accountDeletionPhase: .idle,
                preferActiveConnection: true
            ),
            current.id
        )
        XCTAssertEqual(
            IOSAppShellVehicleSelectionResolver.resolveSelectedVehicleID(
                currentSelectedVehicleID: nil,
                vehicles: vehicles,
                activeConnectionVehicleID: nil,
                accountDeletionPhase: .idle,
                preferActiveConnection: true
            ),
            defaultVehicle.id
        )

        // アカウント削除中や車両空配列では preferActiveConnection: true でも nil を返す
        XCTAssertNil(
            IOSAppShellVehicleSelectionResolver.resolveSelectedVehicleID(
                currentSelectedVehicleID: current.id,
                vehicles: vehicles,
                activeConnectionVehicleID: connected.id,
                accountDeletionPhase: .deleting,
                preferActiveConnection: true
            )
        )
        XCTAssertNil(
            IOSAppShellVehicleSelectionResolver.resolveSelectedVehicleID(
                currentSelectedVehicleID: current.id,
                vehicles: [],
                activeConnectionVehicleID: connected.id,
                accountDeletionPhase: .idle,
                preferActiveConnection: true
            )
        )
    }

    /// Maintenance への選択同期可否（編集ドラフト・保存中・確認アラート）の全 8 通りの組合せを検証します。
    ///
    /// 責務: 3 条件がすべて `false` のときのみ `true` を返し、編集中・保存中・確認中の割り込みを遮断することを確認します。
    func testCanSyncMaintenanceSelectionAllCombinations() {
        let combinations: [(Bool, Bool, Bool, Bool)] = [
            (false, false, false, true),
            (true, false, false, false),
            (false, true, false, false),
            (false, false, true, false),
            (true, true, false, false),
            (true, false, true, false),
            (false, true, true, false),
            (true, true, true, false)
        ]

        for (draftIsActive, isSaving, hasPendingConfirmation, expected) in combinations {
            XCTAssertEqual(
                IOSAppShellVehicleSelectionResolver.canSyncMaintenanceSelection(
                    draftIsActive: draftIsActive,
                    isSaving: isSaving,
                    hasPendingConfirmation: hasPendingConfirmation
                ),
                expected,
                "(\(draftIsActive), \(isSaving), \(hasPendingConfirmation)) の判定が不一致"
            )
        }
    }

    /// 有効な登録車両間での明示的な選択切替時に Maintenance からの逆同期を許可することを検証します。
    ///
    /// 責務: Maintenance 画面の車両切替が AppShell 側へ伝播する正常系条件を確認します。
    func testShouldAdoptMaintenanceSelectionAllowsValidExplicitSwitch() {
        let first = VehicleProfile(vin: "JF1ZD8A11P9000001", name: "BRZ", isDefault: false)
        let second = VehicleProfile(vin: "JF1ZD8A11P9000002", name: "GR86", isDefault: true)
        let third = VehicleProfile(vin: "JF1ZD8A11P9000003", name: "WRX", isDefault: false)
        let vehicles = [first, second, third]

        XCTAssertTrue(
            IOSAppShellVehicleSelectionResolver.shouldAdoptMaintenanceSelection(
                oldValue: first.id,
                newValue: second.id,
                currentAppShellSelection: first.id,
                vehicles: vehicles,
                accountDeletionPhase: .idle
            )
        )

        XCTAssertTrue(
            IOSAppShellVehicleSelectionResolver.shouldAdoptMaintenanceSelection(
                oldValue: first.id,
                newValue: second.id,
                currentAppShellSelection: nil,
                vehicles: vehicles,
                accountDeletionPhase: .idle
            )
        )

        XCTAssertTrue(
            IOSAppShellVehicleSelectionResolver.shouldAdoptMaintenanceSelection(
                oldValue: first.id,
                newValue: second.id,
                currentAppShellSelection: third.id,
                vehicles: vehicles,
                accountDeletionPhase: .idle
            )
        )
    }

    /// 自動フォールバック・クリア・同値・ループ抑止・アカウント削除中の各境界で逆同期を拒否することを検証します。
    ///
    /// 責務: 誤逆同期や双方向同期ループを引き起こす全境界条件で `false` を返すことを確認します。
    func testShouldAdoptMaintenanceSelectionRejectsFallbackLoopAndDeletion() {
        let first = VehicleProfile(vin: "JF1ZD8A11P9000001", name: "BRZ", isDefault: false)
        let second = VehicleProfile(vin: "JF1ZD8A11P9000002", name: "GR86", isDefault: true)
        let outsideID = VehicleID()
        let anotherOutsideID = VehicleID()
        let vehicles = [first, second]

        let rejectedCases: [(String, VehicleID?, VehicleID?, VehicleID?, [VehicleProfile], AccountDeletionPhase)] = [
            ("初回読込 (nil -> first)", nil, first.id, second.id, vehicles, .idle),
            ("選択クリア (first -> nil)", first.id, nil, first.id, vehicles, .idle),
            ("双方 nil", nil, nil, first.id, vehicles, .idle),
            ("同値遷移 (first -> first)", first.id, first.id, second.id, vehicles, .idle),
            ("AppShell と既に同値 (ループ抑止)", first.id, second.id, second.id, vehicles, .idle),
            ("削除車両からの自動フォールバック (outside -> first)", outsideID, first.id, second.id, vehicles, .idle),
            ("遷移先が無効車両 (first -> outside)", first.id, outsideID, first.id, vehicles, .idle),
            ("双方無効車両", outsideID, anotherOutsideID, nil, vehicles, .idle),
            ("車両空配列", first.id, second.id, first.id, [], .idle)
        ]

        for (label, oldValue, newValue, appShellSelection, targetVehicles, deletionPhase) in rejectedCases {
            XCTAssertFalse(
                IOSAppShellVehicleSelectionResolver.shouldAdoptMaintenanceSelection(
                    oldValue: oldValue,
                    newValue: newValue,
                    currentAppShellSelection: appShellSelection,
                    vehicles: targetVehicles,
                    accountDeletionPhase: deletionPhase
                ),
                "\(label) は拒否されるべき"
            )
        }

        for phase in [AccountDeletionPhase.warning, .reviewing, .deleting, .failed] {
            XCTAssertFalse(
                IOSAppShellVehicleSelectionResolver.shouldAdoptMaintenanceSelection(
                    oldValue: first.id,
                    newValue: second.id,
                    currentAppShellSelection: first.id,
                    vehicles: vehicles,
                    accountDeletionPhase: phase
                ),
                "アカウント削除段階 \(phase) では逆同期を拒否するべき"
            )
        }
    }
}
#endif
