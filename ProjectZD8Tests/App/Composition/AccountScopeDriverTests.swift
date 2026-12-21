import XCTest
import ZD8Domain
@testable import ProjectZD8

/// `AccountScopeDriver` の認証段階監視・停止→消去順序・重複抑止・前面復帰再同期を検証します。
@MainActor
final class AccountScopeDriverTests: XCTestCase {
    /// 起動時のセッション確認からサインイン完了後にアカウントが有効化され、2回目以降の `launch()` は無視されることを検証します。
    ///
    /// 責務: `launch()` が `.appeared` を1回だけ送り、復元完了時に `activateAccount` を1回実行することを確認します。
    func testLaunchSendsAppearedOnceAndActivatesAccountAfterSessionRestoration() async {
        let harness = makeHarness(state: AuthenticationState(phase: .checkingSession))
        harness.store.identifier = "user-1"
        harness.authorization.credentialState = .authorized

        harness.driver.launch()
        await waitUntil { harness.events == ["activate:user-1"] }

        XCTAssertEqual(harness.authorization.credentialStateRequestCount, 1)
        XCTAssertEqual(harness.events, ["activate:user-1"])

        harness.driver.launch()
        await settle()
        XCTAssertEqual(harness.authorization.credentialStateRequestCount, 1)
        XCTAssertEqual(harness.events, ["activate:user-1"])
    }

    /// 起動時点で既にサインイン済みなら、画面表示を待たずに即時アカウントを有効化し停止処理は呼ばないことを検証します。
    ///
    /// 責務: `launch()` 時の初期 `.signedIn` 状態が `endLiveTelemetry` なしで即座に `activateAccount` へ到達することを確認します。
    func testLaunchWhenAlreadySignedInImmediatelyActivatesWithoutEndingTelemetry() {
        let harness = makeHarness(
            state: AuthenticationState(
                phase: .signedIn,
                session: AppleAccountSession(userIdentifier: "boot-user")
            )
        )

        harness.driver.launch()

        XCTAssertEqual(harness.events, ["activate:boot-user"])
    }

    /// 起動時初期が `.signedOut` なら不要リセットせず、`.checkingSession -> .signedOut` 遷移時はローカルリセットを実行することを検証します。
    ///
    /// 責務: `previousPhase == nil` の境界と未サインイン確定遷移の差異を確認します。
    func testLaunchWhenAlreadySignedOutVsTransitionFromCheckingSession() async {
        let signedOutHarness = makeHarness(state: AuthenticationState(phase: .signedOut))
        signedOutHarness.driver.launch()
        await settle()
        XCTAssertEqual(signedOutHarness.events, [])

        let checkingHarness = makeHarness(state: AuthenticationState(phase: .checkingSession))
        checkingHarness.store.identifier = nil
        checkingHarness.driver.launch()
        await waitUntil { checkingHarness.authentication.state.phase == .signedOut }
        await waitUntil { checkingHarness.events.contains("resetLocal") }

        XCTAssertEqual(checkingHarness.events, ["end:accountSignedOut", "resetLocal"])
    }

    /// `.revokingSession -> .signedOut` 遷移で「停止 → スコープ解除 → ローカル初期化」が漏れなく順序どおり実行されることを検証します。
    ///
    /// 責務: `activeUserIdentifier` が `.revokingSession` で `nil` になった後の `.signedOut` で `resetLocalStateOnSignOut` が漏れないことを確認します。
    func testRevokingSessionThenSignedOutEnforcesOrderAndResetsLocalState() async {
        let harness = makeHarness(
            state: AuthenticationState(
                phase: .signedIn,
                session: AppleAccountSession(userIdentifier: "rev-user")
            )
        )
        harness.store.identifier = "rev-user"
        harness.driver.launch()
        harness.events.removeAll()

        harness.revocation.deliverRevocation()
        await waitUntil { harness.authentication.state.phase == .signedOut }
        await waitUntil { harness.events.contains("resetLocal") }

        XCTAssertEqual(
            harness.events,
            ["end:accountSignedOut", "detach", "end:accountSignedOut", "resetLocal"]
        )
    }

