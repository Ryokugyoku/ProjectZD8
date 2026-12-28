import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ApplicationRootModels` の `A → B` 直接アカウント遷移における `automaticUploadEnabled` 保護と単発同期を検証します。
@MainActor
final class ApplicationRootModelsDirectSwitchSyncTests: XCTestCase {
    /// `A → B` 直接遷移時に B の設定値（`true`/`false`）が正しく適用され、2 連続同期が起きないことを検証します。
    ///
    /// 責務: A で `automaticUploadEnabled == true` の状態から B（`true` および `false`）へ直接遷移しても
    /// 設定漏洩や二重同期が起きず、B が `true` のときのみ未送信セッションが自動送信されることを確認します。
    func testDirectAccountSwitchPreservesTargetAccountAutomaticUploadAndTriggersSingleSync() async throws {
        let pendingB = makeEndedSession(account: "user-b")
        let pendingC = makeEndedSession(account: "user-c")
        let storage = StopReviewSyncLocalFake(sessions: [pendingB, pendingC])
        let transfer = StopReviewSyncTransferFake()
        let settingsStore = DirectSwitchAccountSettingsStoreFake(saved: [
            "user-a": AccountSettings(automaticSessionUploadEnabled: true),
            "user-b": AccountSettings(automaticSessionUploadEnabled: true),
            "user-c": AccountSettings(automaticSessionUploadEnabled: false)
        ])

        let harness = try makeModelsHarness(
            settingsStore: settingsStore,
            storage: storage,
            transfer: transfer
        )
        let targets = harness.models.makeAccountScopeTargets(
            vehicleOffDelay: harness.vehicleOffDelay,
            pollingPreset: harness.pollingPreset,
            resetPlatformSettings: {}
        )

        // 1. A 有効化（automaticUpload == true）
        targets.activateAccount("user-a")
        await waitUntilSyncFinished(harness.models.connectionHistory)
        XCTAssertTrue(harness.models.connectionHistory.state.automaticUploadEnabled)
        XCTAssertEqual(transfer.deletedQueryAccounts, ["user-a"])

        // 2. A → B 直接遷移（B も automaticUpload == true: リセットされず 1 回だけ同期）
        targets.activateAccount("user-b")
        await waitUntilSyncFinished(harness.models.connectionHistory)
        XCTAssertTrue(harness.models.connectionHistory.state.automaticUploadEnabled)
        XCTAssertEqual(transfer.deletedQueryAccounts, ["user-a", "user-b"])
        XCTAssertEqual(transfer.uploadedSessionIDs, [pendingB.id])

        // 3. B → C 直接遷移（C は automaticUpload == false: B の true が漏洩せず 1 回だけ同期）
        targets.activateAccount("user-c")
        await waitUntilSyncFinished(harness.models.connectionHistory)
        XCTAssertFalse(harness.models.connectionHistory.state.automaticUploadEnabled)
        XCTAssertEqual(transfer.deletedQueryAccounts, ["user-a", "user-b", "user-c"])
        XCTAssertEqual(transfer.uploadedSessionIDs, [pendingB.id])

        harness.locationHarness.tearDown()
        harness.roadRegulationHarness.tearDown()
    }

    private func makeModelsHarness(
        settingsStore: DirectSwitchAccountSettingsStoreFake,
        storage: StopReviewSyncLocalFake,
        transfer: StopReviewSyncTransferFake
    ) throws -> (
        models: ApplicationRootModels,
        vehicleOffDelay: VehicleOffDetectionDelayModel,
        pollingPreset: OBDPollingPresetModel,
        locationHarness: SessionLocationRecordingUseCaseHarness,
        roadRegulationHarness: RoadRegulationSettingsModelHarness
    ) {
        let queue = try DatabaseQueue()
        let grdbRepo = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let syncUseCase = SynchronizeConnectionSessionsUseCase(
            sessionRepository: storage,
            rawLogRepository: storage,
            sessionErasureRepository: storage,
            transferRepository: transfer,
            role: .iPhone
        )
        let history = ConnectionHistoryModel(repository: storage, synchronizeSessions: syncUseCase)
        let lifecycle = ConnectionSessionLifecycleModel(repository: storage)
        let locationHarness = SessionLocationRecordingUseCaseHarness(
            isRecordingEnabled: false,
            permission: .init(level: .denied, isPreciseAccuracy: false),
            isForeground: true
        )
        let roadRegulationHarness = try RoadRegulationSettingsModelHarness()
        let models = buildApplicationRootModels(
            grdbRepo: grdbRepo,
            settingsStore: settingsStore,
            lifecycle: lifecycle,
            history: history,
            locationDriver: makeLocationDriver(harness: locationHarness, lifecycle: lifecycle),
            roadRegulationModel: roadRegulationHarness.makeModel()
        )
        let delay = VehicleOffDetectionDelayModel(
            preference: VehicleOffDetectionDelayPreferenceUseCase(
                preferencePort: VehicleOffDetectionDelayPreferencePortFake(initial: .seconds30)
            )
        )
        let pollingPreset = OBDPollingPresetModel(
            preference: OBDPollingPresetPreferenceUseCase(
                preferencePort: DirectSwitchPollingPresetPortStub()
            )
        )
        return (models, delay, pollingPreset, locationHarness, roadRegulationHarness)
    }

    private func buildApplicationRootModels(
        grdbRepo: GRDBConnectionSessionRepository,
        settingsStore: DirectSwitchAccountSettingsStoreFake,
        lifecycle: ConnectionSessionLifecycleModel,
        history: ConnectionHistoryModel,
        locationDriver: SessionLocationRecordingDriver,
        roadRegulationModel: RoadRegulationSettingsModel
    ) -> ApplicationRootModels {
        let maintenanceRepo = MaintenanceModelRepositoryFake()
        let maintenance = MaintenanceModel(
            state: MaintenanceState(),
            repository: maintenanceRepo,
            synchronize: SynchronizeMaintenanceRecordsUseCase(
                localRepository: maintenanceRepo,
                remoteStore: DirectSwitchMaintenanceRemoteFake(),
                photoStore: MaintenancePhotoRemoteStoreFake()
            ),
            photoImporter: MaintenanceModelPhotoImporterFake(),
            catalog: MaintenanceTestFixtures.catalog(),
            now: { MaintenanceModelHarness.now },
            calendar: MaintenanceTestFixtures.calendar
        )
        return ApplicationRootModels(
            authentication: makeAuthModel(),
            accountSettings: AccountSettingsModel(
                settings: AccountSettings(),
                useCase: AccountSettingsUseCase(store: settingsStore)
            ),
            vehicleManagement: VehicleManagementModel(
                state: VehicleManagementState(),
                repository: AccountScopedVehicleRepositoryFake(),
                identifyForConnection: IdentifyVehicleForConnectionUseCase(identification: DemoVehicleIdentificationAdapter()),
                photoImporter: ObservedVINRegistrationPhotoImportStub()
            ),
            maintenance: maintenance,
            liveTelemetry: LiveTelemetryModelFixture(catalog: LiveTelemetryTestDefinitions.standard([0x0C])).model,
            connectionSessionLifecycle: lifecycle,
            connectionHistory: history,
            sessionLogAnalysis: SessionLogAnalysisModel(
                state: .init(),
                decodeTimeline: DecodeSessionLogTimelineUseCase(
                    rawLogRepository: grdbRepo,
                    definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: [])
                ),
                prepareRawLog: PrepareConnectionSessionRawLogUseCase(
                    sessionRepository: grdbRepo,
                    rawLogRepository: grdbRepo,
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

    private func makeLocationDriver(
        harness: SessionLocationRecordingUseCaseHarness,
        lifecycle: ConnectionSessionLifecycleModel
    ) -> SessionLocationRecordingDriver {
        let locAuth = LocationAuthorizationFake(currentPermission: .init(level: .denied, isPreciseAccuracy: false))
        return SessionLocationRecordingDriver(
            useCase: harness.useCase,
            lifecycle: lifecycle,
            authorization: locAuth,
            settings: RouteRecordingSettingsModel(
                preference: RouteRecordingPreferenceUseCase(
                    preferencePort: RouteRecordingPreferenceStoreFake(isEnabled: false)
                ),
                authorization: locAuth
            )
        )
    }

    private func makeAuthModel() -> AuthenticationSessionModel {
        let authPort = AuthenticationModelAuthorizationPortFake()
        let storePort = AuthenticationModelSessionStorePortFake()
        let revocation = AuthenticationModelSessionRevocationPortFake()
        let eraser = AuthenticationModelAccountDataEraserFake()
        return AuthenticationSessionModel(
            state: AuthenticationState(phase: .signedOut),
            restoreSession: RestoreAuthenticationSessionUseCase(authorizationPort: authPort, sessionStore: storePort),
            signInWithApple: SignInWithAppleUseCase(authorizationPort: authPort, sessionStore: storePort),
            deleteAccount: DeleteAccountUseCase(
                sessionRevocation: revocation,
                cloudErasers: AccountCloudDataErasers(
                    sessionTransfers: ConnectionSessionTransferRepositoryFake(),
                    vehicleDataEraser: AuthenticationModelVehicleDataEraserFake(),
                    maintenanceDataEraser: AuthenticationModelMaintenanceDataEraserFake()
                ),
                dataEraser: eraser,
                sessionStore: storePort
            ),
            remoteAccountLogout: RemoteAccountLogoutUseCase(dataEraser: eraser, sessionStore: storePort),
            sessionRevocation: revocation
        )
    }

    private func makeEndedSession(account: String) -> ConnectionSession {
        var session = ConnectionSession(accountIdentifier: account, startedAt: Date(timeIntervalSince1970: 100))
        session.endedAt = Date(timeIntervalSince1970: 200)
        session.endReason = .userDisconnected
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 1,
            byteCount: 1,
            localState: .available,
            cloudState: .notUploaded,
            manifestDigest: nil,
            macImportReceipt: nil,
            lastAccessedAt: nil
        )
        return session
    }

    private func waitUntilSyncFinished(_ history: ConnectionHistoryModel) async {
        await LocationRecordingBoundedWaiter.waitUntil("履歴同期完了") {
            history.syncTask == nil && history.state.syncPhase != .syncing
        }
        await LocationRecordingBoundedWaiter.settle(polls: 5)
    }
}

@MainActor
private final class DirectSwitchAccountSettingsStoreFake: AccountSettingsStorePort {
    var saved: [String: AccountSettings]
    init(saved: [String: AccountSettings]) { self.saved = saved }
    func load(for accountIdentifier: String) -> AccountSettings? { saved[accountIdentifier] }
    func save(_ settings: AccountSettings, for accountIdentifier: String) { saved[accountIdentifier] = settings }
    func startObserving(for _: String, receive _: @escaping (AccountSettings) -> Void) {}
    func stopObserving() {}
}

@MainActor
private final class DirectSwitchMaintenanceRemoteFake: MaintenanceRemoteStore {
    func fetchCatalog(for _: String) async throws -> MaintenanceRemoteCatalogSnapshot {
        MaintenanceRemoteCatalogSnapshot(records: [], changeTag: nil)
    }
    func saveCatalog(_: [MaintenanceRecord], expectedChangeTag _: String?, for _: String) async throws {}
}

/// 直接切替同期テスト用のポーリングプリセット保存ポート最小スタブです。
private nonisolated final class DirectSwitchPollingPresetPortStub: OBDPollingPresetPreferencePort, @unchecked Sendable {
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
