#if os(iOS)
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `IOSAppShellSheetTransitionState` の 2 段階閉鎖同期・競合抑止・アカウント削除保持・非デッドロックを検証します。
final class IOSAppShellSheetDismissTransitionTests: XCTestCase {
    /// アカウント削除が進行中の各段階です。
    private let nonIdleDeletionPhases: [AccountDeletionPhase] = [
        .warning,
        .reviewing,
        .deleting,
        .failed
    ]

    /// `.manual` 経路（`.settings → .automaticRecordingChoice` 直接変化）で `nil` と `onDismiss` 完了を経て次シートを提示します。
    ///
    /// 責務: マウント済み `.settings` を強制置換せず、`beginDismiss()` と `completeDismiss()` の完了後に `.automaticRecordingChoice` を出すことを保証します。
    func testManualPathTransitionsThroughNilBeforePresentingAutomaticRecordingChoice() {
        var state = IOSAppShellSheetTransitionState()

        state.sync(with: .settings)
        XCTAssertEqual(state.presentedRoute, .settings)
        XCTAssertEqual(state.lastPresentedSheetRoute, .settings)

        state.markSheetMounted(.settings)
        XCTAssertEqual(state.mountedRoute, .settings)

        state.sync(with: .automaticRecordingChoice)
        XCTAssertNil(state.presentedRoute)
        XCTAssertEqual(state.dismissingRoute, .settings)
        XCTAssertEqual(state.lastPresentedSheetRoute, .settings)

        let dismissed = state.beginDismiss()
        XCTAssertEqual(dismissed, .settings)
        XCTAssertNil(state.mountedRoute)
        XCTAssertNil(state.dismissingRoute)
        XCTAssertTrue(state.isAwaitingDismissRelease)

        state.completeDismiss(nextResolvedRoute: .automaticRecordingChoice, accountDeletionPhase: .idle)
        XCTAssertFalse(state.isAwaitingDismissRelease)
        XCTAssertEqual(state.presentedRoute, .automaticRecordingChoice)
        XCTAssertEqual(state.lastPresentedSheetRoute, .automaticRecordingChoice)
    }

    /// `.homeAdapterSetup` 経路（`.settings → nil → .automaticRecordingChoice` の 2 段階変化）で閉鎖完了まで次シート提示を待機します。
    ///
    /// 責務: `mountedRoute == .settings` の間は `sync(with: .automaticRecordingChoice)` でも提示を抑止し、`completeDismiss` 後に提示することを保証します。
    func testHomeAdapterSetupTwoStepPathWaitsUntilSettingsDismissCompletes() {
        var state = IOSAppShellSheetTransitionState()
        state.sync(with: .settings)
        state.markSheetMounted(.settings)

        state.sync(with: nil)
        XCTAssertNil(state.presentedRoute)
        XCTAssertEqual(state.dismissingRoute, .settings)
        XCTAssertEqual(state.mountedRoute, .settings)

        state.sync(with: .automaticRecordingChoice)
        XCTAssertNil(state.presentedRoute)
        XCTAssertEqual(state.dismissingRoute, .settings)
        XCTAssertEqual(state.mountedRoute, .settings)

        let dismissed = state.beginDismiss()
        XCTAssertEqual(dismissed, .settings)
        XCTAssertTrue(state.isAwaitingDismissRelease)

        state.sync(with: .automaticRecordingChoice)
        XCTAssertNil(state.presentedRoute)
        XCTAssertTrue(state.isAwaitingDismissRelease)

        state.completeDismiss(nextResolvedRoute: .automaticRecordingChoice, accountDeletionPhase: .idle)
        XCTAssertFalse(state.isAwaitingDismissRelease)
        XCTAssertEqual(state.presentedRoute, .automaticRecordingChoice)
        XCTAssertEqual(state.lastPresentedSheetRoute, .automaticRecordingChoice)
    }

