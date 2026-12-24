import XCTest
@testable import ProjectZD8

/// アカウント設定モデルのスコープ分離、保存、同期反映を検証します。
@MainActor
final class AccountSettingsModelTests: XCTestCase {
    /// 認証済みアカウントの保存設定を初期表示へ復元することを検証します。
    ///
    /// 責務: アカウント識別子の通知が対応する言語と外観だけをモデルへ読み込むことを確認します。
    func testAccountActivationRestoresSavedSettings() {
        let store = AccountSettingsStorePortFake()
        store.savedSettings["user-a"] = AccountSettings(language: .english, appearance: .dark)
        let model = makeModel(store: store)

        model.send(.accountIdentifierChanged("user-a"))

        XCTAssertEqual(model.settings, AccountSettings(language: .english, appearance: .dark))
        XCTAssertEqual(store.observedAccountIdentifier, "user-a")
    }

    /// 表示設定と自動アップロードの変更を現在のアカウントだけへ保存することを検証します。
    ///
    /// 責務: 3件の設定操作を1件のアカウント設定として保存します。
    func testSelectionChangesPersistForActiveAccount() {
        let store = AccountSettingsStorePortFake()
        let model = makeModel(store: store)
        model.send(.accountIdentifierChanged("user-a"))

        model.send(.languageSelected(.spanish))
        model.send(.appearanceSelected(.light))
        model.send(.automaticSessionUploadChanged(true))

        XCTAssertEqual(
            store.savedSettings["user-a"],
            AccountSettings(
                language: .spanish,
                appearance: .light,
                automaticSessionUploadEnabled: true
            )
        )
        XCTAssertEqual(store.saveCount, 3)
    }

    /// 別アカウントへ切り替えた際に以前の設定を引き継がないことを検証します。
    ///
    /// 責務: アカウントスコープ変更が新しい識別子固有の設定だけを表示状態へ反映します。
    func testAccountSwitchKeepsSettingsIsolated() {
        let store = AccountSettingsStorePortFake()
        store.savedSettings["user-a"] = AccountSettings(language: .english, appearance: .dark)
        store.savedSettings["user-b"] = AccountSettings(language: .spanish, appearance: .light)
        let model = makeModel(store: store)

        model.send(.accountIdentifierChanged("user-a"))
        model.send(.accountIdentifierChanged("user-b"))

        XCTAssertEqual(model.settings, AccountSettings(language: .spanish, appearance: .light))
        XCTAssertEqual(store.stopObservationCount, 2)
        XCTAssertEqual(
            store.callEvents,
            [
                "stopObserving",
                "load:user-a",
                "startObserving:user-a",
                "stopObserving",
                "load:user-b",
                "startObserving:user-b"
            ]
        )
    }

    /// 別端末から届いた設定を起動中の表示へ反映することを検証します。
    ///
    /// 責務: 現在のアカウントに対する同期変更をモデルの言語と外観へ反映します。
    func testExternalSettingsUpdateCurrentState() {
        let store = AccountSettingsStorePortFake()
        let model = makeModel(store: store)
        model.send(.accountIdentifierChanged("user-a"))

        store.sendExternal(AccountSettings(language: .english, appearance: .dark))

        XCTAssertEqual(model.settings, AccountSettings(language: .english, appearance: .dark))
    }

    /// 前面復帰の再読込要求で外部変更された最新設定を反映することを検証します。
    ///
    /// 責務: サインイン済みアカウントに対する `.refreshRequested` が `load` を再実行して最新値へ更新することを確認します。
    func testRefreshRequestedReloadsUpdatedSettingsWhenSignedIn() {
        let store = AccountSettingsStorePortFake()
        store.savedSettings["user-a"] = AccountSettings(
            language: .japanese,
            appearance: .system,
            automaticSessionUploadEnabled: false
        )
        let model = makeModel(store: store)
        model.send(.accountIdentifierChanged("user-a"))
        XCTAssertEqual(store.loadCount, 1)

        store.savedSettings["user-a"] = AccountSettings(
            language: .english,
            appearance: .dark,
            automaticSessionUploadEnabled: true
        )
        model.send(.refreshRequested)

        XCTAssertEqual(store.loadCount, 2)
        XCTAssertEqual(
            model.settings,
            AccountSettings(
                language: .english,
                appearance: .dark,
                automaticSessionUploadEnabled: true
            )
        )
    }

