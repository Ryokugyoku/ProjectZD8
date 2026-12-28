#if os(iOS)
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `IOSAppShellSheetRoute` の識別子一意性・優先順位解決・排他制御・閉鎖判定を検証します。
final class IOSAppShellSheetRouteTests: XCTestCase {
    /// すべてのアカウント削除進行段階です。
    private let nonIdleDeletionPhases: [AccountDeletionPhase] = [
        .warning,
        .reviewing,
        .deleting,
        .failed
    ]

    /// 車両登録退避フローの全フェーズです。
    private let allRegistrationPhases: [VehicleUnknownSessionAssignmentState.VehicleRegistrationFlowPhase] = [
        .idle,
        .suspendingSheetForRegistration,
        .awaitingRegistrationCompletion
    ]

    /// テスト用の最小車両プロフィールを生成します。
    ///
    /// 責務: 登録済み車両の有無や ID 一致を検証するための `VehicleProfile` を構築します。
    private func makeVehicle(
        id: VehicleID = VehicleID(),
        vin: String = "JF1ZD8A11P9000001",
        name: String = "BRZ"
    ) -> VehicleProfile {
        VehicleProfile(id: id, vin: vin, name: name)
    }

    // MARK: - Identifiable / Equatable

    /// 全 4 ケースの `id` が一意かつ安定的であり、`Equatable` が車両 ID を含めて判定することを確認します。
    ///
    /// 責務: SwiftUI `.sheet(item:)` の識別子衝突や異なる車両 ID 間の同一視が起きないことを保証します。
    func testIDAndEqualityForAllRouteCases() {
        let firstVehicleID = VehicleID()
        let secondVehicleID = VehicleID()
        let routes: [IOSAppShellSheetRoute] = [
            .automaticRecordingChoice,
            .vehicleUnknownAssignment,
            .settings,
            .pidSettings(firstVehicleID),
            .pidSettings(secondVehicleID)
        ]

        XCTAssertEqual(IOSAppShellSheetRoute.automaticRecordingChoice.id, "automaticRecordingChoice")
        XCTAssertEqual(IOSAppShellSheetRoute.vehicleUnknownAssignment.id, "vehicleUnknownAssignment")
        XCTAssertEqual(IOSAppShellSheetRoute.settings.id, "settings")
        XCTAssertEqual(
            IOSAppShellSheetRoute.pidSettings(firstVehicleID).id,
            "pidSettings-\(firstVehicleID.rawValue.uuidString)"
        )
        XCTAssertEqual(Set(routes.map(\.id)).count, routes.count)
        XCTAssertEqual(
            IOSAppShellSheetRoute.pidSettings(firstVehicleID),
            IOSAppShellSheetRoute.pidSettings(firstVehicleID)
        )
        XCTAssertNotEqual(
            IOSAppShellSheetRoute.pidSettings(firstVehicleID),
            IOSAppShellSheetRoute.pidSettings(secondVehicleID)
        )
    }

    // MARK: - resolve

    /// すべての表示フラグが無効かつ PID 対象車両が `nil` の場合は `nil` を返します。
    ///
    /// 責務: いずれのシートも要求されていない初期状態でシートを提示しないことを確認します。
    func testResolveReturnsNilWhenNothingPresented() {
        let vehicle = makeVehicle()

        let resolved = IOSAppShellSheetRoute.resolve(
            isVehicleEditorPresented: false,
            isAutomaticRecordingChoicePresented: false,
            isVehicleUnknownAssignmentPresented: false,
            isSettingsPresented: false,
            pidSettingsVehicleID: nil,
            vehicles: [vehicle],
            accountDeletionPhase: .idle
        )

        XCTAssertNil(resolved)
    }

    /// 車両登録・編集 `.fullScreenCover` 表示中は、他シートの条件が揃っていても常に `nil` を返します。
    ///
    /// 責務: `.fullScreenCover` と `.sheet(item:)` の同時提示による Presentation 競合を完全に遮断します。
    func testResolveSuppressesAllSheetsWhileVehicleEditorIsPresented() {
        let vehicle = makeVehicle()
        let scenarios: [(Bool, Bool, Bool, VehicleID?, String)] = [
            (true, true, true, vehicle.id, "allRoutes"),
            (true, false, false, nil, "automaticRecordingChoice"),
            (false, true, false, nil, "vehicleUnknownAssignment"),
            (false, false, true, nil, "settings"),
            (false, false, false, vehicle.id, "pidSettings")
        ]

        for (autoChoice, unknown, settings, pidVehicleID, label) in scenarios {
            let resolved = IOSAppShellSheetRoute.resolve(
                isVehicleEditorPresented: true,
                isAutomaticRecordingChoicePresented: autoChoice,
                isVehicleUnknownAssignmentPresented: unknown,
                isSettingsPresented: settings,
                pidSettingsVehicleID: pidVehicleID,
                vehicles: [vehicle],
                accountDeletionPhase: .idle
            )
            XCTAssertNil(resolved, "車両編集中は \(label) を表示してはいけません")
        }
    }

