import Foundation
import XCTest
import ZD8Domain
@testable import ProjectZD8

/// 遠隔失効ログアウト時の「`.revokingSession` 遷移・取得停止待機 → DB 消去・識別子削除」の順序と失敗時フォールバックを検証します。
@MainActor
final class AuthenticationSessionModelRevocationTests: XCTestCase {
    /// 待機の上限回数です。実時間は待たず `Task.yield()` だけを繰り返します。
    private static let maximumYields = 5_000

    /// 遠隔失効を受け取ると即座に `.revokingSession` へ移り、取得停止完了後にのみ端末内消去と識別子削除が実行されることを検証します。
    ///
    /// 責務: `.revokingSession` の即時遷移（`showsAuthenticatedShell == false`・`endReason == .accountSignedOut`）と、
    /// `acquisitionDrain` → `eraseAllData` → `removeUserIdentifier` の厳密な実行順序を確認します。
    func testRemoteRevocationTransitionsToRevokingSessionAndDrainsBeforeErasure() async {
        let fixture = makeFixture()
        fixture.drain.holds = true
        defer { fixture.drain.release() }

        fixture.revocation.deliverRevocation()

        XCTAssertEqual(fixture.model.state.phase, .revokingSession)
        XCTAssertFalse(fixture.model.state.phase.showsAuthenticatedShell)
        XCTAssertEqual(AuthenticationAcquisitionEndPolicy().endReason(forChangeTo: fixture.model.state.phase), .accountSignedOut)

        let reachedDrain = await waitUntil { fixture.drain.isWaiting }
        XCTAssertTrue(reachedDrain, "取得停止待機に到達しませんでした。")
        XCTAssertTrue(fixture.dataEraser.erasedIdentifiers.isEmpty, "取得停止待機完了前に DB 消去が実行されてはいけません。")
        XCTAssertEqual(fixture.store.identifier, "remote-user", "取得停止待機完了前にセッション識別子が削除されてはいけません。")

        fixture.drain.release()
        let finished = await waitUntil { fixture.model.state.phase == .signedOut }

        XCTAssertTrue(finished, "遠隔失効処理が完了しませんでした。")
        XCTAssertEqual(fixture.events, ["drain_start", "drain_end", "erase_all_data", "remove_user_identifier"])
        XCTAssertEqual(fixture.dataEraser.erasedIdentifiers, ["remote-user"])
        XCTAssertNil(fixture.store.identifier)
        XCTAssertNil(fixture.model.state.session)
        XCTAssertNil(fixture.model.state.failure)
        XCTAssertEqual(fixture.revocation.stopCount, 1)
        XCTAssertEqual(fixture.fallbackPreferenceEraseCount, 0)
    }

    /// 遠隔失効処理の待機中に二重で失効通知が届いても重複実行されないことを検証します。
    ///
    /// 責務: `remoteLogoutTask` 実行中の再通知で `acquisitionDrain` や消去が増えないことを確認します。
    func testDuplicateRevocationWhileRevokingIsIgnored() async {
        let fixture = makeFixture()
        fixture.drain.holds = true
        defer { fixture.drain.release() }

        fixture.revocation.deliverRevocation()
        _ = await waitUntil { fixture.drain.isWaiting }

        fixture.model.applyRemoteSessionRevocation(for: "remote-user")
        fixture.revocation.deliverRevocation()

        XCTAssertEqual(fixture.drain.callCount, 1)
        fixture.drain.release()
        _ = await waitUntil { fixture.model.state.phase == .signedOut }
        XCTAssertEqual(fixture.dataEraser.erasedIdentifiers, ["remote-user"])
    }

