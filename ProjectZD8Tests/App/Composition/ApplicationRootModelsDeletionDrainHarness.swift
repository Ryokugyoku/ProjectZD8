import Foundation
import GRDB
@testable import ProjectZD8
import ZD8Domain

/// 削除ドレイン結合テスト用のモデル束と観測対象をまとめるハーネスです。
@MainActor
final class ApplicationRootModelsDeletionDrainHarness {
    /// テスト対象のスコープドライバーです。
    var driver: AccountScopeDriver!
    /// 共有の排他コーディネータです。
    let coordinator = LogHistoryCloudSynchronizationCoordinator()
    /// 検証対象のルートモデル一式です。
    let models: ApplicationRootModels
    /// 認証セッションモデルです。
    let authentication: AuthenticationSessionModel
    /// PID継続取得モデルのフィクスチャです。
    let liveTelemetryFixture = LiveTelemetryModelFixture(catalog: LiveTelemetryTestDefinitions.standard([0x0C]))
    /// 位置記録ユースケースのテスト土台です。
    let locationHarness = SessionLocationRecordingUseCaseHarness(
        isRecordingEnabled: false,
        permission: .init(level: .denied, isPreciseAccuracy: false),
        isForeground: true
    )
    /// 交通規制設定モデルのハーネスです。
    let roadRegulationHarness: RoadRegulationSettingsModelHarness
    /// エンジン停止判定時間モデルです。
    let vehicleOffDelay: VehicleOffDetectionDelayModel
    /// OBD ポーリングプリセット設定モデルです。
    let pollingPreset: OBDPollingPresetModel
    /// 自動アップロード要求を受けたセッション識別子の記録箱です。
    private let uploadRecorder = DrainUploadRecorder()

    /// 記録された自動アップロード要求セッション識別子一覧です。
    var uploadedSessionIDs: [ConnectionSessionID] { uploadRecorder.sessionIDs }

    /// すべての依存を組み立ててハーネスを生成します。
    ///
    /// 責務: 本番ストレージへ触れず `ApplicationRootModels` と認証モデルを構成します。
    init(
        initialAuthState: AuthenticationState,
        storedAccountSettings: [String: AccountSettings],
        analysisWorkspace: AnalysisWorkspaceModel? = nil,
        beginPlatformDrain: @escaping @MainActor () -> Void,
        waitForPlatformDrain: @escaping @MainActor () async -> Void,
        resumePlatformTransfers: @escaping @MainActor () -> Void,
        onFetchDeletedSessionIDs: @escaping @MainActor () -> Void,
        cancelAnalysisWorkspaceWork: @escaping @MainActor () -> Void = {},
        waitForAnalysisWorkspaceDrain: @escaping @MainActor () async -> Void = {}
    ) throws {
        roadRegulationHarness = try RoadRegulationSettingsModelHarness()
        let delayPort = VehicleOffDetectionDelayPreferencePortFake(initial: .seconds30)
        vehicleOffDelay = VehicleOffDetectionDelayModel(
            preference: VehicleOffDetectionDelayPreferenceUseCase(preferencePort: delayPort)
        )
        pollingPreset = OBDPollingPresetModel(
            preference: OBDPollingPresetPreferenceUseCase(preferencePort: DrainPollingPresetPortStub())
        )
        let auth = Self.makeAuthentication(initialState: initialAuthState)
        authentication = auth
        models = try Self.makeModels(
            authentication: auth,
            storedAccountSettings: storedAccountSettings,
            analysisWorkspace: analysisWorkspace,
            liveTelemetry: liveTelemetryFixture.model,
            locationUseCase: locationHarness.useCase,
            roadRegulationModel: roadRegulationHarness.makeModel(),
            coordinator: coordinator,
            uploadRecorder: uploadRecorder,
            beginPlatformDrain: beginPlatformDrain,
            waitForPlatformDrain: waitForPlatformDrain,
            resumePlatformTransfers: resumePlatformTransfers,
            onFetchDeletedSessionIDs: onFetchDeletedSessionIDs,
            cancelAnalysisWorkspaceWork: cancelAnalysisWorkspaceWork,
            waitForAnalysisWorkspaceDrain: waitForAnalysisWorkspaceDrain
        )
    }

    /// テスト用認証セッションモデルを生成します。
    ///
    /// 責務: 削除ドレイン接続先となる認証モデルを組み立てます。
    private static func makeAuthentication(initialState: AuthenticationState) -> AuthenticationSessionModel {
        let dataEraser = AuthenticationModelAccountDataEraserFake()
        let revocation = AuthenticationModelSessionRevocationPortFake()
        let authStore = AuthenticationModelSessionStorePortFake()
        let authorization = AuthenticationModelAuthorizationPortFake()
        return AuthenticationSessionModel(
            state: initialState,
            restoreSession: RestoreAuthenticationSessionUseCase(authorizationPort: authorization, sessionStore: authStore),
            signInWithApple: SignInWithAppleUseCase(authorizationPort: authorization, sessionStore: authStore),
            deleteAccount: DeleteAccountUseCase(
                sessionRevocation: revocation,
                cloudErasers: AccountCloudDataErasers(
                    sessionTransfers: ConnectionSessionTransferRepositoryFake(),
                    vehicleDataEraser: AuthenticationModelVehicleDataEraserFake(),
                    maintenanceDataEraser: AuthenticationModelMaintenanceDataEraserFake()
                ),
                dataEraser: dataEraser,
                sessionStore: authStore
            ),
            remoteAccountLogout: RemoteAccountLogoutUseCase(dataEraser: dataEraser, sessionStore: authStore),
            sessionRevocation: revocation
        )
    }