    /// 複数シート条件が同時に成立する場合は、規定の優先順位で単一ルートのみを返します。
    ///
    /// 責務: 自動記録選択 ＞ 車両不明紐付け ＞ 設定 ＞ PID 設定 の優先順を全重複組合せで保証します。
    func testResolveRespectsRoutePriorityOrder() {
        let vehicle = makeVehicle()
        let resolve: (Bool, Bool, Bool) -> IOSAppShellSheetRoute? = { auto, unknown, settings in
            IOSAppShellSheetRoute.resolve(
                isVehicleEditorPresented: false, isAutomaticRecordingChoicePresented: auto,
                isVehicleUnknownAssignmentPresented: unknown, isSettingsPresented: settings,
                pidSettingsVehicleID: vehicle.id, vehicles: [vehicle], accountDeletionPhase: .idle
            )
        }
        XCTAssertEqual(resolve(true, true, false), .automaticRecordingChoice)
        XCTAssertEqual(resolve(false, true, true), .vehicleUnknownAssignment)
        XCTAssertEqual(resolve(false, false, true), .settings)
        XCTAssertEqual(resolve(false, false, false), .pidSettings(vehicle.id))
    }

    /// `.pidSettings` は対象車両が登録済みかつアカウント削除が `.idle` のときのみ解決されます。
    ///
    /// 責務: 車両削除直後や空一覧、およびアカウント削除中の各段階で `.pidSettings` が残留しないことを確認します。
    func testResolvePIDSettingsRequiresRegisteredVehicleAndIdleDeletion() {
        let vehicle = makeVehicle()
        let missingVehicleID = VehicleID()

        XCTAssertNil(
            IOSAppShellSheetRoute.resolve(
                isVehicleEditorPresented: false,
                isAutomaticRecordingChoicePresented: false,
                isVehicleUnknownAssignmentPresented: false,
                isSettingsPresented: false,
                pidSettingsVehicleID: missingVehicleID,
                vehicles: [vehicle],
                accountDeletionPhase: .idle
            )
        )
        XCTAssertNil(
            IOSAppShellSheetRoute.resolve(
                isVehicleEditorPresented: false,
                isAutomaticRecordingChoicePresented: false,
                isVehicleUnknownAssignmentPresented: false,
                isSettingsPresented: false,
                pidSettingsVehicleID: vehicle.id,
                vehicles: [],
                accountDeletionPhase: .idle
            )
        )

        for phase in nonIdleDeletionPhases {
            XCTAssertNil(
                IOSAppShellSheetRoute.resolve(
                    isVehicleEditorPresented: false,
                    isAutomaticRecordingChoicePresented: false,
                    isVehicleUnknownAssignmentPresented: false,
                    isSettingsPresented: false,
                    pidSettingsVehicleID: vehicle.id,
                    vehicles: [vehicle],
                    accountDeletionPhase: phase
                ),
                "削除段階 \(phase) では PID 設定シートを表示してはいけません"
            )
        }
    }

    /// 各非 PID ルートが他フラグ `false`・`pidSettingsVehicleID: nil` の単独条件で正しく解決されます。
    ///
    /// 責務: `.automaticRecordingChoice`、`.vehicleUnknownAssignment`、`.settings` が
    /// 他ルートの補助フラグや PID 設定対象車両に依存せず単独成立することを保証します。
    func testResolveResolvesEachSingleRouteIndependently() {
        let vehicle = makeVehicle()

        XCTAssertEqual(
            IOSAppShellSheetRoute.resolve(
                isVehicleEditorPresented: false,
                isAutomaticRecordingChoicePresented: true,
                isVehicleUnknownAssignmentPresented: false,
                isSettingsPresented: false,
                pidSettingsVehicleID: nil,
                vehicles: [vehicle],
                accountDeletionPhase: .idle
            ),
            .automaticRecordingChoice
        )
        XCTAssertEqual(
            IOSAppShellSheetRoute.resolve(
                isVehicleEditorPresented: false,
                isAutomaticRecordingChoicePresented: false,
                isVehicleUnknownAssignmentPresented: true,
                isSettingsPresented: false,
                pidSettingsVehicleID: nil,
                vehicles: [vehicle],
                accountDeletionPhase: .idle
            ),
            .vehicleUnknownAssignment
        )
        XCTAssertEqual(
            IOSAppShellSheetRoute.resolve(
                isVehicleEditorPresented: false,
                isAutomaticRecordingChoicePresented: false,
                isVehicleUnknownAssignmentPresented: false,
                isSettingsPresented: true,
                pidSettingsVehicleID: nil,
                vehicles: [vehicle],
                accountDeletionPhase: .idle
            ),
            .settings
        )
    }