    /// 他ユーザーまたは非サインイン状態での遠隔失効呼び出しは無視されることを検証します。
    ///
    /// 責務: 対象外アカウントの失効通知や `.signedOut` 状態での呼び出しが副作用を起こさないことを確認します。
    func testRevocationIgnoresDifferentAccountAndNonSignedInPhase() async {
        let fixture = makeFixture()
        fixture.model.applyRemoteSessionRevocation(for: "other-user")
        await Task.yield()

        XCTAssertEqual(fixture.model.state.phase, .signedIn)
        XCTAssertEqual(fixture.drain.callCount, 0)
        XCTAssertTrue(fixture.dataEraser.erasedIdentifiers.isEmpty)

        let signedOutFixture = makeFixture(initialState: AuthenticationState(phase: .signedOut))
        signedOutFixture.model.applyRemoteSessionRevocation(for: "remote-user")
        await Task.yield()

        XCTAssertEqual(signedOutFixture.model.state.phase, .signedOut)
        XCTAssertEqual(signedOutFixture.drain.callCount, 0)
    }

    /// 取得停止待機が失敗・タイムアウトした場合は DB 消去を行わず、端末ローカル設定だけ消去して失敗付きサインアウトへ移ることを検証します。
    ///
    /// 責務: DB 競合防止のため `remoteAccountLogout.execute` をスキップし、`eraseDeviceLocalPreferencesOnDrainFailure` と `.remoteLogoutPersistenceFailed` が選ばれることを確認します。
    func testDrainTimeoutSkipsDatabaseErasureErasesLocalPreferencesAndSignsOutWithFailure() async {
        let fixture = makeFixture()
        fixture.drain.error = AccountDeletionAcquisitionDrainError.timedOut

        fixture.revocation.deliverRevocation()
        let finished = await waitUntil { fixture.model.state.phase == .signedOut }

        XCTAssertTrue(finished, "失敗付きサインアウトが完了しませんでした。")
        XCTAssertTrue(fixture.dataEraser.erasedIdentifiers.isEmpty)
        XCTAssertEqual(fixture.store.identifier, "remote-user")
        XCTAssertEqual(fixture.events, ["drain_start", "drain_fail", "erase_local_preferences_fallback"])
        XCTAssertEqual(fixture.fallbackPreferenceEraseCount, 1)
        XCTAssertNil(fixture.model.state.session)
        XCTAssertEqual(fixture.model.state.failure, .remoteLogoutPersistenceFailed)
        XCTAssertEqual(fixture.revocation.stopCount, 1)
    }

    /// `remoteAccountLogout.execute` 内の `eraseAllData` が失敗した場合も端末ローカル設定消去フォールバックと失敗付きサインアウトが行われることを検証します。
    ///
    /// 責務: DB 消去途中失敗時に `eraseDeviceLocalPreferencesOnDrainFailure` が呼ばれ `.remoteLogoutPersistenceFailed` で `.signedOut` になることを確認します。
    func testDataErasureFailureInvokesLocalPreferenceFallbackAndSignsOutWithFailure() async {
        let fixture = makeFixture()
        fixture.dataEraser.error = CocoaError(.fileWriteUnknown)

        fixture.revocation.deliverRevocation()
        let finished = await waitUntil { fixture.model.state.phase == .signedOut }

        XCTAssertTrue(finished, "失敗付きサインアウトが完了しませんでした。")
        XCTAssertEqual(fixture.events, ["drain_start", "drain_end", "erase_all_data_fail", "erase_local_preferences_fallback"])
        XCTAssertEqual(fixture.store.identifier, "remote-user")
        XCTAssertEqual(fixture.fallbackPreferenceEraseCount, 1)
        XCTAssertNil(fixture.model.state.session)
        XCTAssertEqual(fixture.model.state.failure, .remoteLogoutPersistenceFailed)
        XCTAssertEqual(fixture.revocation.stopCount, 1)
    }