    /// `.signedIn` から直接 `.signedOut` へ遷移した場合の「停止 → 解除 → ローカル初期化」順序と重複リセット抑止を検証します。
    ///
    /// 責務: 直接サインアウト時の厳密順序と、`lastPhase` 追跡による連続 `.signedOut` での重複初期化防止を確認します。
    func testDirectSignedOutEnforcesEndThenDetachThenResetAndSuppressesRepeatReset() async {
        let harness = makeHarness(
            state: AuthenticationState(
                phase: .signedIn,
                session: AppleAccountSession(userIdentifier: "direct-user")
            )
        )
        harness.driver.launch()
        harness.events.removeAll()

        harness.authentication.state.session = nil
        harness.authentication.state.phase = .signedOut
        await waitUntil { harness.events.count == 3 }

        XCTAssertEqual(harness.events, ["end:accountSignedOut", "detach", "resetLocal"])

        harness.authentication.state.failure = .sessionCheckFailed
        harness.authentication.state.phase = .signedOut
        await settle()
        XCTAssertEqual(harness.events, ["end:accountSignedOut", "detach", "resetLocal"])
    }

    /// アカウント削除失敗で `.deletingAccount -> .signedIn` へ戻った際にスコープが再有効化され、再試行成功で完全にリセットされることを検証します。
    ///
    /// 責務: 削除失敗復帰時の再有効化と再削除完了までの `activeUserIdentifier` / `lastPhase` 整合性を確認します。
    func testDeletionFailureReactivatesScopeAndRetrySuccessResetsLocalState() async {
        let harness = makeHarness(
            state: AuthenticationState(
                phase: .signedIn,
                session: AppleAccountSession(userIdentifier: "del-user")
            )
        )
        harness.store.identifier = "del-user"
        harness.store.removeError = AuthenticationSessionStoreError.unavailable
        harness.driver.launch()
        harness.events.removeAll()

        harness.authentication.send(.accountDeletionRequested)
        harness.authentication.send(.accountDeletionWarningConfirmed)
        harness.authentication.send(.accountDeletionConfirmed)
        await waitUntil { harness.authentication.state.accountDeletionPhase == .failed }
        await waitUntil { harness.events.contains("activate:del-user") }

        XCTAssertEqual(harness.events, ["end:accountSignedOut", "detach", "activate:del-user"])

        harness.events.removeAll()
        harness.store.removeError = nil
        harness.authentication.send(.accountDeletionConfirmed)
        await waitUntil { harness.authentication.state.phase == .signedOut }
        await waitUntil { harness.events.contains("resetLocal") }

        XCTAssertEqual(
            harness.events,
            ["end:accountSignedOut", "detach", "end:accountSignedOut", "resetLocal"]
        )
    }

    /// 同一識別子の重複抑止、空識別子・nilガード、別識別子への切替、確認中/サインイン中の非干渉を検証します。
    ///
    /// 責務: `activateIfNeeded` と `applyPhaseTransition` の境界条件が過剰・欠落なく動作することを確認します。
    func testDuplicateSignedInEmptyIdentifierAndAccountSwitchBoundaries() async {
        let harness = makeHarness(
            state: AuthenticationState(
                phase: .signedIn,
                session: AppleAccountSession(userIdentifier: "u1")
            )
        )
        harness.driver.launch()
        XCTAssertEqual(harness.events, ["activate:u1"])
        harness.events.removeAll()

        harness.authentication.state.session = AppleAccountSession(userIdentifier: "u1")
        await settle()
        XCTAssertEqual(harness.events, [])

        harness.authentication.state.session = AppleAccountSession(userIdentifier: "u2")
        await waitUntil { harness.events == ["activate:u2"] }
        harness.events.removeAll()

        harness.authentication.state.session = AppleAccountSession(userIdentifier: "")
        await settle()
        harness.authentication.state.session = nil
        await settle()
        harness.authentication.state.phase = .checkingSession
        await settle()
        harness.authentication.state.phase = .signingIn
        await settle()

        XCTAssertEqual(harness.events, [])
    }

    /// `appDidBecomeActive()` が `.signedIn` 状態の時だけ再同期を実行し、他の全段階ではスキップすることを検証します。
    ///
    /// 責務: サインアウト・削除中・失効中・確認中・サインイン中の前面復帰境界で再同期が誤発火しないことを確認します。
    func testAppDidBecomeActiveRefreshesOnlyWhenSignedIn() {
        let nonSignedInPhases: [AuthenticationPhase] = [
            .checkingSession,
            .signingIn,
            .deletingAccount,
            .revokingSession,
            .signedOut
        ]

        for phase in nonSignedInPhases {
            let harness = makeHarness(state: AuthenticationState(phase: phase))
            harness.driver.appDidBecomeActive()
            XCTAssertEqual(harness.events, [], "非サインイン段階 \(phase) で再同期が実行されました")
        }

        let signedInHarness = makeHarness(
            state: AuthenticationState(
                phase: .signedIn,
                session: AppleAccountSession(userIdentifier: "active-user")
            )
        )
        signedInHarness.driver.appDidBecomeActive()
        XCTAssertEqual(signedInHarness.events, ["refresh"])
    }