    /// アカウント削除進行中の各段階でも `.pidSettings` 以外のシートは抑止されず解決されます。
    ///
    /// 責務: `accountDeletionPhase != .idle` の抑止対象が `.pidSettings` のみであり、
    /// `.automaticRecordingChoice`、`.vehicleUnknownAssignment`、`.settings` が非抑止であることを保証します。
    func testResolveDoesNotSuppressNonPIDRoutesDuringAccountDeletion() {
        let vehicle = makeVehicle()
        let cases: [(Bool, Bool, Bool, IOSAppShellSheetRoute)] = [
            (true, false, false, .automaticRecordingChoice),
            (false, true, false, .vehicleUnknownAssignment),
            (false, false, true, .settings)
        ]

        for phase in nonIdleDeletionPhases {
            for (autoChoice, unknown, settings, expectedRoute) in cases {
                let resolved = IOSAppShellSheetRoute.resolve(
                    isVehicleEditorPresented: false,
                    isAutomaticRecordingChoicePresented: autoChoice,
                    isVehicleUnknownAssignmentPresented: unknown,
                    isSettingsPresented: settings,
                    pidSettingsVehicleID: nil,
                    vehicles: [vehicle],
                    accountDeletionPhase: phase
                )
                XCTAssertEqual(
                    resolved,
                    expectedRoute,
                    "削除段階 \(phase) でも \(expectedRoute) は抑止されてはいけません"
                )
            }
        }
    }

    /// 削除進行中に設定シートが表示中の場合は他シートや `.fullScreenCover` が要求されても `.settings` を優先維持します。
    ///
    /// 責務: `accountDeletionPhase != .idle` かつ `isSettingsPresented == true` 時にプリエンプトしないことを保証します。
    func testResolvePrioritizesSettingsOverAllPreemptingRoutesDuringAccountDeletion() {
        let vehicle = makeVehicle()
        let preemptingFlags: [(Bool, Bool, Bool, String)] = [
            (true, false, false, "vehicleEditor"),
            (false, true, false, "automaticRecordingChoice"),
            (false, false, true, "vehicleUnknownAssignment"),
            (true, true, true, "allPreemptingRoutes")
        ]

        for phase in nonIdleDeletionPhases {
            for (editor, autoChoice, unknown, label) in preemptingFlags {
                let resolved = IOSAppShellSheetRoute.resolve(
                    isVehicleEditorPresented: editor,
                    isAutomaticRecordingChoicePresented: autoChoice,
                    isVehicleUnknownAssignmentPresented: unknown,
                    isSettingsPresented: true,
                    pidSettingsVehicleID: vehicle.id,
                    vehicles: [vehicle],
                    accountDeletionPhase: phase
                )
                XCTAssertEqual(resolved, .settings, "\(phase) で \(label) が .settings を奪ってはいけません")
            }
        }
    }

