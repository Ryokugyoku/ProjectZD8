#if os(macOS)
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MacOSSidebarVehicleSelectorState` の 5 フェーズ判定、選択優先順位、表示名整形、Maintenance 同期ガードを検証します。
@MainActor
final class MacOSSidebarVehicleSelectorStateTests: XCTestCase {
    private typealias Target = MacOSSidebarVehicleSelectorState

    // MARK: - resolvePhase

    /// アカウント削除中（`.idle` 以外）の段階では車両有無や読込中にかかわらず `.disabledEmpty` になることを検証します。
    ///
    /// 責務: アカウント削除中の誤操作・旧車両残留を防ぐ最優先ガードを確認します。
    func testResolvePhaseReturnsDisabledEmptyDuringAccountDeletion() {
        let vehicle = makeVehicle(name: "Subaru BRZ")
        let nonIdlePhases: [AccountDeletionPhase] = [.warning, .reviewing, .deleting, .failed]

        for deletionPhase in nonIdlePhases {
            let withVehicles = Target.resolvePhase(
                vehicles: [vehicle], vehiclePhase: .loading, hasLoadedVehicles: true,
                failureKey: "error.load_failed", accountDeletionPhase: deletionPhase
            )
            XCTAssertEqual(withVehicles, .disabledEmpty, "段階 \(deletionPhase) で .disabledEmpty にならない")

            let withoutVehicles = Target.resolvePhase(
                vehicles: [], vehiclePhase: .idle, hasLoadedVehicles: true,
                failureKey: nil, accountDeletionPhase: deletionPhase
            )
            XCTAssertEqual(withoutVehicles, .disabledEmpty)
        }
    }

    /// 車両が 1 台以上ある場合は再読込中や過去の失敗キーがあっても `.selectable` を維持することを検証します。
    ///
    /// 責務: 再同期時の表示チラつき防止を確認します。
    func testResolvePhaseReturnsSelectableWhenVehiclesExistEvenWhileLoadingOrFailed() {
        let vehicle = makeVehicle(name: "Subaru BRZ")

        XCTAssertEqual(
            Target.resolvePhase(
                vehicles: [vehicle], vehiclePhase: .loading, hasLoadedVehicles: true,
                failureKey: nil, accountDeletionPhase: .idle
            ),
            .selectable
        )
        XCTAssertEqual(
            Target.resolvePhase(
                vehicles: [vehicle], vehiclePhase: .failed, hasLoadedVehicles: false,
                failureKey: "error.sync", accountDeletionPhase: .idle
            ),
            .selectable
        )
    }

    /// 車両 0 台かつ通常状態での `.loading`・`.unavailable`・`.empty`・`.disabledEmpty` の全分岐を検証します。
    ///
    /// 責務: 初回読込中・失敗・確定済み 0 台・未確定 0 台の各フェーズ判定順序を確認します。
    func testResolvePhaseEmptyVehicleBranches() {
        XCTAssertEqual(
            Target.resolvePhase(
                vehicles: [], vehiclePhase: .loading, hasLoadedVehicles: true,
                failureKey: "error.sync", accountDeletionPhase: .idle
            ),
            .loading
        )
        XCTAssertEqual(
            Target.resolvePhase(
                vehicles: [], vehiclePhase: .failed, hasLoadedVehicles: true,
                failureKey: "error.sync", accountDeletionPhase: .idle
            ),
            .unavailable
        )
        XCTAssertEqual(
            Target.resolvePhase(
                vehicles: [], vehiclePhase: .idle, hasLoadedVehicles: true,
                failureKey: nil, accountDeletionPhase: .idle
            ),
            .empty
        )
        XCTAssertEqual(
            Target.resolvePhase(
                vehicles: [], vehiclePhase: .idle, hasLoadedVehicles: false,
                failureKey: nil, accountDeletionPhase: .idle
            ),
            .disabledEmpty
        )
    }

    // MARK: - resolveSelectedVehicleID

    /// 車両一覧が空またはアカウント削除中のときは既存選択や接続中 ID があっても `nil` を返すことを検証します。
    ///
    /// 責務: 空状態および削除中の選択 ID クリアを確認します。
    func testResolveSelectedVehicleIDReturnsNilWhenEmptyOrDeletingAccount() {
        let vehicle = makeVehicle(name: "Subaru BRZ", isDefault: true)

        XCTAssertNil(
            Target.resolveSelectedVehicleID(
                currentSelectedVehicleID: vehicle.id, vehicles: [],
                activeConnectionVehicleID: vehicle.id, accountDeletionPhase: .idle,
                preferActiveConnection: true
            )
        )
        XCTAssertNil(
            Target.resolveSelectedVehicleID(
                currentSelectedVehicleID: vehicle.id, vehicles: [vehicle],
                activeConnectionVehicleID: vehicle.id, accountDeletionPhase: .deleting,
                preferActiveConnection: true
            )
        )
    }

    /// 通常時は接続中車両や既定車両が存在しても有効な既存選択を維持することを検証します。
    ///
    /// 責務: 手動選択が一覧再取得で勝手に上書きされないことを確認します。
    func testResolveSelectedVehicleIDPreservesExistingSelectionWhenValid() {
        let first = makeVehicle(name: "First")
        let defaultVehicle = makeVehicle(name: "Default", isDefault: true)
        let connected = makeVehicle(name: "Connected")

        let resolved = Target.resolveSelectedVehicleID(
            currentSelectedVehicleID: first.id,
            vehicles: [first, defaultVehicle, connected],
            activeConnectionVehicleID: connected.id,
            accountDeletionPhase: .idle,
            preferActiveConnection: false
        )

        XCTAssertEqual(resolved, first.id)
    }

    /// `preferActiveConnection == true` のときは有効な接続中車両のみ既存選択より優先し、無効な場合は既存選択を維持することを検証します。
    ///
    /// 責務: 新規接続確定時の追従と、一覧外 ID の安全な無視を確認します。
    func testResolveSelectedVehicleIDPrefersActiveConnectionOnlyWhenValidAndRequested() {
        let current = makeVehicle(name: "Current")
        let connected = makeVehicle(name: "Connected")
        let deletedConnectedID = VehicleID()
        let vehicles = [current, connected]

        XCTAssertEqual(
            Target.resolveSelectedVehicleID(
                currentSelectedVehicleID: current.id, vehicles: vehicles,
                activeConnectionVehicleID: connected.id, accountDeletionPhase: .idle,
                preferActiveConnection: true
            ),
            connected.id
        )
        XCTAssertEqual(
            Target.resolveSelectedVehicleID(
                currentSelectedVehicleID: current.id, vehicles: vehicles,
                activeConnectionVehicleID: deletedConnectedID, accountDeletionPhase: .idle,
                preferActiveConnection: true
            ),
            current.id
        )
    }

    /// 既存選択が `nil` または削除済み ID のとき「接続中 → `isDefault` → 先頭」の順で解決することを検証します。
    ///
    /// 責務: 削除済み ID 残留時のフォールバック優先順位を確認します。
    func testResolveSelectedVehicleIDFallbackOrderWhenCurrentIsNilOrDeleted() {
        let first = makeVehicle(name: "First")
        let defaultOne = makeVehicle(name: "Default 1", isDefault: true)
        let defaultTwo = makeVehicle(name: "Default 2", isDefault: true)
        let connected = makeVehicle(name: "Connected")
        let deletedID = VehicleID()
        let vehicles = [first, defaultOne, defaultTwo, connected]

        // 1. 接続中車両が最優先
        XCTAssertEqual(
            Target.resolveSelectedVehicleID(
                currentSelectedVehicleID: deletedID, vehicles: vehicles,
                activeConnectionVehicleID: connected.id, accountDeletionPhase: .idle
            ),
            connected.id
        )

        // 2. 接続中が nil または一覧外のときは最初の isDefault
        XCTAssertEqual(
            Target.resolveSelectedVehicleID(
                currentSelectedVehicleID: nil, vehicles: vehicles,
                activeConnectionVehicleID: deletedID, accountDeletionPhase: .idle
            ),
            defaultOne.id
        )

        // 3. isDefault も無ければ先頭車両
        XCTAssertEqual(
            Target.resolveSelectedVehicleID(
                currentSelectedVehicleID: deletedID, vehicles: [first, connected],
                activeConnectionVehicleID: nil, accountDeletionPhase: .idle
            ),
            first.id
        )
    }

    // MARK: - resolve

    /// `.selectable` 以外の各フェーズでは `selectedVehicle == nil` かつ `menuItems.isEmpty` になることを検証します。
    ///
    /// 責務: 非選択状態での不要な項目・選択状態残留がないことを確認します。
    func testResolveNonSelectablePhasesClearSelectedVehicleAndMenuItems() {
        let cases: [(VehicleManagementState.Phase, Bool, String?, AccountDeletionPhase, Target.Phase)] = [
            (.loading, false, nil, .idle, .loading),
            (.idle, true, nil, .idle, .empty),
            (.failed, true, "error.sync", .idle, .unavailable),
            (.idle, false, nil, .idle, .disabledEmpty),
            (.idle, true, nil, .deleting, .disabledEmpty)
        ]

        for (vehiclePhase, hasLoaded, failureKey, deletionPhase, expectedPhase) in cases {
            let state = Target.resolve(
                vehicles: [], selectedVehicleID: VehicleID(), activeConnectionVehicleID: VehicleID(),
                vehiclePhase: vehiclePhase, hasLoadedVehicles: hasLoaded,
                failureKey: failureKey, accountDeletionPhase: deletionPhase
            )
            XCTAssertEqual(state.phase, expectedPhase)
            XCTAssertNil(state.selectedVehicle)
            XCTAssertTrue(state.menuItems.isEmpty)
        }
    }

    /// `.selectable` 時は全車両の `MenuItem` と選択中・接続中フラグが正しく組み立てられることを検証します。
    ///
    /// 責務: `selectedVehicle` と `menuItems` の `isSelected` / `isConnected` 整合性を確認します。
    func testResolveSelectableBuildsMenuItemsWithSelectionAndConnectionFlags() {
        let first = makeVehicle(name: "Subaru BRZ", modelYear: 2023)
        let second = makeVehicle(name: "Toyota GR86", modelYear: 2024, isDefault: true)
        let state = Target.resolve(
            vehicles: [first, second], selectedVehicleID: first.id, activeConnectionVehicleID: second.id,
            vehiclePhase: .idle, hasLoadedVehicles: true, failureKey: nil, accountDeletionPhase: .idle
        )

        XCTAssertEqual(state.phase, .selectable)
        XCTAssertEqual(state.menuItems.count, 2)
        XCTAssertEqual(
            state.menuItems[0],
            Target.MenuItem(id: first.id, title: .verbatim("Subaru BRZ 2023"), isSelected: true, isConnected: false)
        )
        XCTAssertEqual(
            state.menuItems[1],
            Target.MenuItem(id: second.id, title: .verbatim("Toyota GR86 2024"), isSelected: false, isConnected: true)
        )
        XCTAssertEqual(state.selectedVehicle, state.menuItems[0])

        let unconnected = Target.resolve(
            vehicles: [first, second], selectedVehicleID: nil, activeConnectionVehicleID: VehicleID(),
            vehiclePhase: .idle, hasLoadedVehicles: true, failureKey: nil, accountDeletionPhase: .idle
        )
        XCTAssertTrue(unconnected.menuItems.allSatisfy { !$0.isConnected })
        XCTAssertEqual(unconnected.selectedVehicle?.id, second.id)
    }

    // MARK: - displayTitle

    /// 車両名と年式を数値グループ区切りなしで整形し、前後空白を除去することを検証します。
    ///
    /// 責務: `2,023` のような区切り混入防止と空白トリムを確認します。
    func testDisplayTitleFormatsNameAndModelYearWithoutGroupingSeparator() {
        let withYear = makeVehicle(name: "  Subaru BRZ (ZD8)  ", modelYear: 2023)
        let withoutYear = makeVehicle(name: "  Subaru BRZ (ZD8)  ", modelYear: nil)

        XCTAssertEqual(Target.displayTitle(for: withYear), .verbatim("Subaru BRZ (ZD8) 2023"))
        XCTAssertEqual(Target.displayTitle(for: withoutYear), .verbatim("Subaru BRZ (ZD8)"))
    }

    /// 車両名末尾に既に同一年式がある場合は重複連結せず、先頭や途中なら末尾に付与することを検証します。
    ///
    /// 責務: 年式の重複表示抑止と非末尾年式の通常付与を確認します。
    func testDisplayTitleSuppressesDuplicateTrailingModelYear() {
        let trailingYear = makeVehicle(name: "BRZ 2023 ", modelYear: 2023)
        let leadingYear = makeVehicle(name: "2023 BRZ", modelYear: 2023)

        XCTAssertEqual(Target.displayTitle(for: trailingYear), .verbatim("BRZ 2023"))
        XCTAssertEqual(Target.displayTitle(for: leadingYear), .verbatim("2023 BRZ 2023"))
    }

    /// 車両名が空または空白のみのとき VIN → OBD 識別子 → `garage.unnamed_vehicle` キーの順でフォールバックすることを検証します。
    ///
    /// 責務: 欠損時の識別子フォールバックおよびロケール追従キー返却を確認します。
    func testDisplayTitleFallsBackFromBlankNameToIdentifierAndUnnamedKey() {
        let vinFallback = makeVehicle(vin: " JF1ZD8A11P9000001 ", name: " \n ", modelYear: 2024)
        let obdFallback = makeVehicle(vin: "", obdIdentifier: " OBD-ZD8-01 ", name: "", modelYear: nil)
        let unnamedWithYear = makeVehicle(vin: "  ", obdIdentifier: "  ", name: "", modelYear: 2023)
        let unnamedWithoutYear = makeVehicle(vin: "", obdIdentifier: nil, name: "   ", modelYear: nil)

        XCTAssertEqual(Target.displayTitle(for: vinFallback), .verbatim("JF1ZD8A11P9000001 2024"))
        XCTAssertEqual(Target.displayTitle(for: obdFallback), .verbatim("OBD-ZD8-01"))
        XCTAssertEqual(Target.displayTitle(for: unnamedWithYear), .localizedKey("garage.unnamed_vehicle", yearSuffix: "2023"))
        XCTAssertEqual(Target.displayTitle(for: unnamedWithoutYear), .localizedKey("garage.unnamed_vehicle", yearSuffix: nil))
    }

    /// 50 文字以上の長大な車両名でもツールチップ用に全文を欠落なく保持することを検証します。
    ///
    /// 責務: 純粋モデル側で文字列を切り詰めないことを確認します。
    func testDisplayTitlePreservesLongVehicleNameForTooltip() {
        let longName = String(repeating: "Subaru-BRZ-ZD8-", count: 4) + "TrackSpec"
        XCTAssertGreaterThan(longName.count, 50)
        let vehicle = makeVehicle(name: longName, modelYear: 2025)

        XCTAssertEqual(Target.displayTitle(for: vehicle), .verbatim("\(longName) 2025"))
    }

    // MARK: - canSyncMaintenanceSelection

    /// 編集ドラフト・保存中・未保存確認アラートの全 8 通りの組合せで同期許可判定を検証します。
    ///
    /// 責務: 3 条件がすべて `false` のときのみ `true` を返すことを確認します。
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
                Target.canSyncMaintenanceSelection(
                    draftIsActive: draftIsActive,
                    isSaving: isSaving,
                    hasPendingConfirmation: hasPendingConfirmation
                ),
                expected
            )
        }
    }

    // MARK: - shouldAdoptMaintenanceSelection

    /// 有効な車両同士で明示的に選択が切り替わったときのみ逆同期を許可することを検証します。
    ///
    /// 責務: Maintenance Picker でのユーザー切替が AppShell へ反映される条件を確認します。
    func testShouldAdoptMaintenanceSelectionAllowsExplicitSwitchBetweenValidVehicles() {
        let first = makeVehicle(name: "First")
        let second = makeVehicle(name: "Second")
        let vehicles = [first, second]

        XCTAssertTrue(
            Target.shouldAdoptMaintenanceSelection(
                oldValue: first.id, newValue: second.id, currentAppShellSelection: first.id,
                vehicles: vehicles, accountDeletionPhase: .idle
            )
        )
        XCTAssertTrue(
            Target.shouldAdoptMaintenanceSelection(
                oldValue: first.id, newValue: second.id, currentAppShellSelection: nil,
                vehicles: vehicles, accountDeletionPhase: .idle
            )
        )
    }

    /// 初回読込や削除車両からの自動フォールバック、同一値、削除中は逆同期を拒否することを検証します。
    ///
    /// 責務: `vehicles.first` フォールバックによる AppShell 優先順位の逆上書きと循環更新を防ぐ境界条件を確認します。
    func testShouldAdoptMaintenanceSelectionRejectsInitialLoadAndInvalidFallbackTransitions() {
        let first = makeVehicle(name: "First")
        let second = makeVehicle(name: "Second")
        let outsideID = VehicleID()
        let vehicles = [first, second]

        let rejectedCases: [(VehicleID?, VehicleID?, VehicleID?, AccountDeletionPhase)] = [
            (nil, first.id, second.id, .idle),          // 初回読込（nil -> first）
            (first.id, nil, first.id, .idle),           // クリア（first -> nil）
            (outsideID, first.id, second.id, .idle),    // 削除車両からのフォールバック（outside -> first）
            (first.id, outsideID, first.id, .idle),     // 遷移先が無効車両
            (first.id, first.id, second.id, .idle),     // 同値遷移
            (first.id, second.id, second.id, .idle),    // AppShell と既に同値（ループ抑止）
            (first.id, second.id, first.id, .deleting)  // アカウント削除中
        ]

        for (oldValue, newValue, appShellSelection, deletionPhase) in rejectedCases {
            XCTAssertFalse(
                Target.shouldAdoptMaintenanceSelection(
                    oldValue: oldValue,
                    newValue: newValue,
                    currentAppShellSelection: appShellSelection,
                    vehicles: vehicles,
                    accountDeletionPhase: deletionPhase
                )
            )
        }
    }

    // MARK: - Helpers

    /// テスト用の `VehicleProfile` を生成します。
    ///
    /// 責務: 検証対象外の必須項目を既定値で埋めて各テストの意図を明確にします。
    private func makeVehicle(
        vin: String = "JF1ZD8TEST0000001",
        obdIdentifier: String? = nil,
        name: String,
        modelYear: Int? = nil,
        isDefault: Bool = false
    ) -> VehicleProfile {
        VehicleProfile(vin: vin, obdIdentifier: obdIdentifier, name: name, modelYear: modelYear, isDefault: isDefault)
    }
}
#endif
