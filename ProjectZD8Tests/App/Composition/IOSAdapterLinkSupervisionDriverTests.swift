#if os(iOS)
import Observation
import os
import XCTest
@testable import ProjectZD8

/// `IOSAdapterLinkSupervisionDriver` の `@Observable` 通知発火・同一状態抑止・認証再帰観測・ライフサイクル転送を検証します。
@MainActor
final class IOSAdapterLinkSupervisionDriverTests: XCTestCase {
    private var supervisionHarnesses: [AdapterLinkSupervisionHarness] = []

    override func tearDown() async throws {
        supervisionHarnesses.forEach { $0.finishAllPending() }
        supervisionHarnesses.removeAll()
        try await super.tearDown()
    }

    /// 初期化時の同期・既存チェイン維持に加え、`@Observable` の通知が状態変化時のみ発火し同一状態では抑止されることを検証します。
    ///
    /// 責務: `withObservationTracking` で同一状態再通知時に `onChange` が発火せず、異状態遷移時に発火することを確かめます。
    func testInitSyncsAndObservationTrackingFiresOnlyWhenStateChanges() async throws {
        let supervisionHarness = makeSupervisionHarness()
        supervisionHarness.startSignedIn()
        try await supervisionHarness.makeLinkReady()

        let expectedInitial = supervisionHarness.useCase.state
        guard case .initializing = expectedInitial else {
            return XCTFail("期待状態 .initializing と異なる: \(expectedInitial)")
        }

        let driver = IOSAdapterLinkSupervisionDriver(
            supervision: supervisionHarness.useCase,
            authentication: makeAuthentication(
                state: AuthenticationState(phase: .signedIn, session: AppleAccountSession(userIdentifier: "u1"))
            )
        )
        XCTAssertEqual(driver.currentState, expectedInitial)

        let changeCount = OSAllocatedUnfairLock(initialState: 0)
        withObservationTracking {
            _ = driver.currentState
        } onChange: {
            changeCount.withLock { $0 += 1 }
        }

        let observedBeforeSameEmission = supervisionHarness.observedStates.count
        supervisionHarness.useCase.stateDidChange?(driver.currentState)
        XCTAssertEqual(supervisionHarness.observedStates.count, observedBeforeSameEmission + 1)
        XCTAssertEqual(changeCount.withLock { $0 }, 0)

        try await supervisionHarness.finishInitialization()

        guard case .confirmingVehicle = driver.currentState else {
            return XCTFail("driver.currentState が .confirmingVehicle に更新されない: \(driver.currentState)")
        }
        XCTAssertEqual(changeCount.withLock { $0 }, 1)
        XCTAssertEqual(supervisionHarness.observedStates.last, driver.currentState)
    }

    /// 既定アダプター設定の削除で `.standby` へ戻る際にも `@Observable` の変更通知が発火することを検証します。
    ///
    /// 責務: 非待機状態から `.standby` へのリセット時に `withObservationTracking` の `onChange` が発火することを確かめます。
    func testObservationTrackingFiresOnStandbyReset() async throws {
        let supervisionHarness = makeSupervisionHarness()
        let driver = IOSAdapterLinkSupervisionDriver(
            supervision: supervisionHarness.useCase,
            authentication: makeAuthentication(state: AuthenticationState(phase: .signedOut))
        )

        supervisionHarness.startSignedIn()
        try await supervisionHarness.makeLinkReady()

        let changeCount = OSAllocatedUnfairLock(initialState: 0)
        withObservationTracking {
            _ = driver.currentState
        } onChange: {
            changeCount.withLock { $0 += 1 }
        }

        supervisionHarness.preferenceStore.preference = nil
        driver.defaultAdapterPreferenceDidChange()

        XCTAssertEqual(changeCount.withLock { $0 }, 1)
        XCTAssertEqual(driver.currentState, .standby)
        XCTAssertEqual(supervisionHarness.observedStates.last, .standby)
    }