    /// 前面復帰の再読込で設定値が変化しない場合は冪等であり、不要な変更通知を発火しないことを検証します。
    ///
    /// 責務: `reloaded == settings` の場合に `settings` の観測通知が再送されないことを確認します。
    func testRefreshRequestedIsIdempotentWithoutObservationChangeWhenUnchanged() {
        let store = AccountSettingsStorePortFake()
        store.savedSettings["user-a"] = AccountSettings(
            language: .spanish,
            appearance: .light,
            automaticSessionUploadEnabled: true
        )
        let model = makeModel(store: store)
        model.send(.accountIdentifierChanged("user-a"))

        var observedChangeCount = 0
        withObservationTracking {
            _ = model.settings
        } onChange: {
            observedChangeCount += 1
        }

        model.send(.refreshRequested)

        XCTAssertEqual(store.loadCount, 2)
        XCTAssertEqual(observedChangeCount, 0)
        XCTAssertEqual(
            model.settings,
            AccountSettings(
                language: .spanish,
                appearance: .light,
                automaticSessionUploadEnabled: true
            )
        )
    }

    /// 前面復帰の再読込で保存先から設定が消えていた場合に既定値へ戻ることを検証します。
    ///
    /// 責務: `store.load` が `nil` を返した際に `AccountSettings()` が現在値と異なれば既定設定へ更新することを確認します。
    func testRefreshRequestedFallsBackToDefaultWhenStoreEntryRemoved() {
        let store = AccountSettingsStorePortFake()
        store.savedSettings["user-a"] = AccountSettings(language: .english, appearance: .dark)
        let model = makeModel(store: store)
        model.send(.accountIdentifierChanged("user-a"))

        store.savedSettings["user-a"] = nil
        model.send(.refreshRequested)

        XCTAssertEqual(store.loadCount, 2)
        XCTAssertEqual(model.settings, AccountSettings())
    }

    /// 未サインイン・サインアウト後・空識別子の各状態では `.refreshRequested` が何もしないことを検証します。
    ///
    /// 責務: アカウント未設定境界で `store.load` が呼ばれず表示状態も変わらないことを確認します。
    func testRefreshRequestedDoesNothingWhenSignedOutOrEmptyIdentifier() {
        let store = AccountSettingsStorePortFake()
        store.savedSettings["user-a"] = AccountSettings(language: .english, appearance: .dark)
        let model = makeModel(store: store)

        model.send(.refreshRequested)
        XCTAssertEqual(store.loadCount, 0)
        XCTAssertEqual(model.settings, AccountSettings())

        model.send(.accountIdentifierChanged("user-a"))
        XCTAssertEqual(store.loadCount, 1)

        model.send(.accountIdentifierChanged(nil))
        model.send(.refreshRequested)
        XCTAssertEqual(store.loadCount, 1)
        XCTAssertEqual(model.settings, AccountSettings())

        model.send(.accountIdentifierChanged(""))
        model.send(.refreshRequested)
        XCTAssertEqual(store.loadCount, 1)
        XCTAssertEqual(model.settings, AccountSettings())
    }

    /// 未サインイン状態で表示・アップロード設定を変更しても永続化されないことを検証します。
    ///
    /// 責務: アカウント未確定時に `saveIfAccountIsActive` が保存境界を呼ばないことを確認します。
    func testSelectionChangesWhenSignedOutDoNotPersist() {
        let store = AccountSettingsStorePortFake()
        let model = makeModel(store: store)

        model.send(.languageSelected(.english))
        model.send(.appearanceSelected(.dark))
        model.send(.automaticSessionUploadChanged(true))
        model.send(.automaticWeatherFetchChanged(false))
        model.send(.showsExperimentalPIDsChanged(true))

        XCTAssertEqual(store.saveCount, 0)
        XCTAssertTrue(store.savedSettings.isEmpty)
    }