    /// F-1: アカウント削除保持中に `completeDismiss` が呼ばれても `lastPresentedSheetRoute` と `presentedRoute` を `.settings` に維持します。
    ///
    /// 責務: `!allowsSettingsDismiss` かつ `lastPresentedSheetRoute == .settings` 時は、他非 `nil` ルートや `nil` が渡されても上書きしないことを保証します。
    func testCompleteDismissPreservesSettingsForActiveAccountDeletion() {
        let competingRoutes: [IOSAppShellSheetRoute?] = [
            nil,
            .automaticRecordingChoice,
            .vehicleUnknownAssignment,
            .pidSettings(VehicleID())
        ]

        for phase in nonIdleDeletionPhases {
            for nextRoute in competingRoutes {
                var state = IOSAppShellSheetTransitionState(
                    presentedRoute: nil,
                    lastPresentedSheetRoute: .settings,
                    mountedRoute: nil,
                    dismissingRoute: nil,
                    isAwaitingDismissRelease: true
                )
                state.completeDismiss(nextResolvedRoute: nextRoute, accountDeletionPhase: phase)
                XCTAssertFalse(state.isAwaitingDismissRelease)
                XCTAssertEqual(state.lastPresentedSheetRoute, .settings, "\(phase) で設定履歴を上書きしてはいけません")
                XCTAssertEqual(state.presentedRoute, .settings, "\(phase) で設定提示を維持する必要があります")
            }
        }

        var nonSettingsState = IOSAppShellSheetTransitionState(
            presentedRoute: nil,
            lastPresentedSheetRoute: .vehicleUnknownAssignment,
            isAwaitingDismissRelease: true
        )
        nonSettingsState.completeDismiss(nextResolvedRoute: .settings, accountDeletionPhase: .deleting)
        XCTAssertEqual(nonSettingsState.lastPresentedSheetRoute, .settings)
        XCTAssertEqual(nonSettingsState.presentedRoute, .settings)
    }

    /// F-2①: 3 重成立時の `.vehicleUnknownAssignment → .settings` 直接置換でも `beginDismiss()` が `.vehicleUnknownAssignment` を返します。
    ///
    /// 責務: 車両登録退避時に `dismissingRoute` と `lastPresentedSheetRoute` が `.settings` で早期上書きされず退避判定が成立することを保証します。
    func testTripleOverlapDirectReplacementFromVehicleUnknownAssignmentPreservesDismissedRoute() {
        var state = IOSAppShellSheetTransitionState()
        state.sync(with: .vehicleUnknownAssignment)
        state.markSheetMounted(.vehicleUnknownAssignment)

        state.sync(with: .settings)
        XCTAssertNil(state.presentedRoute)
        XCTAssertEqual(state.dismissingRoute, .vehicleUnknownAssignment)
        XCTAssertEqual(state.lastPresentedSheetRoute, .vehicleUnknownAssignment)

        let dismissed = state.beginDismiss()
        XCTAssertEqual(dismissed, .vehicleUnknownAssignment)
        XCTAssertTrue(
            IOSAppShellSheetRoute.shouldHandleAssignmentSheetDismiss(
                dismissedRoute: dismissed,
                registrationFlowPhase: .suspendingSheetForRegistration
            )
        )

        state.completeDismiss(nextResolvedRoute: nil, accountDeletionPhase: .idle)
        XCTAssertNil(state.presentedRoute)
        XCTAssertNil(state.lastPresentedSheetRoute)

        state.sync(with: .settings)
        XCTAssertEqual(state.presentedRoute, .settings)
    }

    /// F-2② & guard: 非 `.settings` シートの閉鎖待機中に別ルート割り込みや誤った `markSheetMounted` が来ても状態を壊しません。
    ///
    /// 責務: 閉鎖待機中は `dismissingRoute`・`mountedRoute`・`lastPresentedSheetRoute` を保護し、`markSheetMounted` は `presentedRoute == route` のみ受理します。
    func testDismissingNonSettingsRouteBlocksInterruptionsAndGuardsMarkSheetMounted() {
        let vehicleID = VehicleID()
        var state = IOSAppShellSheetTransitionState()

        state.markSheetMounted(.settings)
        XCTAssertNil(state.mountedRoute)

        state.sync(with: .pidSettings(vehicleID))
        state.markSheetMounted(.settings)
        XCTAssertNil(state.mountedRoute)

        state.markSheetMounted(.pidSettings(vehicleID))
        XCTAssertEqual(state.mountedRoute, .pidSettings(vehicleID))

        state.sync(with: nil)
        XCTAssertNil(state.presentedRoute)
        XCTAssertEqual(state.dismissingRoute, .pidSettings(vehicleID))

        state.sync(with: .settings)
        state.sync(with: .automaticRecordingChoice)
        state.markSheetMounted(.settings)
        XCTAssertNil(state.presentedRoute)
        XCTAssertEqual(state.dismissingRoute, .pidSettings(vehicleID))
        XCTAssertEqual(state.mountedRoute, .pidSettings(vehicleID))
        XCTAssertEqual(state.lastPresentedSheetRoute, .pidSettings(vehicleID))

        let dismissed = state.beginDismiss()
        XCTAssertEqual(dismissed, .pidSettings(vehicleID))
        state.completeDismiss(nextResolvedRoute: .settings, accountDeletionPhase: .idle)
        XCTAssertEqual(state.presentedRoute, .settings)
        XCTAssertEqual(state.lastPresentedSheetRoute, .settings)
    }