    /// `remoteAccountLogout.execute` 内のセッション識別子削除が失敗した場合も端末ローカル設定消去フォールバックが呼ばれることを検証します。
    ///
    /// 責務: Keychain 削除失敗時に `eraseDeviceLocalPreferencesOnDrainFailure` と `.remoteLogoutPersistenceFailed` が揃うことを確認します。
    func testSessionRemovalFailureInvokesLocalPreferenceFallbackAndSignsOutWithFailure() async {
        let fixture = makeFixture()
        fixture.store.removeError = AuthenticationSessionStoreError.unavailable

        fixture.revocation.deliverRevocation()
        let finished = await waitUntil { fixture.model.state.phase == .signedOut }

        XCTAssertTrue(finished, "失敗付きサインアウトが完了しませんでした。")
        XCTAssertEqual(fixture.dataEraser.erasedIdentifiers, ["remote-user"])
        XCTAssertEqual(fixture.events, ["drain_start", "drain_end", "erase_all_data", "remove_user_identifier_fail", "erase_local_preferences_fallback"])
        XCTAssertEqual(fixture.fallbackPreferenceEraseCount, 1)
        XCTAssertNil(fixture.model.state.session)
        XCTAssertEqual(fixture.model.state.failure, .remoteLogoutPersistenceFailed)
        XCTAssertEqual(fixture.revocation.stopCount, 1)
    }

    /// `acquisitionDrain` が未設定でも遠隔失効で DB 消去とサインアウトが完了することを検証します。
    ///
    /// 責務: `acquisitionDrain == nil` 経路の正常系を確認します。
    func testRemoteRevocationWithoutDrainStillErasesDataAndSignsOut() async {
        let fixture = makeFixture(attachesDrain: false)

        fixture.revocation.deliverRevocation()
        let finished = await waitUntil { fixture.model.state.phase == .signedOut }

        XCTAssertTrue(finished, "遠隔失効処理が完了しませんでした。")
        XCTAssertEqual(fixture.events, ["erase_all_data", "remove_user_identifier"])
        XCTAssertNil(fixture.store.identifier)
        XCTAssertNil(fixture.model.state.failure)
    }

    /// 検証対象モデルと順序計測用スパイの組です。
    @MainActor
    private final class Fixture {
        let model: AuthenticationSessionModel
        let drain: OrderedAcquisitionDrainFake
        let dataEraser: OrderedAccountDataEraserFake
        let store: OrderedSessionStoreFake
        let revocation: AuthenticationModelSessionRevocationPortFake
        var events: [String] = []
        var fallbackPreferenceEraseCount = 0

        init(
            model: AuthenticationSessionModel,
            drain: OrderedAcquisitionDrainFake,
            dataEraser: OrderedAccountDataEraserFake,
            store: OrderedSessionStoreFake,
            revocation: AuthenticationModelSessionRevocationPortFake
        ) {
            self.model = model
            self.drain = drain
            self.dataEraser = dataEraser
            self.store = store
            self.revocation = revocation
        }
    }

    /// 順序記録付きテスト依存関係を組み立てます。
    ///
    /// 責務: 取得停止待機・DB 消去・識別子削除・フォールバック設定削除の呼び出し順を1つの配列へ記録するモデルを生成します。
    private func makeFixture(
        initialState: AuthenticationState? = nil,
        attachesDrain: Bool = true
    ) -> Fixture {
        let session = AppleAccountSession(userIdentifier: "remote-user")
        let authorization = AuthenticationModelAuthorizationPortFake()
        let store = OrderedSessionStoreFake()
        store.identifier = session.userIdentifier
        let dataEraser = OrderedAccountDataEraserFake()
        let revocation = AuthenticationModelSessionRevocationPortFake()
        let drain = OrderedAcquisitionDrainFake()
        var box: Fixture?

        let model = AuthenticationSessionModel(
            state: initialState ?? AuthenticationState(phase: .signedIn, session: session),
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
            sessionRevocation: revocation,
            eraseDeviceLocalPreferencesOnDrainFailure: {
                box?.fallbackPreferenceEraseCount += 1
                box?.events.append("erase_local_preferences_fallback")
            }
        )
        if attachesDrain {
            model.acquisitionDrain = drain
        }
        let fixture = Fixture(model: model, drain: drain, dataEraser: dataEraser, store: store, revocation: revocation)
        box = fixture
        drain.onEvent = { [weak fixture] in fixture?.events.append($0) }
        dataEraser.onEvent = { [weak fixture] in fixture?.events.append($0) }
        store.onEvent = { [weak fixture] in fixture?.events.append($0) }
        return fixture
    }