    /// `isSettingsPresented == false` でも直前が `.settings` かつ削除進行中なら `.settings` を維持し、`.idle` や非設定中は通常通り解決します。
    ///
    /// 責務: `IOSSettingsActionTransition` 等の一時的な `false` 遷移による進行表示消滅（Critical-2）の防止と、解除時・未設定時の非残留を保証します。
    func testResolveMaintainsSettingsWhenWasSettingsPresentedDuringAccountDeletionAndClearsOnIdle() {
        let vehicle = makeVehicle()
        for phase in nonIdleDeletionPhases {
            XCTAssertEqual(IOSAppShellSheetRoute.resolve(
                isVehicleEditorPresented: true, isAutomaticRecordingChoicePresented: true,
                isVehicleUnknownAssignmentPresented: true, isSettingsPresented: false,
                pidSettingsVehicleID: vehicle.id, vehicles: [vehicle], accountDeletionPhase: phase, wasSettingsPresented: true
            ), .settings, "\(phase) では wasSettingsPresented == true により .settings を維持すべきです")
            XCTAssertNil(IOSAppShellSheetRoute.resolve(
                isVehicleEditorPresented: true, isAutomaticRecordingChoicePresented: true,
                isVehicleUnknownAssignmentPresented: true, isSettingsPresented: false,
                pidSettingsVehicleID: vehicle.id, vehicles: [vehicle], accountDeletionPhase: phase, wasSettingsPresented: false
            ), "\(phase) でも未設定かつ車両編集中は .settings を開かず nil にすべきです")
        }
        XCTAssertNil(IOSAppShellSheetRoute.resolve(
            isVehicleEditorPresented: false, isAutomaticRecordingChoicePresented: false,
            isVehicleUnknownAssignmentPresented: false, isSettingsPresented: false,
            pidSettingsVehicleID: nil, vehicles: [vehicle], accountDeletionPhase: .idle, wasSettingsPresented: true
        ))
        XCTAssertEqual(IOSAppShellSheetRoute.resolve(
            isVehicleEditorPresented: false, isAutomaticRecordingChoicePresented: true,
            isVehicleUnknownAssignmentPresented: false, isSettingsPresented: false,
            pidSettingsVehicleID: vehicle.id, vehicles: [vehicle], accountDeletionPhase: .idle, wasSettingsPresented: true
        ), .automaticRecordingChoice)
        XCTAssertNil(IOSAppShellSheetRoute.resolve(
            isVehicleEditorPresented: true, isAutomaticRecordingChoicePresented: true,
            isVehicleUnknownAssignmentPresented: true, isSettingsPresented: false,
            pidSettingsVehicleID: vehicle.id, vehicles: [vehicle], accountDeletionPhase: .idle, wasSettingsPresented: true
        ))
    }

    /// 設定表示中は自動記録選択を抑止して `.settings` を維持し、3 重成立および設定閉鎖後の優先順と抑止回帰を検証します。
    ///
    /// 責務: `isSettingsPresented == true` 中の強制置換抑止、3 重成立時の `.vehicleUnknownAssignment` 選択、閉鎖後優先順を保証します。
    func testResolveSuppressesAutomaticRecordingChoiceWhileSettingsPresented() {
        let vehicle = makeVehicle()
        let resolve: (Bool, Bool, Bool, Bool, AccountDeletionPhase) -> IOSAppShellSheetRoute? = { editor, auto, unknown, settings, phase in
            IOSAppShellSheetRoute.resolve(
                isVehicleEditorPresented: editor, isAutomaticRecordingChoicePresented: auto,
                isVehicleUnknownAssignmentPresented: unknown, isSettingsPresented: settings,
                pidSettingsVehicleID: vehicle.id, vehicles: [vehicle], accountDeletionPhase: phase
            )
        }
        XCTAssertEqual(resolve(false, true, false, true, .idle), .settings)
        XCTAssertEqual(resolve(false, true, true, true, .idle), .vehicleUnknownAssignment)
        XCTAssertEqual(resolve(false, true, true, false, .idle), .automaticRecordingChoice)
        XCTAssertEqual(resolve(false, false, true, false, .idle), .vehicleUnknownAssignment)
        XCTAssertEqual(resolve(false, false, false, false, .idle), .pidSettings(vehicle.id))
        XCTAssertEqual(resolve(true, true, true, true, .deleting), .settings)
        XCTAssertNil(resolve(true, true, true, true, .idle))
    }

    // MARK: - interactiveDismissTarget