    /// F-2③: `.settings` 閉鎖待機中に `.settings` 再要求が来ても `onDismiss` 完了まで再提示を抑止します。
    ///
    /// 責務: 閉鎖アニメ完了前の `.settings` 再突入による Presentation 競合とマウントフラグ誤解除を防ぐことを保証します。
    func testDismissingSettingsBlocksReentryUntilDismissCompletes() {
        var state = IOSAppShellSheetTransitionState()
        state.sync(with: .settings)
        state.markSheetMounted(.settings)

        state.sync(with: nil)
        XCTAssertNil(state.presentedRoute)
        XCTAssertEqual(state.dismissingRoute, .settings)
        XCTAssertEqual(state.mountedRoute, .settings)

        state.sync(with: .settings)
        XCTAssertNil(state.presentedRoute)
        XCTAssertEqual(state.dismissingRoute, .settings)
        XCTAssertEqual(state.mountedRoute, .settings)

        let dismissed = state.beginDismiss()
        XCTAssertEqual(dismissed, .settings)
        state.completeDismiss(nextResolvedRoute: .settings, accountDeletionPhase: .idle)
        XCTAssertEqual(state.presentedRoute, .settings)
        XCTAssertEqual(state.lastPresentedSheetRoute, .settings)
    }

    /// F-2④: `beginDismiss()` 後の解放待機中は `sync` を保留し、`completeDismiss` に渡る最新値で次ルートを確定します。
    ///
    /// 責務: `isAwaitingDismissRelease == true` 中に `sync` が割り込んでも保留され、最新の `accountDeletionPhase` と `nextResolvedRoute` で確定することを保証します。
    func testAwaitingDismissReleaseDefersSyncAndEvaluatesLatestDeletionPhaseOnComplete() {
        var state = IOSAppShellSheetTransitionState()
        state.sync(with: .settings)
        state.markSheetMounted(.settings)
        state.sync(with: nil)

        XCTAssertEqual(state.beginDismiss(), .settings)
        XCTAssertTrue(state.isAwaitingDismissRelease)

        state.sync(with: .automaticRecordingChoice)
        state.sync(with: nil)
        XCTAssertNil(state.presentedRoute)
        XCTAssertTrue(state.isAwaitingDismissRelease)

        state.completeDismiss(nextResolvedRoute: .settings, accountDeletionPhase: .deleting)
        XCTAssertFalse(state.isAwaitingDismissRelease)
        XCTAssertEqual(state.presentedRoute, .settings)
        XCTAssertEqual(state.lastPresentedSheetRoute, .settings)

        state.markSheetMounted(.settings)
        state.sync(with: .automaticRecordingChoice)
        XCTAssertEqual(state.beginDismiss(), .settings)
        state.completeDismiss(nextResolvedRoute: .automaticRecordingChoice, accountDeletionPhase: .idle)
        XCTAssertEqual(state.presentedRoute, .automaticRecordingChoice)
        XCTAssertEqual(state.lastPresentedSheetRoute, .automaticRecordingChoice)
    }

    /// 未マウント合体（`mountedRoute` 未設定のまま離脱）時に待機ロックが残らず次ルートを提示でき、`beginDismiss` のフォールバックも整合します。
    ///
    /// 責務: `.onAppear` 前の合体遷移で永久デッドロックしないこと、および同一ルート再同期・`beginDismiss` 優先順を保証します。
    func testUnmountedCoalescingDoesNotDeadlockAndBeginDismissFallbackMatchesPriority() {
        var state = IOSAppShellSheetTransitionState()
        state.sync(with: .settings)
        XCTAssertNil(state.mountedRoute)

        state.sync(with: nil)
        XCTAssertNil(state.presentedRoute)
        XCTAssertNil(state.dismissingRoute)

        state.sync(with: .automaticRecordingChoice)
        XCTAssertEqual(state.presentedRoute, .automaticRecordingChoice)
        XCTAssertEqual(state.lastPresentedSheetRoute, .automaticRecordingChoice)

        state.sync(with: .settings)
        XCTAssertEqual(state.presentedRoute, .settings)

        state.markSheetMounted(.settings)
        state.sync(with: .settings)
        XCTAssertEqual(state.presentedRoute, .settings)
        XCTAssertNil(state.dismissingRoute)

        let vehicleID = VehicleID()
        var mountedFallback = IOSAppShellSheetTransitionState(
            presentedRoute: .pidSettings(vehicleID),
            lastPresentedSheetRoute: .settings,
            mountedRoute: .pidSettings(vehicleID),
            dismissingRoute: nil
        )
        XCTAssertEqual(mountedFallback.beginDismiss(), .pidSettings(vehicleID))

        var lastRouteFallback = IOSAppShellSheetTransitionState(lastPresentedSheetRoute: .settings)
        XCTAssertEqual(lastRouteFallback.beginDismiss(), .settings)

        var emptyFallback = IOSAppShellSheetTransitionState()
        XCTAssertNil(emptyFallback.beginDismiss())
        XCTAssertTrue(emptyFallback.isAwaitingDismissRelease)
    }
}
#endif