    /// `ApplicationRootModels` 一式を生成します。
    ///
    /// 責務: 共有コーディネータとプラットフォームドレイン境界を接続した共通モデル群を構築します。
    private static func makeModels(
        authentication: AuthenticationSessionModel,
        storedAccountSettings: [String: AccountSettings],
        analysisWorkspace: AnalysisWorkspaceModel?,
        liveTelemetry: LiveTelemetryModel,
        locationUseCase: SessionLocationRecordingUseCase,
        roadRegulationModel: RoadRegulationSettingsModel,
        coordinator: LogHistoryCloudSynchronizationCoordinator,
        uploadRecorder: DrainUploadRecorder,
        beginPlatformDrain: @escaping @MainActor () -> Void,
        waitForPlatformDrain: @escaping @MainActor () async -> Void,
        resumePlatformTransfers: @escaping @MainActor () -> Void,
        onFetchDeletedSessionIDs: @escaping @MainActor () -> Void,
        cancelAnalysisWorkspaceWork: @escaping @MainActor () -> Void,
        waitForAnalysisWorkspaceDrain: @escaping @MainActor () async -> Void
    ) throws -> ApplicationRootModels {
        let sessionRepository = ReadCountingConnectionSessionRepositoryFake()
        let sessionLogRepo = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let lifecycle = ConnectionSessionLifecycleModel(
            repository: sessionRepository,
            endedSessionUploadRequested: { uploadRecorder.sessionIDs.append($0.id) }
        )
        let locAuth = LocationAuthorizationFake(currentPermission: .init(level: .denied, isPreciseAccuracy: false))
        let locationDriver = SessionLocationRecordingDriver(
            useCase: locationUseCase,
            lifecycle: lifecycle,
            authorization: locAuth,
            settings: RouteRecordingSettingsModel(
                preference: RouteRecordingPreferenceUseCase(
                    preferencePort: RouteRecordingPreferenceStoreFake(isEnabled: false)
                ),
                authorization: locAuth
            )
        )
        return ApplicationRootModels(
            authentication: authentication,
            accountSettings: AccountSettingsModel(
                settings: AccountSettings(),
                useCase: AccountSettingsUseCase(store: DrainAccountSettingsStoreFake(savedSettings: storedAccountSettings))
            ),
            vehicleManagement: makeVehicleModel(sessionRepository: sessionRepository),
            maintenance: makeMaintenanceModel(),
            liveTelemetry: liveTelemetry,
            connectionSessionLifecycle: lifecycle,
            connectionHistory: makeHistoryModel(coordinator: coordinator, onFetchDeletedSessionIDs: onFetchDeletedSessionIDs),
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
            vehicleConditionSummary: nil,
            analysisWorkspace: analysisWorkspace,
            drivingRouteDetail: DrivingRouteDetailModelHarness().model,
            routeAnalysis: RouteAnalysisModelHarness().model,
            sessionLocationRecording: locationDriver,
            roadRegulationSettings: roadRegulationModel,
            sessionRoadRegulationReview: SessionRoadRegulationReviewModelHarness().model,
            logHistorySynchronizationCoordinator: coordinator,
            beginPlatformBackgroundTransferDrain: beginPlatformDrain,
            waitForPlatformBackgroundTransferDrain: waitForPlatformDrain,
            resumePlatformBackgroundTransfers: resumePlatformTransfers,
            cancelAnalysisWorkspaceWork: cancelAnalysisWorkspaceWork,
            waitForAnalysisWorkspaceDrain: waitForAnalysisWorkspaceDrain
        )
    }

    /// 車両管理モデルを生成します。
    ///
    /// 責務: テスト用リポジトリを接続した `VehicleManagementModel` を返します。
    private static func makeVehicleModel(
        sessionRepository: ReadCountingConnectionSessionRepositoryFake
    ) -> VehicleManagementModel {
        let snapshot = VehicleIdentificationSnapshot(
            vin: "JF1ZD8A11P9000001",
            fields: [],
            observedAt: Date(timeIntervalSince1970: 0)
        )
        return VehicleManagementModel(
            state: VehicleManagementState(),
            repository: AccountScopedVehicleRepositoryFake(),
            identifyForConnection: IdentifyVehicleForConnectionUseCase(
                identification: ScriptedVehicleIdentificationPort(result: .success(snapshot))
            ),
            photoImporter: ObservedVINRegistrationPhotoImportStub(),
            loadVehicleActivitySummaries: LoadVehicleActivitySummariesUseCase(repository: sessionRepository)
        )
    }