    /// 上限付きで条件が成立するまで実行機会を譲ります。
    ///
    /// 責務: 実時間を待たずに非同期タスクの完了・待機到達を待ちます。
    private func waitUntil(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<Self.maximumYields {
            if condition() { return true }
            await Task.yield()
        }
        return condition()
    }
}

/// 呼び出しイベントを記録する取得停止待機 Fake です。
@MainActor
private final class OrderedAcquisitionDrainFake: AccountDeletionAcquisitionDrainPort {
    var error: Error?
    var holds = false
    private(set) var callCount = 0
    private var continuation: CheckedContinuation<Void, Never>?
    var onEvent: ((String) -> Void)?

    var isWaiting: Bool { continuation != nil }

    /// 保留中の待機を解放します。
    ///
    /// 責務: テスト終了時の継続リークを防ぎ、進行を制御します。
    func release() {
        holds = false
        continuation?.resume()
        continuation = nil
    }

    /// 取得停止の待機イベントを記録し、設定に応じて保留または失敗します。
    ///
    /// 責務: 待機開始と完了/失敗の順序を記録します。
    func endAcquisitionAndWaitUntilSaved() async throws {
        callCount += 1
        onEvent?("drain_start")
        if holds {
            await withCheckedContinuation { continuation = $0 }
        }
        if let error {
            onEvent?("drain_fail")
            throw error
        }
        onEvent?("drain_end")
    }

    /// 削除失敗復帰の再開呼び出しイベントを記録します。
    ///
    /// 責務: `AccountDeletionAcquisitionDrainPort` 準拠と再開呼び出しの順序記録を担います。
    func resumeAfterDeletionFailure() {
        onEvent?("drain_resume")
    }
}

/// 呼び出しイベントを記録し、失敗注入できるデータ消去 Fake です。
@MainActor
private final class OrderedAccountDataEraserFake: AccountDataErasurePort {
    var error: Error?
    private(set) var erasedIdentifiers: [String] = []
    var onEvent: ((String) -> Void)?

    /// 消去要求を記録し、失敗設定時はエラーを投げます。
    ///
    /// 責務: `eraseAllData` の呼び出し順と失敗経路を検証可能にします。
    func eraseAllData(for userIdentifier: String) async throws {
        if let error {
            onEvent?("erase_all_data_fail")
            throw error
        }
        onEvent?("erase_all_data")
        erasedIdentifiers.append(userIdentifier)
    }
}

/// 呼び出しイベントを記録するセッション保存 Fake です。
private final class OrderedSessionStoreFake: AuthenticationSessionStorePort {
    var identifier: String?
    var removeError: Error?
    var onEvent: ((String) -> Void)?

    /// 保存済み識別子を返します。
    ///
    /// 責務: 現在の保持値をそのまま返します。
    func loadUserIdentifier() throws -> String? { identifier }

    /// 識別子を保存します。
    ///
    /// 責務: 渡された識別子を保持します。
    func saveUserIdentifier(_ userIdentifier: String) throws { identifier = userIdentifier }

    /// 識別子削除イベントを記録し、失敗設定時はエラーを投げます。
    ///
    /// 責務: `removeUserIdentifier` の呼び出し順と失敗経路を検証可能にします。
    func removeUserIdentifier() throws {
        if let removeError {
            onEvent?("remove_user_identifier_fail")
            throw removeError
        }
        onEvent?("remove_user_identifier")
        identifier = nil
    }
}