    /// `automaticWeatherFetchEnabled` の既定値・旧 JSON 後方互換復号・アクション更新・再読込反映を検証します。
    ///
    /// 責務: 既定 `true`、旧 JSON 欠落時 `true` 復号、`.automaticWeatherFetchChanged` 保存、外部同期・再読込反映を確認します。
    func testAutomaticWeatherFetchSettingDefaultDecodeAndActions() throws {
        XCTAssertTrue(AccountSettings().automaticWeatherFetchEnabled)
        let legacyJSON = Data(#"{"language":"english","appearance":"dark","automaticSessionUploadEnabled":true}"#.utf8)
        let decodedLegacy = try JSONDecoder().decode(AccountSettings.self, from: legacyJSON)
        XCTAssertEqual(
            decodedLegacy,
            AccountSettings(
                language: .english,
                appearance: .dark,
                automaticSessionUploadEnabled: true,
                automaticWeatherFetchEnabled: true
            )
        )

        let store = AccountSettingsStorePortFake()
        let model = makeModel(store: store)
        model.send(.accountIdentifierChanged("user-a"))
        XCTAssertTrue(model.settings.automaticWeatherFetchEnabled)

        model.send(.automaticWeatherFetchChanged(false))
        XCTAssertFalse(model.settings.automaticWeatherFetchEnabled)
        XCTAssertEqual(store.savedSettings["user-a"]?.automaticWeatherFetchEnabled, false)
        XCTAssertEqual(store.saveCount, 1)

        store.sendExternal(AccountSettings(automaticWeatherFetchEnabled: true))
        XCTAssertTrue(model.settings.automaticWeatherFetchEnabled)

        store.savedSettings["user-a"] = AccountSettings(automaticWeatherFetchEnabled: false)
        model.send(.refreshRequested)
        XCTAssertFalse(model.settings.automaticWeatherFetchEnabled)
    }

    /// `showsExperimentalPIDs` の既定値・旧JSON後方互換復号・アクション更新・再読込・サインアウト初期化を検証します。
    ///
    /// 責務: 既定 `false`、旧JSON欠落時 `false` 復号、`.showsExperimentalPIDsChanged` 保存、外部同期・再読込、サインアウト時の初期化を確認します。
    func testShowsExperimentalPIDsSettingDefaultDecodeActionsAndSignOut() throws {
        XCTAssertFalse(AccountSettings().showsExperimentalPIDs)
        let legacyJSON = Data(#"{"language":"english","appearance":"dark","automaticSessionUploadEnabled":true}"#.utf8)
        let decodedLegacy = try JSONDecoder().decode(AccountSettings.self, from: legacyJSON)
        XCTAssertFalse(decodedLegacy.showsExperimentalPIDs)

        let store = AccountSettingsStorePortFake()
        let model = makeModel(store: store)
        model.send(.accountIdentifierChanged("user-a"))
        XCTAssertFalse(model.settings.showsExperimentalPIDs)

        model.send(.showsExperimentalPIDsChanged(true))
        XCTAssertTrue(model.settings.showsExperimentalPIDs)
        XCTAssertEqual(store.savedSettings["user-a"]?.showsExperimentalPIDs, true)
        XCTAssertEqual(store.saveCount, 1)

        store.sendExternal(AccountSettings(showsExperimentalPIDs: false))
        XCTAssertFalse(model.settings.showsExperimentalPIDs)

        store.savedSettings["user-a"] = AccountSettings(showsExperimentalPIDs: true)
        model.send(.refreshRequested)
        XCTAssertTrue(model.settings.showsExperimentalPIDs)

        model.send(.accountIdentifierChanged(nil))
        XCTAssertFalse(model.settings.showsExperimentalPIDs)
        XCTAssertNil(store.observedAccountIdentifier)
        XCTAssertEqual(
            store.callEvents,
            ["stopObserving", "load:user-a", "startObserving:user-a", "load:user-a", "stopObserving"]
        )
    }

    /// 言語選択・アカウント切替・サインアウトに応じて `currentLocale` が追従しリセットされることを検証します。
    ///
    /// 責務: 初期ロケール、`.languageSelected` による更新、アカウント切替・未認証／空識別子へのリセットで前アカウントのロケールが残留しないことを確認します。
    func testCurrentLocaleTracksLanguageSelectionAccountSwitchAndSignOut() {
        let store = AccountSettingsStorePortFake()
        store.savedSettings["user-a"] = AccountSettings(language: .english, appearance: .dark)
        store.savedSettings["user-b"] = AccountSettings(language: .spanish, appearance: .light)
        let model = makeModel(store: store)
        XCTAssertEqual(model.currentLocale.identifier, "ja")

        model.send(.accountIdentifierChanged("user-a"))
        XCTAssertEqual(model.currentLocale.identifier, "en")

        model.send(.languageSelected(.japanese))
        XCTAssertEqual(model.currentLocale.identifier, "ja")

        model.send(.accountIdentifierChanged("user-b"))
        XCTAssertEqual(model.currentLocale.identifier, "es")

        model.send(.accountIdentifierChanged(nil))
        XCTAssertEqual(model.currentLocale.identifier, "ja")

        model.send(.accountIdentifierChanged("user-b"))
        XCTAssertEqual(model.currentLocale.identifier, "es")
        model.send(.accountIdentifierChanged(""))
        XCTAssertEqual(model.currentLocale.identifier, "ja")
    }

    /// 外部同期や前面復帰再読込後の `currentLocale` を非 `@MainActor` コンテキストから読み取れることを検証します。
    ///
    /// 責務: 外部同期・`.refreshRequested` 時のロケール同期更新と、`Task.detached` からの安全な参照を確認します。
    func testCurrentLocaleReflectsExternalSyncRefreshAndDetachedReads() async {
        let store = AccountSettingsStorePortFake()
        let model = makeModel(store: store)
        model.send(.accountIdentifierChanged("user-a"))

        store.sendExternal(AccountSettings(language: .english, appearance: .dark))
        let afterExternal = await Task.detached {
            model.currentLocale.identifier
        }.value
        XCTAssertEqual(afterExternal, "en")

        store.savedSettings["user-a"] = AccountSettings(language: .spanish, appearance: .light)
        model.send(.refreshRequested)
        let afterRefresh = await Task.detached {
            model.currentLocale.identifier
        }.value
        XCTAssertEqual(afterRefresh, "es")
    }

    /// テスト対象モデルを指定保存境界で生成します。
    ///
    /// 責務: 1件の設定モデルテスト用依存関係を構築します。
    /// - Parameter store: 保存、復元、同期通知を記録するFake。
    /// - Returns: Fakeを注入したアカウント設定モデル。
    private func makeModel(store: AccountSettingsStorePortFake) -> AccountSettingsModel {
        AccountSettingsModel(
            settings: AccountSettings(),
            useCase: AccountSettingsUseCase(store: store)
        )
    }
}

/// アカウント設定モデルテストで保存と同期通知を記録します。
@MainActor
private final class AccountSettingsStorePortFake: AccountSettingsStorePort {
    /// アカウント識別子ごとに保持するテスト設定です。
    var savedSettings: [String: AccountSettings] = [:]

    /// 読込要求を受け取った回数です。
    private(set) var loadCount = 0

    /// 保存要求を受け取った回数です。
    private(set) var saveCount = 0

    /// 現在監視しているアカウント識別子です。
    private(set) var observedAccountIdentifier: String?

    /// 監視終了要求を受け取った回数です。
    private(set) var stopObservationCount = 0

    /// 呼び出し順序検証用のイベント列です。
    private(set) var callEvents: [String] = []

    /// 外部変更として設定を返す処理です。
    private var receive: ((AccountSettings) -> Void)?

    /// 指定アカウントのテスト設定を返します。
    ///
    /// 責務: 1件のアカウント識別子に対応するFake設定を復元します。
    /// - Parameter accountIdentifier: 読込対象のアカウント識別子。
    /// - Returns: Fakeに保存されている設定。
    func load(for accountIdentifier: String) -> AccountSettings? {
        loadCount += 1
        callEvents.append("load:\(accountIdentifier)")
        return savedSettings[accountIdentifier]
    }

    /// 指定アカウントへテスト設定を保存します。
    ///
    /// 責務: 1件の保存要求をアカウント別Fake領域へ記録します。
    /// - Parameters:
    ///   - settings: 保存要求された設定。
    ///   - accountIdentifier: 保存対象のアカウント識別子。
    func save(_ settings: AccountSettings, for accountIdentifier: String) {
        saveCount += 1
        savedSettings[accountIdentifier] = settings
    }

    /// 指定アカウントの外部変更受信処理を保持します。
    ///
    /// 責務: 1件のアカウント監視要求をテストから呼出可能な状態へ記録します。
    /// - Parameters:
    ///   - accountIdentifier: 監視対象のアカウント識別子。
    ///   - receive: 外部設定を返す処理。
    func startObserving(
        for accountIdentifier: String,
        receive: @escaping (AccountSettings) -> Void
    ) {
        observedAccountIdentifier = accountIdentifier
        callEvents.append("startObserving:\(accountIdentifier)")
        self.receive = receive
    }

    /// 現在のテスト監視を終了します。
    ///
    /// 責務: 監視終了を記録して外部変更受信処理を破棄します。
    func stopObserving() {
        stopObservationCount += 1
        callEvents.append("stopObserving")
        observedAccountIdentifier = nil
        receive = nil
    }

    /// 指定設定を別端末からの変更として通知します。
    ///
    /// 責務: 1件の同期設定を現在のテスト受信処理へ渡します。
    /// - Parameter settings: 外部変更として通知する設定。
    func sendExternal(_ settings: AccountSettings) {
        receive?(settings)
    }
}
