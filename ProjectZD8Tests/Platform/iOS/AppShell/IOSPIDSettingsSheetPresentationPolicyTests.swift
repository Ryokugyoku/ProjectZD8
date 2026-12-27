#if os(iOS)
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `IOSPIDSettingsSheetPresentationPolicy` の起動ガード・シート表示排他・探索連動閉鎖・型式解決を検証します。
final class IOSPIDSettingsSheetPresentationPolicyTests: XCTestCase {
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
        vin: String = "JF1ZN6A11P9000001",
        name: String = "86",
        modelCode: String? = nil
    ) -> VehicleProfile {
        VehicleProfile(
            id: id,
            vin: vin,
            name: name,
            modelCode: modelCode
        )
    }

    // MARK: - shouldOpenFromSessionDetail

    /// 登録済み車両が存在しアカウント削除や他モーダル競合がない場合は、履歴詳細からの起動を許可します。
    ///
    /// 責務: 正常系での `shouldOpenFromSessionDetail` が `true` を返すことを確認します。
    func testShouldOpenFromSessionDetailAllowsRegisteredIdleWithoutCompetingModals() {
        let target = makeVehicle(name: "BRZ")
        let other = makeVehicle(vin: "JF1ZD8A11P9000002", name: "GR86")

        XCTAssertTrue(
            IOSPIDSettingsSheetPresentationPolicy.shouldOpenFromSessionDetail(
                vehicleID: target.id,
                vehicles: [other, target],
                accountDeletionPhase: .idle
            )
        )
    }

    /// 対象車両が未登録または車両一覧が空の場合は、履歴詳細からの起動を抑止します。
    ///
    /// 責務: 存在しない車両 ID および空一覧に対して `false` を返す境界値を確認します。
    func testShouldOpenFromSessionDetailRejectsMissingVehicle() {
        let other = makeVehicle()
        let missingID = VehicleID()

        XCTAssertFalse(
            IOSPIDSettingsSheetPresentationPolicy.shouldOpenFromSessionDetail(
                vehicleID: missingID,
                vehicles: [other],
                accountDeletionPhase: .idle
            )
        )
        XCTAssertFalse(
            IOSPIDSettingsSheetPresentationPolicy.shouldOpenFromSessionDetail(
                vehicleID: missingID,
                vehicles: [],
                accountDeletionPhase: .idle
            )
        )
    }

    /// アカウント削除の進行段階が `.idle` 以外のときは、履歴詳細からの起動を抑止します。
    ///
    /// 責務: すべての非 `.idle` アカウント削除段階で `shouldOpenFromSessionDetail` が `false` になることを確認します。
    func testShouldOpenFromSessionDetailRejectsDuringAccountDeletion() {
        let vehicle = makeVehicle()

        for phase in nonIdleDeletionPhases {
            XCTAssertFalse(
                IOSPIDSettingsSheetPresentationPolicy.shouldOpenFromSessionDetail(
                    vehicleID: vehicle.id,
                    vehicles: [vehicle],
                    accountDeletionPhase: phase
                ),
                "phase \(phase) では起動を抑止すべきです"
            )
        }
    }

    /// 設定・車両編集・車両不明紐付け・自動記録選択のいずれかが表示中のときは起動を抑止します。
    ///
    /// 責務: 4 種類の競合モーダルフラグを個別に検証し、1 つでも `true` なら起動不可となることを確認します。
    func testShouldOpenFromSessionDetailRejectsWhenAnyCompetingModalIsPresented() {
        let vehicle = makeVehicle()
        let competingStates: [(Bool, Bool, Bool, Bool, String)] = [
            (true, false, false, false, "settings"),
            (false, true, false, false, "vehicleEditor"),
            (false, false, true, false, "vehicleUnknownAssignment"),
            (false, false, false, true, "automaticRecordingChoice")
        ]

        for (settings, editor, unknown, autoChoice, label) in competingStates {
            XCTAssertFalse(
                IOSPIDSettingsSheetPresentationPolicy.shouldOpenFromSessionDetail(
                    vehicleID: vehicle.id,
                    vehicles: [vehicle],
                    accountDeletionPhase: .idle,
                    isSettingsPresented: settings,
                    isVehicleEditorPresented: editor,
                    isVehicleUnknownAssignmentPresented: unknown,
                    isAutomaticRecordingChoicePresented: autoChoice
                ),
                "\(label) 表示中は起動を抑止すべきです"
            )
        }
    }

    // MARK: - isSheetPresented

    /// `pidSettingsVehicleID` が指定され対象車両が存在し競合がない場合だけシートを表示します。
    ///
    /// 責務: `isSheetPresented` の正常系および `pidSettingsVehicleID == nil`・車両不在（空配列/他車両のみ）境界を確認します。
    func testIsSheetPresentedReflectsTargetVehicleIDAndPresence() {
        let vehicle = makeVehicle()
        let missingID = VehicleID()

        XCTAssertTrue(
            IOSPIDSettingsSheetPresentationPolicy.isSheetPresented(
                pidSettingsVehicleID: vehicle.id,
                vehicles: [vehicle],
                accountDeletionPhase: .idle
            )
        )
        XCTAssertFalse(
            IOSPIDSettingsSheetPresentationPolicy.isSheetPresented(
                pidSettingsVehicleID: nil,
                vehicles: [vehicle],
                accountDeletionPhase: .idle
            )
        )
        XCTAssertFalse(
            IOSPIDSettingsSheetPresentationPolicy.isSheetPresented(
                pidSettingsVehicleID: missingID,
                vehicles: [vehicle],
                accountDeletionPhase: .idle
            )
        )
        XCTAssertFalse(
            IOSPIDSettingsSheetPresentationPolicy.isSheetPresented(
                pidSettingsVehicleID: vehicle.id,
                vehicles: [],
                accountDeletionPhase: .idle
            )
        )
    }

    /// アカウント削除中または他モーダル表示中は `pidSettingsVehicleID` が残っていてもシートを非表示にします。
    ///
    /// 責務: `isSheetPresented` が削除ガードおよび 4 種の他モーダル排他をすべて適用することを確認します。
    func testIsSheetPresentedRejectsDeletionAndCompetingModals() {
        let vehicle = makeVehicle()

        for phase in nonIdleDeletionPhases {
            XCTAssertFalse(
                IOSPIDSettingsSheetPresentationPolicy.isSheetPresented(
                    pidSettingsVehicleID: vehicle.id,
                    vehicles: [vehicle],
                    accountDeletionPhase: phase
                )
            )
        }

        let competingFlags: [(Bool, Bool, Bool, Bool)] = [
            (true, false, false, false),
            (false, true, false, false),
            (false, false, true, false),
            (false, false, false, true)
        ]
        for (settings, editor, unknown, autoChoice) in competingFlags {
            XCTAssertFalse(
                IOSPIDSettingsSheetPresentationPolicy.isSheetPresented(
                    pidSettingsVehicleID: vehicle.id,
                    vehicles: [vehicle],
                    accountDeletionPhase: .idle,
                    isSettingsPresented: settings,
                    isVehicleEditorPresented: editor,
                    isVehicleUnknownAssignmentPresented: unknown,
                    isAutomaticRecordingChoicePresented: autoChoice
                )
            )
        }
    }

    // MARK: - shouldDismissPIDExplorer

    /// 親設定シート対象が `nil` になるかアカウント削除が始まった場合のみ独自 PID 探索シートを閉じます。
    ///
    /// 責務: 車両削除等による親消滅とアカウント削除の双方で探索シートの残留を防ぐ判定を確認します。
    func testShouldDismissPIDExplorerOnMissingTargetOrAccountDeletion() {
        let vehicleID = VehicleID()

        XCTAssertFalse(
            IOSPIDSettingsSheetPresentationPolicy.shouldDismissPIDExplorer(
                pidSettingsVehicleID: vehicleID,
                accountDeletionPhase: .idle
            )
        )
        XCTAssertTrue(
            IOSPIDSettingsSheetPresentationPolicy.shouldDismissPIDExplorer(
                pidSettingsVehicleID: nil,
                accountDeletionPhase: .idle
            )
        )

        for phase in nonIdleDeletionPhases {
            XCTAssertTrue(
                IOSPIDSettingsSheetPresentationPolicy.shouldDismissPIDExplorer(
                    pidSettingsVehicleID: vehicleID,
                    accountDeletionPhase: phase
                )
            )
            XCTAssertTrue(
                IOSPIDSettingsSheetPresentationPolicy.shouldDismissPIDExplorer(
                    pidSettingsVehicleID: nil,
                    accountDeletionPhase: phase
                )
            )
        }
    }

    // MARK: - explorerVehicleContext

    /// プロフィールの型式コードまたは ZD8 判定を優先し、未解決時のみ特別 PID 辞書へフォールバックします。
    ///
    /// 責務: `explorerVehicleContext` の優先順位・正規化・フォールバック・`nil` 境界を網羅します。
    func testExplorerVehicleContextResolutionPriorityAndFallbacks() {
        let explicitVehicle = makeVehicle(vin: "JF1ZN6A11P9000001", modelCode: " zn8 ")
        let zd8ByVINVehicle = makeVehicle(vin: "jf1zd8a11p9000002", modelCode: nil)
        let fallbackOnlyVehicle = makeVehicle(vin: "JF1ZN6A11P9000003", modelCode: " ")
        let unlistedID = VehicleID()
        let vehicles = [explicitVehicle, zd8ByVINVehicle, fallbackOnlyVehicle]
        let specialMap: [VehicleID: String] = [
            explicitVehicle.id: "LEGACY",
            zd8ByVINVehicle.id: "ALT",
            fallbackOnlyVehicle.id: "CUSTOM-86",
            unlistedID: "ORPHAN-CODE"
        ]

        XCTAssertEqual(
            IOSPIDSettingsSheetPresentationPolicy.explorerVehicleContext(
                pidSettingsVehicleID: explicitVehicle.id,
                vehicles: vehicles,
                specialPIDModelCodeByVehicleID: specialMap
            ),
            .init(vehicleID: explicitVehicle.id, modelCode: "ZN8")
        )
        XCTAssertEqual(
            IOSPIDSettingsSheetPresentationPolicy.explorerVehicleContext(
                pidSettingsVehicleID: zd8ByVINVehicle.id,
                vehicles: vehicles,
                specialPIDModelCodeByVehicleID: specialMap
            ),
            .init(vehicleID: zd8ByVINVehicle.id, modelCode: "ZD8")
        )
        XCTAssertEqual(
            IOSPIDSettingsSheetPresentationPolicy.explorerVehicleContext(
                pidSettingsVehicleID: fallbackOnlyVehicle.id,
                vehicles: vehicles,
                specialPIDModelCodeByVehicleID: specialMap
            ),
            .init(vehicleID: fallbackOnlyVehicle.id, modelCode: "CUSTOM-86")
        )
        XCTAssertEqual(
            IOSPIDSettingsSheetPresentationPolicy.explorerVehicleContext(
                pidSettingsVehicleID: unlistedID,
                vehicles: vehicles,
                specialPIDModelCodeByVehicleID: specialMap
            ),
            .init(vehicleID: unlistedID, modelCode: "ORPHAN-CODE")
        )
        XCTAssertEqual(
            IOSPIDSettingsSheetPresentationPolicy.explorerVehicleContext(
                pidSettingsVehicleID: fallbackOnlyVehicle.id,
                vehicles: vehicles,
                specialPIDModelCodeByVehicleID: [:]
            ),
            .init(vehicleID: fallbackOnlyVehicle.id, modelCode: nil)
        )
        XCTAssertEqual(
            IOSPIDSettingsSheetPresentationPolicy.explorerVehicleContext(
                pidSettingsVehicleID: nil,
                vehicles: vehicles,
                specialPIDModelCodeByVehicleID: specialMap
            ),
            .init(vehicleID: nil, modelCode: nil)
        )
    }
}
#endif