    /// ドライバー解放後に認証状態が変化してもクラッシュせず安全に無視されることを検証します。
    ///
    /// 責務: `withObservationTracking` の `[weak self]` 捕捉がメモリリークや解放後アクセスを起こさないことを確認します。
    func testDriverDeallocationSafelyIgnoresSubsequentAuthChanges() async {
        let harness = makeHarness(state: AuthenticationState(phase: .signedOut))
        var optionalDriver: AccountScopeDriver? = harness.driver
        harness.driver = nil
        optionalDriver?.launch()
        weak var weakDriver = optionalDriver

        optionalDriver = nil
        harness.authentication.state.phase = .signedIn
        await settle()

        XCTAssertNil(weakDriver)
        XCTAssertEqual(harness.events, [])
    }

    /// テスト用の `AccountScopeDriver` と観測可能な依存一式を構築します。
    ///
    /// 責務: `Targets` の全クロージャ呼び出し順序を単一の `events` 配列へ記録するハーネスを生成します。
    private func makeHarness(state: AuthenticationState) -> DriverHarness {
        let authorization = AuthenticationModelAuthorizationPortFake()
        let store = AuthenticationModelSessionStorePortFake()
        let dataEraser = AuthenticationModelAccountDataEraserFake()
        let revocation = AuthenticationModelSessionRevocationPortFake()
        let authentication = AuthenticationSessionModel(
            state: state,
            restoreSession: RestoreAuthenticationSessionUseCase(
                authorizationPort: authorization,
                sessionStore: store
            ),
            signInWithApple: SignInWithAppleUseCase(
                authorizationPort: authorization,
                sessionStore: store
            ),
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
            remoteAccountLogout: RemoteAccountLogoutUseCase(
                dataEraser: dataEraser,
                sessionStore: store
            ),
            sessionRevocation: revocation
        )
        let harness = DriverHarness(
            authentication: authentication,
            authorization: authorization,
            store: store,
            revocation: revocation
        )
        let targets = AccountScopeDriver.Targets(
            endLiveTelemetry: { [weak harness] reason in
                harness?.events.append("end:\(reason.rawValue)")
            },
            activateAccount: { [weak harness] userIdentifier in
                harness?.events.append("activate:\(userIdentifier)")
            },
            detachAccount: { [weak harness] in
                harness?.events.append("detach")
            },
            resetLocalStateOnSignOut: { [weak harness] in
                harness?.events.append("resetLocal")
            },
            refreshActiveAccount: { [weak harness] in
                harness?.events.append("refresh")
            }
        )
        harness.driver = AccountScopeDriver(authentication: authentication, targets: targets)
        return harness
    }

    /// 条件成立まで決定的に実行機会を譲ります。
    ///
    /// 責務: 非同期観測の反映を実時間待ちなしで完了させます。
    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<2_000 where !condition() {
            await Task.yield()
        }
    }

    /// 非同期タスクが実行されないことを確認するため一定回数譲ります。
    ///
    /// 責務: 不要な副作用が起きないことの対照検証を行います。
    private func settle() async {
        for _ in 0..<20 {
            await Task.yield()
        }
    }
}

/// `AccountScopeDriverTests` で使用する認証モデルとスパイの束です。
@MainActor
private final class DriverHarness {
    /// テスト対象のドライバーです。
    var driver: AccountScopeDriver!
    /// 監視対象の認証モデルです。
    let authentication: AuthenticationSessionModel
    /// Apple認証Fakeです。
    let authorization: AuthenticationModelAuthorizationPortFake
    /// セッション保存Fakeです。
    let store: AuthenticationModelSessionStorePortFake
    /// 遠隔失効Fakeです。
    let revocation: AuthenticationModelSessionRevocationPortFake
    /// 呼び出しイベントの時系列記録です。
    var events: [String] = []

    /// 各依存を保持してハーネスを生成します。
    ///
    /// 責務: テストケース内で認証入力とイベント履歴へ同時アクセスできるようにします。
    init(
        authentication: AuthenticationSessionModel,
        authorization: AuthenticationModelAuthorizationPortFake,
        store: AuthenticationModelSessionStorePortFake,
        revocation: AuthenticationModelSessionRevocationPortFake
    ) {
        self.authentication = authentication
        self.authorization = authorization
        self.store = store
        self.revocation = revocation
    }
}
