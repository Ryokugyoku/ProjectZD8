#if os(macOS)
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MacOSPIDSettingsExplorerSheetTransition` の状態遷移・往復復帰・削除/キャンセルガードを検証します。
final class MacOSPIDSettingsExplorerSheetTransitionTests: XCTestCase {
    /// すべての非 `.idle` アカウント削除段階です。
    private let nonIdleDeletionPhases: [AccountDeletionPhase] = [
        .warning,
        .reviewing,
        .deleting,
        .failed
    ]

    /// テスト用の車両プロフィールを生成します。
    ///
    /// 責務: 指定した VIN と任意型式コードで最小限の車両プロフィールを構築します。
    private func makeVehicle(
        id: VehicleID = VehicleID(),
        vin: String = "JF1ZD8A11P9000001",
        name: String = "BRZ",
        modelCode: String? = nil
    ) -> VehicleProfile {
        VehicleProfile(
            id: id,
            vin: vin,
            name: name,
            modelCode: modelCode
        )
    }

    // MARK: - 起動・表示判定

    /// 登録済み車両が存在しアカウント削除中でない場合だけ、PID 設定の起動と表示を許可します。
    ///
    /// 責務: `canOpenPIDSettings` と `isPIDSettingsSheetPresented` の正常系・未登録・`nil`・削除中境界を確認します。
    func testCanOpenAndIsPIDSettingsSheetPresentedGuards() {
        let target = makeVehicle()
        let missingID = VehicleID()

        XCTAssertTrue(
            MacOSPIDSettingsExplorerSheetTransition.canOpenPIDSettings(
                vehicleID: target.id,
                vehicles: [target],
                accountDeletionPhase: .idle
            )
        )
        XCTAssertFalse(
            MacOSPIDSettingsExplorerSheetTransition.canOpenPIDSettings(
                vehicleID: missingID,
                vehicles: [target],
                accountDeletionPhase: .idle
            )
        )
        XCTAssertFalse(
            MacOSPIDSettingsExplorerSheetTransition.canOpenPIDSettings(
                vehicleID: target.id,
                vehicles: [],
                accountDeletionPhase: .idle
            )
        )
        XCTAssertFalse(
            MacOSPIDSettingsExplorerSheetTransition.isPIDSettingsSheetPresented(
                pidSettingsVehicleID: nil,
                vehicles: [target],
                accountDeletionPhase: .idle
            )
        )
        XCTAssertFalse(
            MacOSPIDSettingsExplorerSheetTransition.isPIDSettingsSheetPresented(
                pidSettingsVehicleID: missingID,
                vehicles: [target],
                accountDeletionPhase: .idle
            )
        )
        XCTAssertFalse(
            MacOSPIDSettingsExplorerSheetTransition.isPIDSettingsSheetPresented(
                pidSettingsVehicleID: target.id,
                vehicles: [],
                accountDeletionPhase: .idle
            )
        )
        XCTAssertTrue(
            MacOSPIDSettingsExplorerSheetTransition.isPIDSettingsSheetPresented(
                pidSettingsVehicleID: target.id,
                vehicles: [target],
                accountDeletionPhase: .idle
            )
        )

        for phase in nonIdleDeletionPhases {
            XCTAssertFalse(
                MacOSPIDSettingsExplorerSheetTransition.canOpenPIDSettings(
                    vehicleID: target.id,
                    vehicles: [target],
                    accountDeletionPhase: phase
                )
            )
            XCTAssertFalse(
                MacOSPIDSettingsExplorerSheetTransition.isPIDSettingsSheetPresented(
                    pidSettingsVehicleID: target.id,
                    vehicles: [target],
                    accountDeletionPhase: phase
                )
            )
        }
    }

    // MARK: - explorerVehicleContext

    /// 設定対象車両を優先し、未指定時は選択車両へフォールバックして型式コードを解決します。
    ///
    /// 責務: `displayModelCode`（trim のみ）優先・特別 PID 辞書フォールバック・非混入境界・両方 `nil` 境界を網羅します。
    func testExplorerVehicleContextResolutionAndFallback() {
        let settingsVehicle = makeVehicle(vin: "JF1ZN6A11P9000001", name: "86", modelCode: "  zn8  ")
        let fallbackVehicle = makeVehicle(vin: "JF1ZN8A11P9000002", name: "GR86", modelCode: "   ")
        let noCodeZD8Vehicle = makeVehicle(vin: "JF1ZD8A11P9000003", name: "BRZ", modelCode: "   ")
        let missingID = VehicleID()
        let vehicles = [settingsVehicle, fallbackVehicle, noCodeZD8Vehicle]
        let specialMap: [VehicleID: String] = [
            settingsVehicle.id: "IGNORED",
            fallbackVehicle.id: "ZN8-SPECIAL",
            missingID: "ORPHAN"
        ]

        XCTAssertEqual(
            MacOSPIDSettingsExplorerSheetTransition.explorerVehicleContext(
                pidSettingsVehicleID: settingsVehicle.id,
                fallbackSelectedVehicleID: fallbackVehicle.id,
                vehicles: vehicles,
                specialPIDModelCodeByVehicleID: specialMap
            ),
            .init(vehicleID: settingsVehicle.id, modelCode: "zn8")
        )
        XCTAssertEqual(
            MacOSPIDSettingsExplorerSheetTransition.explorerVehicleContext(
                pidSettingsVehicleID: noCodeZD8Vehicle.id,
                fallbackSelectedVehicleID: settingsVehicle.id,
                vehicles: vehicles,
                specialPIDModelCodeByVehicleID: specialMap
            ),
            .init(vehicleID: noCodeZD8Vehicle.id, modelCode: nil)
        )
        XCTAssertEqual(
            MacOSPIDSettingsExplorerSheetTransition.explorerVehicleContext(
                pidSettingsVehicleID: nil,
                fallbackSelectedVehicleID: fallbackVehicle.id,
                vehicles: vehicles,
                specialPIDModelCodeByVehicleID: specialMap
            ),
            .init(vehicleID: fallbackVehicle.id, modelCode: "ZN8-SPECIAL")
        )
        XCTAssertEqual(
            MacOSPIDSettingsExplorerSheetTransition.explorerVehicleContext(
                pidSettingsVehicleID: nil,
                fallbackSelectedVehicleID: missingID,
                vehicles: vehicles,
                specialPIDModelCodeByVehicleID: specialMap
            ),
            .init(vehicleID: missingID, modelCode: "ORPHAN")
        )
        XCTAssertEqual(
            MacOSPIDSettingsExplorerSheetTransition.explorerVehicleContext(
                pidSettingsVehicleID: nil,
                fallbackSelectedVehicleID: fallbackVehicle.id,
                vehicles: vehicles,
                specialPIDModelCodeByVehicleID: [:]
            ),
            .init(vehicleID: fallbackVehicle.id, modelCode: nil)
        )
        XCTAssertEqual(
            MacOSPIDSettingsExplorerSheetTransition.explorerVehicleContext(
                pidSettingsVehicleID: nil,
                fallbackSelectedVehicleID: nil,
                vehicles: vehicles,
                specialPIDModelCodeByVehicleID: specialMap
            ),
            .init(vehicleID: nil, modelCode: nil)
        )
    }

    // MARK: - 往復状態遷移

    /// PID 設定シートから探索シートを開き、閉鎖後に元の PID 設定シートへ往復復帰します。
    ///
    /// 責務: `.idle` → `.suspendingPIDSettingsForExplorer` → `.presentingExplorer` → `.idle` の一連の遷移と復帰車両 ID を確認します。
    func testRoundTripFromPIDSettingsToExplorerAndRestore() {
        let vehicle = makeVehicle()
        var transition = MacOSPIDSettingsExplorerSheetTransition()
        XCTAssertEqual(transition.phase, .idle)
        XCTAssertTrue(transition.shouldClosePIDSettingsInteractively(isPresented: false))
        XCTAssertFalse(transition.shouldClosePIDSettingsInteractively(isPresented: true))

        let beginOutcome = transition.beginOpeningPIDExplorer(pidSettingsVehicleID: vehicle.id)
        XCTAssertEqual(
            beginOutcome,
            .init(shouldClosePIDSettings: true, shouldPresentExplorerImmediately: false)
        )
        XCTAssertEqual(transition.phase, .suspendingPIDSettingsForExplorer(returnVehicleID: vehicle.id))
        XCTAssertFalse(transition.shouldClosePIDSettingsInteractively(isPresented: false))
        XCTAssertFalse(transition.shouldClosePIDSettingsInteractively(isPresented: true))

        let shouldPresentExplorer = transition.handlePIDSettingsDismiss(accountDeletionPhase: .idle)
        XCTAssertTrue(shouldPresentExplorer)
        XCTAssertEqual(transition.phase, .presentingExplorer(returnVehicleID: vehicle.id))
        XCTAssertFalse(transition.shouldClosePIDSettingsInteractively(isPresented: false))

        let dismissOutcome = transition.handlePIDExplorerDismiss(
            vehicles: [vehicle],
            accountDeletionPhase: .idle
        )
        XCTAssertEqual(dismissOutcome, .init(vehicleIDToRestorePIDSettings: vehicle.id))
        XCTAssertEqual(transition.phase, .idle)
        XCTAssertTrue(transition.shouldClosePIDSettingsInteractively(isPresented: false))
    }

    /// PID 設定シート未表示から直接探索を開いた場合は即時表示し、閉鎖時は復帰しません。
    ///
    /// 責務: `pidSettingsVehicleID == nil` の開始経路で設定閉鎖を出さず、復帰先 `nil` で `.idle` へ戻ることを確認します。
    func testDirectExplorerPresentationDoesNotSuspendOrRestorePIDSettings() {
        let vehicle = makeVehicle()
        var transition = MacOSPIDSettingsExplorerSheetTransition()

        let beginOutcome = transition.beginOpeningPIDExplorer(pidSettingsVehicleID: nil)
        XCTAssertEqual(
            beginOutcome,
            .init(shouldClosePIDSettings: false, shouldPresentExplorerImmediately: true)
        )
        XCTAssertEqual(transition.phase, .presentingExplorer(returnVehicleID: nil))

        let dismissOutcome = transition.handlePIDExplorerDismiss(
            vehicles: [vehicle],
            accountDeletionPhase: .idle
        )
        XCTAssertEqual(dismissOutcome, .init(vehicleIDToRestorePIDSettings: nil))
        XCTAssertEqual(transition.phase, .idle)
    }

    /// 非 `.idle` 状態での `beginOpeningPIDExplorer` 再入を無視し、既存の `phase` と復帰先車両 ID を保持します。
    ///
    /// 責務: `.suspendingPIDSettingsForExplorer` と `.presentingExplorer` での重複呼び出しが no-op となり往復復帰を壊さないことを確認します。
    func testBeginOpeningPIDExplorerIgnoresReentryWhileNotIdle() {
        let primaryVehicle = makeVehicle(name: "BRZ")
        let secondaryVehicle = makeVehicle(vin: "JF1ZN8A11P9000002", name: "GR86")
        let noOpOutcome = MacOSPIDSettingsExplorerSheetTransition.BeginExplorerOutcome(
            shouldClosePIDSettings: false,
            shouldPresentExplorerImmediately: false
        )

        var transition = MacOSPIDSettingsExplorerSheetTransition()
        _ = transition.beginOpeningPIDExplorer(pidSettingsVehicleID: primaryVehicle.id)
        let suspendingInputs: [VehicleID?] = [primaryVehicle.id, secondaryVehicle.id, nil]
        for input in suspendingInputs {
            XCTAssertEqual(transition.beginOpeningPIDExplorer(pidSettingsVehicleID: input), noOpOutcome)
            XCTAssertEqual(transition.phase, .suspendingPIDSettingsForExplorer(returnVehicleID: primaryVehicle.id))
        }

        XCTAssertTrue(transition.handlePIDSettingsDismiss(accountDeletionPhase: .idle))
        XCTAssertEqual(transition.phase, .presentingExplorer(returnVehicleID: primaryVehicle.id))

        for input in suspendingInputs {
            XCTAssertEqual(transition.beginOpeningPIDExplorer(pidSettingsVehicleID: input), noOpOutcome)
            XCTAssertEqual(transition.phase, .presentingExplorer(returnVehicleID: primaryVehicle.id))
        }

        XCTAssertEqual(
            transition.handlePIDExplorerDismiss(vehicles: [primaryVehicle, secondaryVehicle], accountDeletionPhase: .idle),
            .init(vehicleIDToRestorePIDSettings: primaryVehicle.id)
        )
        XCTAssertEqual(transition.phase, .idle)
    }

    /// 通常閉鎖や不正順序の `onDismiss`、および待機中のアカウント削除では探索遷移や復帰を発火しません。
    ///
    /// 責務: `.idle` や `.presentingExplorer` での `handlePIDSettingsDismiss`、および待機中アカウント削除時に `.idle` へ戻し `false` を返すことを確認します。
    func testHandlePIDSettingsDismissRejectsIdleUnexpectedPhaseAndAccountDeletion() {
        let vehicle = makeVehicle()
        var idleTransition = MacOSPIDSettingsExplorerSheetTransition()
        XCTAssertFalse(idleTransition.handlePIDSettingsDismiss(accountDeletionPhase: .idle))
        XCTAssertEqual(idleTransition.phase, .idle)

        var unexpectedTransition = MacOSPIDSettingsExplorerSheetTransition()
        _ = unexpectedTransition.beginOpeningPIDExplorer(pidSettingsVehicleID: nil)
        XCTAssertFalse(unexpectedTransition.handlePIDSettingsDismiss(accountDeletionPhase: .idle))
        XCTAssertEqual(unexpectedTransition.phase, .idle)

        for phase in nonIdleDeletionPhases {
            var deletingTransition = MacOSPIDSettingsExplorerSheetTransition()
            _ = deletingTransition.beginOpeningPIDExplorer(pidSettingsVehicleID: vehicle.id)
            XCTAssertFalse(deletingTransition.handlePIDSettingsDismiss(accountDeletionPhase: phase))
            XCTAssertEqual(deletingTransition.phase, .idle)
        }
    }

    /// 探索中に車両削除・アカウント削除が起きた場合や不正フェーズ時は PID 設定への復帰を抑止します。
    ///
    /// 責務: `handlePIDExplorerDismiss` が削除境界・不正状態でも状態を `.idle` に戻し復帰先 `nil` を返すことを確認します。
    func testHandlePIDExplorerDismissSuppressesRestoreOnDeletionOrInvalidPhase() {
        let vehicle = makeVehicle()

        // 車両削除済み
        var deletedVehicleTransition = MacOSPIDSettingsExplorerSheetTransition()
        _ = deletedVehicleTransition.beginOpeningPIDExplorer(pidSettingsVehicleID: vehicle.id)
        XCTAssertTrue(deletedVehicleTransition.handlePIDSettingsDismiss())
        XCTAssertEqual(
            deletedVehicleTransition.handlePIDExplorerDismiss(
                vehicles: [],
                accountDeletionPhase: .idle
            ),
            .init(vehicleIDToRestorePIDSettings: nil)
        )
        XCTAssertEqual(deletedVehicleTransition.phase, .idle)

        // アカウント削除進行中
        for phase in nonIdleDeletionPhases {
            var deletingTransition = MacOSPIDSettingsExplorerSheetTransition()
            _ = deletingTransition.beginOpeningPIDExplorer(pidSettingsVehicleID: vehicle.id)
            XCTAssertTrue(deletingTransition.handlePIDSettingsDismiss())
            XCTAssertEqual(
                deletingTransition.handlePIDExplorerDismiss(
                    vehicles: [vehicle],
                    accountDeletionPhase: phase
                ),
                .init(vehicleIDToRestorePIDSettings: nil)
            )
            XCTAssertEqual(deletingTransition.phase, .idle)
        }

        // 不正フェーズ（.idle / .suspendingPIDSettingsForExplorer）
        var idleTransition = MacOSPIDSettingsExplorerSheetTransition()
        XCTAssertEqual(
            idleTransition.handlePIDExplorerDismiss(vehicles: [vehicle], accountDeletionPhase: .idle),
            .init(vehicleIDToRestorePIDSettings: nil)
        )
        XCTAssertEqual(idleTransition.phase, .idle)

        var suspendingTransition = MacOSPIDSettingsExplorerSheetTransition()
        _ = suspendingTransition.beginOpeningPIDExplorer(pidSettingsVehicleID: vehicle.id)
        XCTAssertEqual(
            suspendingTransition.handlePIDExplorerDismiss(vehicles: [vehicle], accountDeletionPhase: .idle),
            .init(vehicleIDToRestorePIDSettings: nil)
        )
        XCTAssertEqual(suspendingTransition.phase, .idle)
    }
}
#endif