    /// `launch()` 後の再帰的認証観測がサインアウト時の設定再読込（`reloadsDefaultAdapterPreference`）まで駆動することを検証します。
    ///
    /// 責務: `.checkingSession → .signedIn → .signedOut → .signedIn` の複数回遷移で `observeAuthenticationState()` の再帰登録と設定再読込を確かめます。
    func testLaunchAndRecursiveAuthObservationHandlesSignOutReloadAndReSignIn() async throws {
        let supervisionHarness = makeSupervisionHarness()
        let auth = makeAuthentication(
            state: AuthenticationState(phase: .checkingSession),
            storedUserIdentifier: "u1",
            credentialState: .authorized
        )
        let driver = IOSAdapterLinkSupervisionDriver(
            supervision: supervisionHarness.useCase,
            authentication: auth
        )

        driver.launch()
        try await supervisionHarness.wait("初回サインインと監視開始") {
            auth.state.phase == .signedIn && supervisionHarness.link.startedPreferences.count == 1
        }

        supervisionHarness.link.emit(.connecting)
        supervisionHarness.link.emit(.ready)
        try await supervisionHarness.wait("初期化の開始") {
            if case .initializing = driver.currentState { return true }
            return false
        }

        // サインアウト前に保存済み設定を消し、サインアウト時の reloadsDefaultAdapterPreference 経由でのみ監視側へ再読込させる
        supervisionHarness.preferenceStore.preference = nil
        auth.send(.accountDeletionRequested)
        auth.send(.accountDeletionWarningConfirmed)
        auth.send(.accountDeletionConfirmed)
        try await supervisionHarness.wait("サインアウト遷移と待機復帰") {
            auth.state.phase == .signedOut && driver.currentState == .standby
        }

        // 再サインイン時に設定が nil に再読込済みであればリンクは再起動しない（再帰観測と reload 分岐の双方を検証）
        auth.send(.loginTapped)
        auth.send(.disclaimerAccepted)
        try await supervisionHarness.wait("再サインイン完了") {
            auth.state.phase == .signedIn
        }
        XCTAssertEqual(supervisionHarness.link.startedPreferences.count, 1)
    }

    /// `appDidEnterBackground()` と `appDidBecomeActive()` の転送が車両確認の窓切れ間隔（5秒延長 vs 窓更新）を実際に切り替えることを検証します。
    ///
    /// 責務: 背面移行で窓切れ後の待機が5秒延長確認へ切り替わり、前面復帰で確認窓が更新される実効動作を確かめます。
    func testLifecycleForwardingDrivesBackgroundPauseAndForegroundResume() async throws {
        let supervisionHarness = makeSupervisionHarness()
        let driver = IOSAdapterLinkSupervisionDriver(
            supervision: supervisionHarness.useCase,
            authentication: makeAuthentication(state: AuthenticationState(phase: .signedOut))
        )

        driver.appDidBecomeActive()
        supervisionHarness.startSignedIn()
        try await supervisionHarness.makeLinkReady()

        // 確認窓(600秒)を超過させた時点で確認1回目を開始し、背面移行時の 5秒延長待機 を観測する
        supervisionHarness.clock.now = AdapterLinkSupervisionFixtures.date(601)
        try await supervisionHarness.finishInitialization()

        driver.appDidEnterBackground()
        try await supervisionHarness.answerNoResponseAndWaitForSleep()
        XCTAssertEqual(supervisionHarness.clock.requestedDurations.last, .seconds(5))

        // 待機完了後に前面復帰すると確認窓が再延長され、次の無応答では 1秒間隔 に戻る
        let confirmationsBeforeWake = supervisionHarness.vehicleResponse.timeouts.count
        supervisionHarness.clock.now = AdapterLinkSupervisionFixtures.date(606)
        XCTAssertTrue(supervisionHarness.clock.finishOldestSleep(advancingBy: 0))
        try await supervisionHarness.wait("延長待機明けの再確認") {
            supervisionHarness.vehicleResponse.timeouts.count == confirmationsBeforeWake + 1
        }

        driver.appDidBecomeActive()
        guard case let .confirmingVehicle(renewedConfirmation) = driver.currentState else {
            return XCTFail("期待状態 .confirmingVehicle と異なる: \(driver.currentState)")
        }
        XCTAssertEqual(renewedConfirmation.windowEndsAt, AdapterLinkSupervisionFixtures.date(1_206))

        try await supervisionHarness.answerNoResponseAndWaitForSleep()
        XCTAssertEqual(supervisionHarness.clock.requestedDurations.last, .seconds(1))
    }