    /// 対話的閉鎖判定が必須選択シートと車両登録退避中の紐付けシートを遮断し、他ルートのみ許可することを確認します。
    ///
    /// 責務: スワイプ閉じ時に選択必須シートや一時退避中の選択ドラフトを誤って消去しないことを保証します。
    func testInteractiveDismissTargetFiltersNonDismissibleRoutesAndPhases() {
        let vehicleID = VehicleID()

        for phase in allRegistrationPhases {
            XCTAssertNil(
                IOSAppShellSheetRoute.interactiveDismissTarget(
                    for: .automaticRecordingChoice,
                    registrationFlowPhase: phase
                )
            )
            XCTAssertEqual(
                IOSAppShellSheetRoute.interactiveDismissTarget(
                    for: .settings,
                    registrationFlowPhase: phase
                ),
                .settings
            )
            XCTAssertEqual(
                IOSAppShellSheetRoute.interactiveDismissTarget(
                    for: .pidSettings(vehicleID),
                    registrationFlowPhase: phase
                ),
                .pidSettings
            )
        }

        XCTAssertEqual(
            IOSAppShellSheetRoute.interactiveDismissTarget(
                for: .vehicleUnknownAssignment,
                registrationFlowPhase: .idle
            ),
            .vehicleUnknownAssignment
        )
        XCTAssertNil(
            IOSAppShellSheetRoute.interactiveDismissTarget(
                for: .vehicleUnknownAssignment,
                registrationFlowPhase: .suspendingSheetForRegistration
            )
        )
        XCTAssertNil(
            IOSAppShellSheetRoute.interactiveDismissTarget(
                for: .vehicleUnknownAssignment,
                registrationFlowPhase: .awaitingRegistrationCompletion
            )
        )
    }

    /// `.settings` の対話的閉鎖はアカウント削除が `.idle` のときのみ許可され、他ルートは削除中も既存規則どおりです。
    ///
    /// 責務: スワイプ閉じ抑止が `.settings` のみに適用され、`.vehicleUnknownAssignment`・`.pidSettings` 等を誤って遮断しないことを保証します。
    func testInteractiveDismissTargetBlocksSettingsOnlyDuringAccountDeletion() {
        let vehicleID = VehicleID()
        XCTAssertEqual(
            IOSAppShellSheetRoute.interactiveDismissTarget(
                for: .settings, registrationFlowPhase: .idle, accountDeletionPhase: .idle
            ),
            .settings
        )

        for phase in nonIdleDeletionPhases {
            XCTAssertNil(IOSAppShellSheetRoute.interactiveDismissTarget(
                for: .settings, registrationFlowPhase: .idle, accountDeletionPhase: phase
            ), "\(phase) 中は .settings の対話的閉鎖を拒否する必要があります")
            XCTAssertNil(IOSAppShellSheetRoute.interactiveDismissTarget(
                for: .automaticRecordingChoice, registrationFlowPhase: .idle, accountDeletionPhase: phase
            ))
            XCTAssertEqual(IOSAppShellSheetRoute.interactiveDismissTarget(
                for: .vehicleUnknownAssignment, registrationFlowPhase: .idle, accountDeletionPhase: phase
            ), .vehicleUnknownAssignment)
            XCTAssertEqual(IOSAppShellSheetRoute.interactiveDismissTarget(
                for: .pidSettings(vehicleID), registrationFlowPhase: .idle, accountDeletionPhase: phase
            ), .pidSettings)
        }
    }

    // MARK: - shouldHandleAssignmentSheetDismiss

    /// `onDismiss` の車両登録退避遷移は `.vehicleUnknownAssignment` かつ `.suspendingSheetForRegistration` 時のみ発火します。
    ///
    /// 責務: 他シート閉鎖時や通常閉鎖・完了待機フェーズでの誤った新規車両登録モーダル起動を防止します。
    func testShouldHandleAssignmentSheetDismissOnlyForSuspendingAssignmentRoute() {
        let nonAssignmentRoutes: [IOSAppShellSheetRoute?] = [
            nil,
            .automaticRecordingChoice,
            .settings,
            .pidSettings(VehicleID())
        ]

        XCTAssertTrue(
            IOSAppShellSheetRoute.shouldHandleAssignmentSheetDismiss(
                dismissedRoute: .vehicleUnknownAssignment,
                registrationFlowPhase: .suspendingSheetForRegistration
            )
        )
        XCTAssertFalse(
            IOSAppShellSheetRoute.shouldHandleAssignmentSheetDismiss(
                dismissedRoute: .vehicleUnknownAssignment,
                registrationFlowPhase: .idle
            )
        )
        XCTAssertFalse(
            IOSAppShellSheetRoute.shouldHandleAssignmentSheetDismiss(
                dismissedRoute: .vehicleUnknownAssignment,
                registrationFlowPhase: .awaitingRegistrationCompletion
            )
        )

        for route in nonAssignmentRoutes {
            for phase in allRegistrationPhases {
                XCTAssertFalse(
                    IOSAppShellSheetRoute.shouldHandleAssignmentSheetDismiss(
                        dismissedRoute: route,
                        registrationFlowPhase: phase
                    ),
                    "非紐付けルート \(String(describing: route)) / \(phase) では登録退避を発火してはいけません"
                )
            }
        }
    }
}
#endif
