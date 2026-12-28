import Foundation
import GRDB
@testable import ProjectZD8
import ZD8Domain

/// 結合テスト用のモデル束と観測対象をまとめるハーネスです。
@MainActor
final class RootScopeHarness {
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
    let pollingPresetPort: AccountScopePollingPresetPortStub
    let pollingPreset: OBDPollingPresetModel
    private let uploadBox = UploadSessionSpy()
    var platformEvents: [String] = []
    var telemetryPhaseAtPlatformDetach: LiveTelemetryState.Phase?
    var uploadedSessionIDs: [ConnectionSessionID] { uploadBox.uploadedSessionIDs }

    /// すべての依存を組み立ててハーネスを生成します。
    ///
    /// 責務: 本番ストレージへ触れず `ApplicationRootModels` と認証・ローカル設定モデルを構築します。
    init(
        initialAuthState: AuthenticationState,
        storedAccountSettings: [String: AccountSettings],
        vehicles: [VehicleProfile],
        maintenanceRecords: [MaintenanceRecord],
        initialVehicleOffDelay: VehicleOffDetectionDelay,
        initialPollingPreset: OBDPollingPreset = .standard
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
        pollingPresetPort = AccountScopePollingPresetPortStub(initial: initialPollingPreset)
        pollingPreset = OBDPollingPresetModel(
            preference: OBDPollingPresetPreferenceUseCase(preferencePort: pollingPresetPort)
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
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)
        let sessionLogRepo = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let environmentRepo = try GRDBDrivingEnvironmentSnapshotRepository(databaseQueue: queue)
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
        let summaryModel = makeSummaryModel(
            vehicleRepository: vehicleRepository,
            sessionRepository: sessionRepository,
            rawLogRepository: sessionLogRepo,
            environmentRepository: environmentRepo,
            maintenanceRepository: maintenanceRepo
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
            vehicleConditionSummary: summaryModel,
            drivingRouteDetail: DrivingRouteDetailModelHarness().model,
            routeAnalysis: RouteAnalysisModelHarness().model,
            sessionLocationRecording: locationDriver,
            roadRegulationSettings: roadRegulationModel,
            sessionRoadRegulationReview: SessionRoadRegulationReviewModelHarness().model
        )
    }

    /// 車両コンディション総括モデルを生成します。
    ///
    /// 責務: テスト用リポジトリ群を注入した `VehicleConditionSummaryModel` を返します。
    private static func makeSummaryModel(
        vehicleRepository: AccountScopedVehicleRepositoryFake,
        sessionRepository: ReadCountingConnectionSessionRepositoryFake,
        rawLogRepository: GRDBConnectionSessionRepository,
        environmentRepository: GRDBDrivingEnvironmentSnapshotRepository,
        maintenanceRepository: MaintenanceModelRepositoryFake
    ) -> VehicleConditionSummaryModel {
        VehicleConditionSummaryModel(
            loadSummary: LoadVehicleConditionSummaryUseCase(
                vehicleRepository: vehicleRepository,
                sessionRepository: sessionRepository,
                rawLogRepository: rawLogRepository,
                definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: []),
                environmentRepository: environmentRepository,
                maintenanceRepository: maintenanceRepository
            )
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
final class RootAccountSettingsStoreFake: AccountSettingsStorePort {
    var savedSettings: [String: AccountSettings]
    private(set) var loadCount = 0

    /// 初期設定辞書を指定して生成します。
    ///
    /// 責務: アカウントごとの初期設定をテストへ注入します。
    init(savedSettings: [String: AccountSettings]) {
        self.savedSettings = savedSettings
    }

    /// 指定アカウントの設定を読み込みます。
    ///
    /// 責務: 読込回数を加算し保存済み設定を返します。
    func load(for accountIdentifier: String) -> AccountSettings? {
        loadCount += 1
        return savedSettings[accountIdentifier]
    }

    /// 指定アカウントの設定を保存します。
    ///
    /// 責務: メモリ辞書へ設定値を反映します。
    func save(_ settings: AccountSettings, for accountIdentifier: String) {
        savedSettings[accountIdentifier] = settings
    }

    /// 設定変更監視を開始します（テスト用スタブ）。
    func startObserving(for _: String, receive _: @escaping (AccountSettings) -> Void) {}
    /// 設定変更監視を停止します（テスト用スタブ）。
    func stopObserving() {}
}

/// 同期読込回数を記録する整備リモートFakeです。
@MainActor
final class CountingMaintenanceRemoteFake: MaintenanceRemoteStore {
    var storedRecords: [MaintenanceRecord] = []
    private(set) var fetchCount = 0

    /// カタログを取得します。
    ///
    /// 責務: 取得回数を加算し保持中の記録を返します。
    func fetchCatalog(for _: String) async throws -> MaintenanceRemoteCatalogSnapshot {
        fetchCount += 1
        return MaintenanceRemoteCatalogSnapshot(records: storedRecords, changeTag: nil)
    }

    /// カタログを保存します。
    ///
    /// 責務: メモリ上の保持記録を更新します。
    func saveCatalog(_ records: [MaintenanceRecord], expectedChangeTag _: String?, for _: String) async throws {
        storedRecords = records
    }
}

/// アカウントスコープ結合テスト用のポーリングプリセット保存ポート最小スタブです。
nonisolated final class AccountScopePollingPresetPortStub: OBDPollingPresetPreferencePort, @unchecked Sendable {
    /// 保存値を保護するロックです。
    private let lock = NSLock()
    /// 現在の保存値です。
    private var stored: OBDPollingPreset

    /// 初期値を指定して生成します。
    ///
    /// 責務: 指定した初期プリセットを保持するスタブを構築します。
    init(initial: OBDPollingPreset = .standard) {
        stored = initial
    }

    /// 現在のプリセットを読み込みます。
    ///
    /// 責務: 保持中のプリセットを返します。
    func load() -> OBDPollingPreset {
        lock.withLock { stored }
    }

    /// プリセットを保存します。
    ///
    /// 責務: 保持中のプリセットを置き換えます。
    func save(_ preset: OBDPollingPreset) {
        lock.withLock { stored = preset }
    }

    /// 保存済みプリセットを削除し既定値へ戻します。
    ///
    /// 責務: 保持中のプリセットを `.standard` へ戻します。
    func remove() {
        lock.withLock { stored = .standard }
    }
}