    /// テスト用監視ハーネスを生成して自動クリーンアップ対象へ登録します。
    ///
    /// 責務: `tearDown` 時に未完了継続を終了できるハーネスを返します。
    private func makeSupervisionHarness() -> AdapterLinkSupervisionHarness {
        let harness = AdapterLinkSupervisionHarness()
        supervisionHarnesses.append(harness)
        return harness
    }

    /// テスト用の認証セッションモデルを生成します。
    ///
    /// 責務: 本番ストレージに触れず指定初期状態の `AuthenticationSessionModel` を組み立てます。
    private func makeAuthentication(
        state: AuthenticationState,
        storedUserIdentifier: String? = nil,
        credentialState: AppleAccountCredentialState = .notFound
    ) -> AuthenticationSessionModel {
        let authorization = AuthenticationModelAuthorizationPortFake()
        authorization.credentialState = credentialState
        let store = AuthenticationModelSessionStorePortFake()
        store.identifier = storedUserIdentifier
        let dataEraser = AuthenticationModelAccountDataEraserFake()
        let revocation = AuthenticationModelSessionRevocationPortFake()
        return AuthenticationSessionModel(
            state: state,
            restoreSession: RestoreAuthenticationSessionUseCase(authorizationPort: authorization, sessionStore: store),
            signInWithApple: SignInWithAppleUseCase(authorizationPort: authorization, sessionStore: store),
            deleteAccount: DeleteAccountUseCase(
                sessionRevocation: revocation,
                cloudErasers: AccountCloudDataErasers(
                    sessionTransfers: ConnectionSessionTransferRepositoryFake(),
                    vehicleDataEraser: AuthenticationModelVehicleDataEraserFake(),
                    maintenanceDataEraser: AuthenticationModelMaintenanceDataEraserFake()
                ),
                dataEraser: dataEraser,
                sessionStore: store
            ),
            remoteAccountLogout: RemoteAccountLogoutUseCase(dataEraser: dataEraser, sessionStore: store),
            sessionRevocation: revocation
        )
    }

    /// `currentLinkState` が常駐リンク状態の変化時のみ `@Observable` 通知を発火し、同値再通知を抑止することを検証します。
    ///
    /// 責務: `linkStateDidChange` チェイン維持と `withObservationTracking` 連動を確認します。
    func testCurrentLinkStateTracksAndNotifiesChangesOnlyWhenDistinct() {
        let supervisionHarness = makeSupervisionHarness()
        var chainedLinkStates: [AdapterLinkState] = []
        supervisionHarness.useCase.linkStateDidChange = { chainedLinkStates.append($0) }

        let driver = IOSAdapterLinkSupervisionDriver(
            supervision: supervisionHarness.useCase,
            authentication: makeAuthentication(state: AuthenticationState(phase: .signedOut))
        )
        XCTAssertEqual(driver.currentLinkState, .idle)

        let linkChangeCount = OSAllocatedUnfairLock(initialState: 0)
        withObservationTracking {
            _ = driver.currentLinkState
        } onChange: {
            linkChangeCount.withLock { $0 += 1 }
        }

        supervisionHarness.useCase.linkStateDidChange?(.idle)
        XCTAssertEqual(chainedLinkStates, [.idle])
        XCTAssertEqual(linkChangeCount.withLock { $0 }, 0)

        supervisionHarness.startSignedIn()
        supervisionHarness.link.emit(.awaitingPeripheral)

        XCTAssertEqual(driver.currentLinkState, .awaitingPeripheral)
        XCTAssertEqual(linkChangeCount.withLock { $0 }, 1)
        XCTAssertEqual(chainedLinkStates.last, .awaitingPeripheral)
    }
}
#endif
