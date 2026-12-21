import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ApplicationRootModels.makeAccountScopeTargets` と `AccountScopeDriver` の結合配線を検証します。
@MainActor
final class ApplicationRootModelsAccountScopeTests: XCTestCase {
    /// 起動・サインイン後に自動送信設定の同期伝播、共通9モデル有効化、iOS相当プラットフォーム有効化が行われることを検証します。
    ///
    /// 責務: `AccountSettings` 復元と `automaticUploadChanged` が履歴・セッション管理より先に伝播し、`platformActivate` まで到達することを確認します。
    func testSignInViaLaunchPropagatesAutomaticUploadAndActivatesCommonAndPlatformModels() async throws {
        let harness = try makeHarness(
            initialAuthState: AuthenticationState(phase: .checkingSession),
            storedAccountSettings: [
                "user-a": AccountSettings(
                    language: .english,
                    appearance: .dark,
                    automaticSessionUploadEnabled: true
                )
            ],
            vehicles: [VehicleProfile(vin: "JF1ZD8A11P9000001", name: "BRZ")],
            maintenanceRecords: [
                MaintenanceRecord(
                    vehicleID: MaintenanceTestFixtures.vehicleA,
                    title: "Oil Change",
                    performedAt: MaintenanceTestFixtures.date(2025, 5, 1),
                    updatedAt: MaintenanceTestFixtures.date(2025, 5, 1)
                )
            ]
        )
        harness.authStore.identifier = "user-a"
        harness.authorization.credentialState = .authorized

        harness.driver.launch()
        await waitUntil {
            harness.authentication.state.phase == .signedIn
                && harness.models.vehicleManagement.state.hasLoadedVehicles
                && harness.models.maintenance.state.lastSynchronizedAt != nil
        }

        XCTAssertTrue(harness.models.accountSettings.settings.automaticSessionUploadEnabled)
        XCTAssertTrue(harness.models.connectionHistory.state.automaticUploadEnabled)
        harness.models.connectionSessionLifecycle.send(.startRequested)
        harness.models.connectionSessionLifecycle.send(.endRequested(.userDisconnected))
        XCTAssertEqual(harness.uploadedSessionIDs.count, 1)
        XCTAssertEqual(harness.models.vehicleManagement.state.vehicles.map(\.name), ["BRZ"])
        XCTAssertEqual(harness.models.maintenance.state.records.map(\.title), ["Oil Change"])
        XCTAssertEqual(harness.models.vehicleConditionSummary.accountIdentifier, "user-a")
        XCTAssertEqual(harness.platformEvents, ["platformActivate:user-a"])
    }

    /// `.revokingSession -> .signedOut` および直接 `.signedOut` で「テレメトリ停止 → スコープ消去 → ローカル設定再読込」順になることを検証します。
    ///
    /// 責務: 遠隔失効と直接サインアウトの双方で、取得終了後にアカウントスコープとプラットフォーム設定が初期化されることを確認します。
    func testRevokingSessionAndDirectSignOutEnforceTelemetryStopBeforeDetachAndReset() async throws {
        let revokingHarness = try makeHarness(
            initialAuthState: AuthenticationState(
                phase: .signedIn,
                session: AppleAccountSession(userIdentifier: "user-rev")
            ),
            storedAccountSettings: [
                "user-rev": AccountSettings(language: .spanish, appearance: .light, automaticSessionUploadEnabled: true)
            ],
            vehicles: [VehicleProfile(vin: "JF1ZD8A11P9000002", name: "GR86")],
            initialVehicleOffDelay: .seconds180
        )
        revokingHarness.authStore.identifier = "user-rev"
        revokingHarness.driver.launch()
        await waitUntil { revokingHarness.models.vehicleManagement.state.hasLoadedVehicles }
        revokingHarness.platformEvents.removeAll()
        revokingHarness.liveTelemetryFixture.start()
        XCTAssertTrue(revokingHarness.models.liveTelemetry.state.isConnectionActive)

        revokingHarness.delayPort.remove()
        revokingHarness.revocation.deliverRevocation()
        await waitUntil {
            revokingHarness.authentication.state.phase == .signedOut
                && revokingHarness.platformEvents.contains("platformReloadPreferences")
                && revokingHarness.liveTelemetryFixture.notifications.endReasons == [.accountSignedOut]
                && !revokingHarness.models.liveTelemetry.state.isConnectionActive
        }

        XCTAssertEqual(revokingHarness.telemetryPhaseAtPlatformDetach, .stopping)
        XCTAssertEqual(revokingHarness.liveTelemetryFixture.notifications.endReasons, [.accountSignedOut])
        XCTAssertFalse(revokingHarness.models.liveTelemetry.state.isConnectionActive)
        XCTAssertEqual(revokingHarness.models.accountSettings.settings, AccountSettings())
        XCTAssertTrue(revokingHarness.models.vehicleManagement.state.vehicles.isEmpty)
        XCTAssertTrue(revokingHarness.models.maintenance.state.records.isEmpty)
        XCTAssertTrue(revokingHarness.models.connectionHistory.state.sessions.isEmpty)
        XCTAssertNil(revokingHarness.models.connectionSessionLifecycle.activeSession)
        XCTAssertNil(revokingHarness.models.vehicleConditionSummary.accountIdentifier)
        XCTAssertEqual(revokingHarness.models.vehicleConditionSummary.state, VehicleConditionSummaryState())
        XCTAssertEqual(revokingHarness.vehicleOffDelay.section.selectedDelay, .seconds30)
        XCTAssertEqual(
            revokingHarness.platformEvents,
            ["platformDetach", "resetPlatformSettings", "platformReloadPreferences"]
        )

        let directHarness = try makeHarness(
            initialAuthState: AuthenticationState(
                phase: .signedIn,
                session: AppleAccountSession(userIdentifier: "user-direct")
            ),
            initialVehicleOffDelay: .seconds60
        )
        directHarness.driver.launch()
        directHarness.platformEvents.removeAll()
        directHarness.liveTelemetryFixture.start()
        XCTAssertTrue(directHarness.models.liveTelemetry.state.isConnectionActive)

        directHarness.delayPort.save(.seconds10)
        directHarness.authentication.state.session = nil
        directHarness.authentication.state.phase = .signedOut
        await waitUntil {
            directHarness.platformEvents.contains("platformReloadPreferences")
                && directHarness.liveTelemetryFixture.notifications.endReasons == [.accountSignedOut]
                && !directHarness.models.liveTelemetry.state.isConnectionActive
        }

        XCTAssertEqual(directHarness.telemetryPhaseAtPlatformDetach, .stopping)
        XCTAssertEqual(directHarness.liveTelemetryFixture.notifications.endReasons, [.accountSignedOut])
        XCTAssertFalse(directHarness.models.liveTelemetry.state.isConnectionActive)
        XCTAssertEqual(directHarness.vehicleOffDelay.section.selectedDelay, .seconds10)
        XCTAssertEqual(
            directHarness.platformEvents,
            ["platformDetach", "resetPlatformSettings", "platformReloadPreferences"]
        )
    }

    /// `appDidBecomeActive()` で設定再読込直後に `automaticUploadChanged` が同期伝播し、履歴・整備・車両が再同期されることを検証します。
    ///
    /// 責務: サインイン時の前面復帰再同期と、サインアウト時に再同期しない境界条件の両方を確認します。
    func testAppDidBecomeActiveReloadsSettingsPropagatesAutomaticUploadAndRefreshesModels() async throws {
        let harness = try makeHarness(
            initialAuthState: AuthenticationState(
                phase: .signedIn,
                session: AppleAccountSession(userIdentifier: "user-a")
            ),
            storedAccountSettings: [
                "user-a": AccountSettings(automaticSessionUploadEnabled: false)
            ]
        )
        harness.driver.launch()
        await waitUntil {
            harness.models.vehicleManagement.state.hasLoadedVehicles
                && harness.models.maintenance.state.lastSynchronizedAt != nil
        }

        XCTAssertFalse(harness.models.connectionHistory.state.automaticUploadEnabled)
        harness.models.connectionSessionLifecycle.send(.startRequested)
        harness.models.connectionSessionLifecycle.send(.endRequested(.userDisconnected))
        XCTAssertTrue(harness.uploadedSessionIDs.isEmpty)

        let sessionReadsBefore = harness.sessionRepository.readCount
        let vehicleLoadsBefore = harness.vehicleRepository.loadedAccounts.count
        let maintenanceFetchesBefore = harness.maintenanceRemote.fetchCount

        harness.accountSettingsStore.savedSettings["user-a"] = AccountSettings(
            language: .english,
            appearance: .dark,
            automaticSessionUploadEnabled: true
        )
        harness.driver.appDidBecomeActive()
        await waitUntil {
            harness.vehicleRepository.loadedAccounts.count > vehicleLoadsBefore
                && harness.maintenanceRemote.fetchCount > maintenanceFetchesBefore
        }

        XCTAssertTrue(harness.models.accountSettings.settings.automaticSessionUploadEnabled)
        XCTAssertTrue(harness.models.connectionHistory.state.automaticUploadEnabled)
        harness.models.connectionSessionLifecycle.send(.startRequested)
        harness.models.connectionSessionLifecycle.send(.endRequested(.userDisconnected))
        XCTAssertEqual(harness.uploadedSessionIDs.count, 1)
        XCTAssertGreaterThan(harness.sessionRepository.readCount, sessionReadsBefore)

        harness.authentication.state.session = nil
        harness.authentication.state.phase = .signedOut
        await waitUntil { harness.platformEvents.contains("platformReloadPreferences") }

        let sessionReadsSignedOut = harness.sessionRepository.readCount
        let vehicleLoadsSignedOut = harness.vehicleRepository.loadedAccounts.count
        let maintenanceFetchesSignedOut = harness.maintenanceRemote.fetchCount
        let settingsLoadsSignedOut = harness.accountSettingsStore.loadCount

        harness.accountSettingsStore.savedSettings["user-a"] = AccountSettings(
            automaticSessionUploadEnabled: false
        )
        harness.driver.appDidBecomeActive()
        await settle()

        XCTAssertEqual(harness.sessionRepository.readCount, sessionReadsSignedOut)
        XCTAssertEqual(harness.vehicleRepository.loadedAccounts.count, vehicleLoadsSignedOut)
        XCTAssertEqual(harness.maintenanceRemote.fetchCount, maintenanceFetchesSignedOut)
        XCTAssertEqual(harness.accountSettingsStore.loadCount, settingsLoadsSignedOut)
    }

    /// 結合テスト用の全モデル・ターゲット束・ドライバーを構築します。
    ///
    /// 責務: 本番ストレージへ触れずインメモリDBとテストFakeだけで `ApplicationRootModels` 一式を組み立てます。
    private func makeHarness(
        initialAuthState: AuthenticationState,
        storedAccountSettings: [String: AccountSettings] = [:],
        vehicles: [VehicleProfile] = [],
        maintenanceRecords: [MaintenanceRecord] = [],
        initialVehicleOffDelay: VehicleOffDetectionDelay = .seconds30
    ) throws -> RootScopeHarness {
        let harness = try RootScopeHarness(
            initialAuthState: initialAuthState,
            storedAccountSettings: storedAccountSettings,
            vehicles: vehicles,
            maintenanceRecords: maintenanceRecords,
            initialVehicleOffDelay: initialVehicleOffDelay
        )
        let targets = harness.models.makeAccountScopeTargets(
            vehicleOffDelay: harness.vehicleOffDelay,
            resetPlatformSettings: { [weak harness] in harness?.platformEvents.append("resetPlatformSettings") },
            platformActivate: { [weak harness] id in harness?.platformEvents.append("platformActivate:\(id)") },
            platformDetach: { [weak harness] in
                harness?.telemetryPhaseAtPlatformDetach = harness?.models.liveTelemetry.state.phase
                harness?.platformEvents.append("platformDetach")
            },
            platformReloadPreferences: { [weak harness] in harness?.platformEvents.append("platformReloadPreferences") }
        )
        harness.driver = AccountScopeDriver(authentication: harness.authentication, targets: targets)
        addTeardownBlock { @MainActor in
            await harness.liveTelemetryFixture.tearDown()
            harness.locationHarness.tearDown()
            harness.roadRegulationHarness.tearDown()
        }
        return harness
    }

    /// 条件成立まで決定的に実行機会を譲ります。
    ///
    /// 責務: 非同期モデルの読込・同期完了を実時間待ちなしで待ちます。
    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<2_000 where !condition() {
            await Task.yield()
        }
    }

    /// 非同期処理が発生しないことを確認するため一定回数譲ります。
    ///
    /// 責務: 境界条件で副作用が生じないことを確認します。
    private func settle() async {
        for _ in 0..<20 {
            await Task.yield()
        }
    }
}

/// 結合テスト用のモデル束と観測対象をまとめるハーネスです。
@MainActor
private final class RootScopeHarness {
    var driver: AccountScopeDriver!
    let models: ApplicationRootModels
    let authentication: AuthenticationSessionModel
    let authorization = AuthenticationModelAuthorizationPortFake()
    let authStore = AuthenticationModelSessionStorePortFake()
    let revocation = AuthenticationModelSessionRevocationPortFake()
    let accountSettingsStore: RootAccountSettingsStoreFake
    let vehicleRepository = AccountScopedVehicleRepositoryFake()
    let sessionRepository = ReadCountingConnectionSessionRepositoryFake()
    let maintenanceRemote = CountingMaintenanceRemoteFake()
    let liveTelemetryFixture = LiveTelemetryModelFixture(catalog: LiveTelemetryTestDefinitions.standard([0x0C]))
    let locationHarness = SessionLocationRecordingUseCaseHarness(
        isRecordingEnabled: false,
        permission: .init(level: .denied, isPreciseAccuracy: false),
        isForeground: true
    )
    let roadRegulationHarness: RoadRegulationSettingsModelHarness
    let delayPort: VehicleOffDetectionDelayPreferencePortFake
    let vehicleOffDelay: VehicleOffDetectionDelayModel
    private let uploadBox = UploadSessionSpy()
    var platformEvents: [String] = []
    var telemetryPhaseAtPlatformDetach: LiveTelemetryState.Phase?
    var uploadedSessionIDs: [ConnectionSessionID] { uploadBox.uploadedSessionIDs }

    /// すべての依存を組み立ててハーネスを生成します。
    ///
    /// 責務: 本番ストレージへ触れずに `ApplicationRootModels` と認証・ローカル設定モデルを構築します。
    init(
        initialAuthState: AuthenticationState,
        storedAccountSettings: [String: AccountSettings],
        vehicles: [VehicleProfile],
        maintenanceRecords: [MaintenanceRecord],
        initialVehicleOffDelay: VehicleOffDetectionDelay
    ) throws {
        accountSettingsStore = RootAccountSettingsStoreFake(savedSettings: storedAccountSettings)
        if let account = initialAuthState.session?.userIdentifier ?? storedAccountSettings.keys.first {
            vehicleRepository.vehiclesByAccount[account] = vehicles
        }
        roadRegulationHarness = try RoadRegulationSettingsModelHarness()
        delayPort = VehicleOffDetectionDelayPreferencePortFake(initial: initialVehicleOffDelay)
        vehicleOffDelay = VehicleOffDetectionDelayModel(
            preference: VehicleOffDetectionDelayPreferenceUseCase(preferencePort: delayPort)
        )
        let dataEraser = AuthenticationModelAccountDataEraserFake()
        authentication = Self.makeAuthentication(
            state: initialAuthState,
            authorization: authorization,
            store: authStore,
            dataEraser: dataEraser,
            revocation: revocation
        )
        models = try Self.makeModels(
            accountSettingsStore: accountSettingsStore,
            vehicleRepository: vehicleRepository,
            sessionRepository: sessionRepository,
            authentication: authentication,
            maintenanceRecords: maintenanceRecords,
            maintenanceRemote: maintenanceRemote,
            liveTelemetryFixture: liveTelemetryFixture,
            locationHarness: locationHarness,
            roadRegulationModel: roadRegulationHarness.makeModel(),
            uploadBox: uploadBox
        )
    }

    /// 認証セッションモデルを生成します。
    ///
    /// 責務: 認証操作を制御できるテスト用 `AuthenticationSessionModel` を組み立てます。
    private static func makeAuthentication(
        state: AuthenticationState,
        authorization: AuthenticationModelAuthorizationPortFake,
        store: AuthenticationModelSessionStorePortFake,
        dataEraser: AuthenticationModelAccountDataEraserFake,
        revocation: AuthenticationModelSessionRevocationPortFake
    ) -> AuthenticationSessionModel {
        AuthenticationSessionModel(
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

    /// `ApplicationRootModels` 一式を生成します。
    ///
    /// 責務: 本番ストレージへ触れずテスト用インメモリDBとFakeでルートモデル群を組み立てます。
    private static func makeModels(
        accountSettingsStore: RootAccountSettingsStoreFake,
        vehicleRepository: AccountScopedVehicleRepositoryFake,
        sessionRepository: ReadCountingConnectionSessionRepositoryFake,
        authentication: AuthenticationSessionModel,
        maintenanceRecords: [MaintenanceRecord],
        maintenanceRemote: CountingMaintenanceRemoteFake,
        liveTelemetryFixture: LiveTelemetryModelFixture,
        locationHarness: SessionLocationRecordingUseCaseHarness,
        roadRegulationModel: RoadRegulationSettingsModel,
        uploadBox: UploadSessionSpy
    ) throws -> ApplicationRootModels {
        let sessionLogRepo = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let maintenanceRepo = MaintenanceModelRepositoryFake(records: maintenanceRecords)
        let lifecycle = ConnectionSessionLifecycleModel(
            repository: sessionRepository,
            endedSessionUploadRequested: { [uploadBox] session in uploadBox.uploadedSessionIDs.append(session.id) }
        )
        let locAuth = LocationAuthorizationFake(currentPermission: .init(level: .denied, isPreciseAccuracy: false))
        let locationDriver = SessionLocationRecordingDriver(
            useCase: locationHarness.useCase,
            lifecycle: lifecycle,
            authorization: locAuth,
            settings: RouteRecordingSettingsModel(
                preference: RouteRecordingPreferenceUseCase(preferencePort: RouteRecordingPreferenceStoreFake(isEnabled: false)),
                authorization: locAuth
            )
        )
        return ApplicationRootModels(
            authentication: authentication,
            accountSettings: AccountSettingsModel(settings: AccountSettings(), useCase: AccountSettingsUseCase(store: accountSettingsStore)),
            vehicleManagement: makeVehicleModel(repository: vehicleRepository, sessionRepository: sessionRepository),
            maintenance: MaintenanceModel(
                state: MaintenanceState(),
                repository: maintenanceRepo,
                synchronize: SynchronizeMaintenanceRecordsUseCase(
                    localRepository: maintenanceRepo,
                    remoteStore: maintenanceRemote,
                    photoStore: MaintenancePhotoRemoteStoreFake()
                ),
                photoImporter: MaintenanceModelPhotoImporterFake(),
                catalog: MaintenanceTestFixtures.catalog(),
                now: { MaintenanceModelHarness.now },
                calendar: MaintenanceTestFixtures.calendar
            ),
            liveTelemetry: liveTelemetryFixture.model,
            connectionSessionLifecycle: lifecycle,
            connectionHistory: ConnectionHistoryModel(repository: sessionRepository),
            sessionLogAnalysis: SessionLogAnalysisModel(
                state: .init(),
                decodeTimeline: DecodeSessionLogTimelineUseCase(
                    rawLogRepository: sessionLogRepo,
                    definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: [])
                ),
                prepareRawLog: PrepareConnectionSessionRawLogUseCase(
                    sessionRepository: sessionLogRepo,
                    rawLogRepository: sessionLogRepo,
                    transferRepository: ScriptedSessionLogTransferRepository()
                )
            ),
            drivingRouteDetail: DrivingRouteDetailModelHarness().model,
            routeAnalysis: RouteAnalysisModelHarness().model,
            sessionLocationRecording: locationDriver,
            roadRegulationSettings: roadRegulationModel,
            sessionRoadRegulationReview: SessionRoadRegulationReviewModelHarness().model
        )
    }

    /// 車両管理モデルを生成します。
    ///
    /// 責務: テスト用の車両リポジトリと識別ポートを結び付けた `VehicleManagementModel` を返します。
    private static func makeVehicleModel(
        repository: AccountScopedVehicleRepositoryFake,
        sessionRepository: ReadCountingConnectionSessionRepositoryFake
    ) -> VehicleManagementModel {
        VehicleManagementModel(
            state: VehicleManagementState(),
            repository: repository,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(
                identification: ScriptedVehicleIdentificationPort(
                    result: .success(VehicleIdentificationSnapshot(vin: "JF1ZD8A11P9000001", fields: [], observedAt: Date(timeIntervalSince1970: 0)))
                )
            ),
            photoImporter: ObservedVINRegistrationPhotoImportStub(),
            loadVehicleActivitySummaries: LoadVehicleActivitySummariesUseCase(repository: sessionRepository)
        )
    }
}

/// 終了時自動アップロード要求の呼び出しを記録するスパイです。
@MainActor
private final class UploadSessionSpy {
    var uploadedSessionIDs: [ConnectionSessionID] = []
}

/// 読込回数を記録するアカウント設定保存Fakeです。
@MainActor
private final class RootAccountSettingsStoreFake: AccountSettingsStorePort {
    var savedSettings: [String: AccountSettings]
    private(set) var loadCount = 0

    /// 初期設定辞書を指定して生成します。
    ///
    /// 責務: アカウントごとの初期設定をテストへ注入します。
    init(savedSettings: [String: AccountSettings]) {
        self.savedSettings = savedSettings
    }

    func load(for accountIdentifier: String) -> AccountSettings? {
        loadCount += 1
        return savedSettings[accountIdentifier]
    }

    func save(_ settings: AccountSettings, for accountIdentifier: String) {
        savedSettings[accountIdentifier] = settings
    }

    func startObserving(for _: String, receive _: @escaping (AccountSettings) -> Void) {}
    func stopObserving() {}
}

/// 同期読込回数を記録する整備リモートFakeです。
@MainActor
private final class CountingMaintenanceRemoteFake: MaintenanceRemoteStore {
    var storedRecords: [MaintenanceRecord] = []
    private(set) var fetchCount = 0

    func fetchCatalog(for _: String) async throws -> MaintenanceRemoteCatalogSnapshot {
        fetchCount += 1
        return MaintenanceRemoteCatalogSnapshot(records: storedRecords, changeTag: nil)
    }

    func saveCatalog(_ records: [MaintenanceRecord], expectedChangeTag _: String?, for _: String) async throws {
        storedRecords = records
    }
}