    /// 整備モデルを生成します。
    ///
    /// 責務: 空のインメモリ整備リポジトリを持つ `MaintenanceModel` を返します。
    private static func makeMaintenanceModel() -> MaintenanceModel {
        let repo = MaintenanceModelRepositoryFake(records: [])
        return MaintenanceModel(
            state: MaintenanceState(),
            repository: repo,
            synchronize: SynchronizeMaintenanceRecordsUseCase(
                localRepository: repo,
                remoteStore: DrainMaintenanceRemoteFake(),
                photoStore: MaintenancePhotoRemoteStoreFake()
            ),
            photoImporter: MaintenanceModelPhotoImporterFake(),
            catalog: MaintenanceTestFixtures.catalog(),
            now: { MaintenanceModelHarness.now },
            calendar: MaintenanceTestFixtures.calendar
        )
    }

    /// 接続履歴モデルを生成します。
    ///
    /// 責務: 共有コーディネータと同期コールバック付きの `ConnectionHistoryModel` を返します。
    private static func makeHistoryModel(
        coordinator: LogHistoryCloudSynchronizationCoordinator,
        onFetchDeletedSessionIDs: @escaping @MainActor () -> Void
    ) -> ConnectionHistoryModel {
        let storage = ConnectionHistoryQueueTestStorageFake(sessions: [])
        let transfer = DrainTransferRepositoryFake(onFetchDeletedSessionIDs: onFetchDeletedSessionIDs)
        return ConnectionHistoryModel(
            repository: storage,
            synchronizeSessions: SynchronizeConnectionSessionsUseCase(
                sessionRepository: storage,
                rawLogRepository: storage,
                sessionErasureRepository: storage,
                transferRepository: transfer,
                role: .iPhone
            ),
            synchronizationCoordinator: coordinator
        )
    }
}

/// セッション終了時のアップロード要求を記録する箱です。
@MainActor
private final class DrainUploadRecorder {
    /// 記録されたセッション識別子一覧です。
    var sessionIDs: [ConnectionSessionID] = []
}

/// 同期の削除マーカー照会タイミングを記録する転送 Fake です。
@MainActor
private final class DrainTransferRepositoryFake: ConnectionSessionTransferRepository {
    /// `deletedSessionIDs` 呼出時に実行する記録処理です。
    private let onFetchDeletedSessionIDs: @MainActor () -> Void

    /// 記録処理を指定して生成します。
    ///
    /// 責務: 同期開始観測用のコールバックを固定します。
    init(onFetchDeletedSessionIDs: @escaping @MainActor () -> Void) {
        self.onFetchDeletedSessionIDs = onFetchDeletedSessionIDs
    }

    /// テスト対象外のアップロードへ固定文字列を返します。
    ///
    /// 責務: プロトコル準拠のための固定応答です。
    func upload(_: ConnectionSessionTransferPackage, for _: String) async throws -> String { "digest" }

    /// テスト対象外の転送一覧へ空配列を返します。
    ///
    /// 責務: プロトコル準拠のための空応答です。
    func downloadTransfers(for _: String) async throws -> [VerifiedConnectionSessionTransfer] { [] }

    /// テスト対象外の受領証公開を無操作で受理します。
    ///
    /// 責務: プロトコル準拠のための空実装です。
    func publishMacReceipt(
        _: ConnectionSessionMacImportReceipt,
        sessionID _: ConnectionSessionID,
        for _: String
    ) async throws {}

    /// テスト対象外の受領証取得へ空配列を返します。
    ///
    /// 責務: プロトコル準拠のための空応答です。
    func downloadMacReceipts(
        for _: String
    ) async throws -> [(ConnectionSessionID, ConnectionSessionMacImportReceipt)] { [] }

    /// 削除マーカー照会の呼出を記録して空集合を返します。
    ///
    /// 責務: 同期処理が共有コーディネータ内へ到達した時刻を記録します。
    func deletedSessionIDs(for _: String) async throws -> Set<ConnectionSessionID> {
        onFetchDeletedSessionIDs()
        return []
    }

    /// テスト対象外の削除を無操作で受理します。
    ///
    /// 責務: プロトコル準拠のための空実装です。
    func deleteSession(_: ConnectionSessionID, for _: String) async throws {}

    /// テスト対象外の全削除を無操作で受理します。
    ///
    /// 責務: プロトコル準拠のための空実装です。
    func deleteAll(for _: String) async throws {}
}

/// 削除ドレイン結合テスト用のポーリングプリセット保存ポート最小スタブです。
private nonisolated final class DrainPollingPresetPortStub: OBDPollingPresetPreferencePort, @unchecked Sendable {
    /// 保存済みの既定プリセットを返します。
    ///
    /// 責務: プロトコル準拠のための固定応答です。
    func load() -> OBDPollingPreset { .standard }
    /// 保存を無操作で受理します。
    ///
    /// 責務: プロトコル準拠のための空実装です。
    func save(_: OBDPollingPreset) {}
    /// 削除を無操作で受理します。
    ///
    /// 責務: プロトコル準拠のための空実装です。
    func remove() {}
}
