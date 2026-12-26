import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `PIDExplorerComposition`・`PIDExplorerOutboxDrainController`・`AccountDeletionAcquisitionDrain` の配線とフォールバックを検証します。
@MainActor
final class PIDExplorerCompositionTests: XCTestCase {
    private enum StubError: Error, Equatable {
        case databaseOpenFailed
    }

    private static let account = "account-pid-composition"
    private static let endpoint = OBDConnectionEndpoint(transport: .serial, systemIdentifier: "/dev/cu.pid-composition", displayName: "OBDLink EX")

    /// 製品DBが開けない場合、3種の探索系 Repository が診断を1件ずつ記録して `Unavailable*` を返し、全操作が失敗することを検証します。
    ///
    /// 責務: DB 障害の隠蔽禁止と `sha256Hex` の決定論的ダイジェスト算出を確認します。
    func testRepositoriesFallbackToUnavailableWhenDatabaseCannotOpenAndSha256HexMatchesSpec() async {
        let spy = ProductDatabasePreparationDiagnosticsSpy()
        let factory = ProductDatabaseRepositoryFactory(diagnostics: spy)
        let failingDB = ApplicationDatabaseConnection(openDatabaseQueue: { throw StubError.databaseOpenFailed })

        let customRepo = PIDExplorerComposition.makeCustomOBDPIDDefinitionRepository(database: failingDB, repositoryFactory: factory)
        let snapshotRepo = PIDExplorerComposition.makePIDDiscoverySnapshotRepository(database: failingDB, repositoryFactory: factory)
        let cacheRepo = PIDExplorerComposition.makeCommunityPIDCacheRepository(database: failingDB, repositoryFactory: factory)

        XCTAssertTrue(customRepo is UnavailableCustomOBDPIDDefinitionRepository)
        XCTAssertTrue(snapshotRepo is UnavailablePIDDiscoverySnapshotRepository)
        XCTAssertTrue(cacheRepo is UnavailableCommunityPIDCacheRepository)
        XCTAssertEqual(spy.entries.map(\.storage), [.obdPIDDefinitions, .obdPIDDefinitions, .obdPIDDefinitions])
        XCTAssertThrowsError(try customRepo.activeDefinitions(for: Self.account))
        XCTAssertThrowsError(try snapshotRepo.candidates(for: Self.account, vehicleID: VehicleID()))
        XCTAssertThrowsError(try cacheRepo.pendingOutboxEntries(for: Self.account))
        XCTAssertEqual(PIDExplorerComposition.sha256Hex("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    /// `makeFallbackModel()` が `Unavailable*` 境界で組み立てられ、探索開始を拒否しエラーを隠蔽しないことを検証します。
    ///
    /// 責務: 未初期化フォールバックモデルが `canStartDiscovery() == false` かつ永続化・同期失敗を正しく伝播することを確認します。
    func testMakeFallbackModelUsesUnavailableBoundariesAndRejectsStartDiscovery() async {
        let fallback = PIDExplorerComposition.makeFallbackModel()
        let vehicleID = VehicleID()
        XCTAssertFalse(fallback.canStartDiscovery())

        fallback.send(.accountIdentifierChanged(Self.account))
        fallback.send(.vehicleContextChanged(vehicleID: vehicleID, modelCode: "ZD8"))
        XCTAssertEqual(fallback.state.inlineErrorKey, "pid_explorer.error.load_failed")

        fallback.send(.endpointChanged(Self.endpoint))
        fallback.send(.toggleSamplingTarget(PIDDiscoverySamplingTarget(service: 0x22, pid: 0x1029, header: 0x7B0)))
        fallback.send(.startDiscovery)
        XCTAssertEqual(fallback.state.inlineErrorKey, "pid_explorer.error.adapter_busy")
        XCTAssertFalse(fallback.isPIDDiscoveryActive)

        var draft = PIDExplorerState.FormulaDraft(vehicleID: vehicleID, vehicleModelCode: "ZD8")
        draft.pidText = "1029"; draft.headerText = "7B0"; draft.displayName = "Oil Temp"
        draft.requiredByteCount = 1; draft.formula = "A - 40"; draft.unit = "°C"; draft.isDirty = true
        fallback.send(.updateDraft(draft))
        fallback.send(.saveCustomPID(asDraft: false))
        XCTAssertEqual(fallback.state.inlineErrorKey, "pid_explorer.error.save_failed")

        do { _ = try await fallback.synchronizeCommunityPID?.flushOutbox(for: Self.account); XCTFail("flushOutbox must throw") } catch {}
        do {
            _ = try await fallback.synchronizeCommunityPID?.loadSubmissions(forVehicleModelCode: "ZD8", accountIdentifier: Self.account, forceRefresh: true)
            XCTFail("loadSubmissions must throw")
        } catch {}
        do {
            _ = try await fallback.sessionHexPort?.extractExperimentalRawHex(
                sessionID: ConnectionSessionID(), accountIdentifier: Self.account, vehicleModelCode: "ZD8"
            )
            XCTFail("extractExperimentalRawHex must throw")
        } catch {}
    }

    /// `makeRootExplorer` が単一の実 `PIDExplorerModel` を返し、実 GRDB 永続化と `LiveTelemetry`/`VehicleManagement` 双方向排他を結ぶことを検証します。
    ///
    /// 責務: `ApplicationRootModels` へ単一実インスタンスが注入され、排他取得・解放・ドレイン停止が機能することを確認します。
    func testMakeRootExplorerWiresSingleRealInstanceAndBidirectionalExclusivity() async throws {
        let queue = try DatabaseQueue()
        let database = ApplicationDatabaseConnection(openDatabaseQueue: { queue })
        let sessionStorage = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let vehicleID = VehicleID()
        let telemetryFixture = LiveTelemetryModelFixture(catalog: LiveTelemetryTestDefinitions.standard([0x0C]))
        let vehicleRepo = AccountScopedVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount[Self.account] = [VehicleProfile(id: vehicleID, vin: "JF1ZD8A11P9000001", name: "BRZ", modelCode: "ZD8")]
        let vehicleManagement = try await makeVehicleManagementModel(vehicleRepo: vehicleRepo)
        var extraGateAllowed = true
        let transport = GatedDiscoveryTransportStub()

        let wiring = PIDExplorerComposition.makeRootExplorer(
            liveTelemetry: telemetryFixture.model, vehicleManagement: vehicleManagement,
            database: database, sessionStorage: sessionStorage,
            definitionRepository: StubOBDPIDDefinitionRepository(definitions: []), vehicleRepository: vehicleRepo,
            localeProvider: { Locale(identifier: "ja_JP") }, makeTransport: { _ in transport },
            additionalCanStartDiscovery: { extraGateAllowed }
        )
        let models = try makeRootModels(
            liveTelemetry: telemetryFixture.model, vehicleManagement: vehicleManagement, sessionStorage: sessionStorage, pidExplorer: wiring.model
        )
        wiring.connectAccountDeletionDrain(models)
        addTeardownBlock { @MainActor in await wiring.model.stopDiscoveryAndWait(); await telemetryFixture.tearDown() }

        XCTAssertTrue(models.pidExplorer === wiring.model)
        saveCustomOilTempPID(on: models.pidExplorer, account: Self.account, vehicleID: vehicleID)
        XCTAssertNil(models.pidExplorer.state.inlineErrorKey)
        XCTAssertEqual(try GRDBCustomOBDPIDDefinitionRepository(databaseQueue: queue).activeDefinitions(for: Self.account).count, 1)

        models.pidExplorer.send(.endpointChanged(Self.endpoint))
        models.pidExplorer.send(.toggleSamplingTarget(PIDDiscoverySamplingTarget(service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8)))

        telemetryFixture.start()
        models.pidExplorer.send(.startDiscovery)
        XCTAssertEqual(models.pidExplorer.state.inlineErrorKey, "pid_explorer.error.adapter_busy")
        XCTAssertFalse(models.pidExplorer.isPIDDiscoveryActive)
        telemetryFixture.model.send(.stopRequested)
        await telemetryFixture.tearDown()
        try await BLEBoundedWaiter.waitUntil("LiveTelemetry停止待機") { !telemetryFixture.model.state.isConnectionActive }

        extraGateAllowed = false
        models.pidExplorer.send(.startDiscovery)
        XCTAssertEqual(models.pidExplorer.state.inlineErrorKey, "pid_explorer.error.adapter_busy")
        extraGateAllowed = true
        XCTAssertFalse(telemetryFixture.model.state.isConnectionActive)

        models.pidExplorer.send(.startDiscovery)
        XCTAssertNil(models.pidExplorer.state.inlineErrorKey)
        try await BLEBoundedWaiter.waitUntil("探索候補取得待機") {
            models.pidExplorer.isPIDDiscoveryActive && !models.pidExplorer.state.candidates.isEmpty
        }
        XCTAssertTrue(vehicleManagement.isPIDDiscoveryActive())
        XCTAssertTrue(vehicleManagement.isPIDDiscoveryOccupancyOwner)

        await vehicleManagement.cancelPIDDiscoveryAndWait()
        XCTAssertFalse(models.pidExplorer.isPIDDiscoveryActive)
        XCTAssertFalse(vehicleManagement.isPIDDiscoveryActive())
        XCTAssertFalse(vehicleManagement.isPIDDiscoveryOccupancyOwner)
    }

    /// `PIDExplorerOutboxDrainController` が通常委譲・停止拒否・進行中キャンセルと完了待機・再開復帰を行うことを検証します。
    ///
    /// 責務: `suspendAndDrain()` がインフライト遠隔操作のキャンセルと 0 件完了まで待機することを確認します。
    func testOutboxDrainControllerCancelsInFlightWaitsUntilIdleAndResumes() async throws {
        let queue = try DatabaseQueue()
        let database = ApplicationDatabaseConnection(openDatabaseQueue: { queue })
        let sessionStorage = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let remoteSpy = ControllableCommunityRemoteSpy()
        let controller = PIDExplorerOutboxDrainController()

        let model = PIDExplorerComposition.makeModel(
            database: database, sessionStorage: sessionStorage,
            definitionRepository: StubOBDPIDDefinitionRepository(definitions: []), vehicleRepository: AccountScopedVehicleRepositoryFake(),
            makeTransport: { _ in GatedDiscoveryTransportStub() }, remotePortOverride: remoteSpy, outboxDrainController: controller
        )
        let syncUseCase = try XCTUnwrap(model.synchronizeCommunityPID)

        _ = try await syncUseCase.loadSubmissions(forVehicleModelCode: "ZD8", accountIdentifier: Self.account, forceRefresh: true)
        XCTAssertEqual(remoteSpy.fetchSubmissionsCallCount, 1)

        remoteSpy.holdUntilCancelled = true; remoteSpy.holdCleanupAfterCancel = true
        let inFlightTask = Task { @MainActor in
            try await syncUseCase.loadSubmissions(forVehicleModelCode: "ZD8", accountIdentifier: Self.account, forceRefresh: true)
        }
        try await BLEBoundedWaiter.waitUntil("インフライト開始待機") { remoteSpy.inFlightCount == 1 }

        var drainCompleted = false
        let drainTask = Task { @MainActor in await controller.suspendAndDrain(); drainCompleted = true }
        try await BLEBoundedWaiter.waitUntil("キャンセル伝播待機") { remoteSpy.wasCancelled }
        try await BLEBoundedWaiter.settle(polls: 10)
        XCTAssertFalse(drainCompleted, "インフライトの後片付け完了まで suspendAndDrain は待機する必要があります")

        remoteSpy.releaseCleanup()
        await drainTask.value
        XCTAssertTrue(drainCompleted); XCTAssertEqual(remoteSpy.inFlightCount, 0)
        do { _ = try await inFlightTask.value; XCTFail("停止されたインフライト呼び出しは CancellationError を投げる必要があります") }
        catch { XCTAssertTrue(error is CancellationError) }

        let callsBeforeSuspended = remoteSpy.fetchSubmissionsCallCount
        do {
            _ = try await syncUseCase.loadSubmissions(forVehicleModelCode: "ZD8", accountIdentifier: Self.account, forceRefresh: true)
            XCTFail("停止中の新規呼び出しは拒否される必要があります")
        } catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertEqual(remoteSpy.fetchSubmissionsCallCount, callsBeforeSuspended)

        controller.resume(); remoteSpy.holdUntilCancelled = false
        _ = try await syncUseCase.loadSubmissions(forVehicleModelCode: "ZD8", accountIdentifier: Self.account, forceRefresh: true)
        XCTAssertEqual(remoteSpy.fetchSubmissionsCallCount, callsBeforeSuspended + 1)
    }

    /// `AccountDeletionAcquisitionDrain` の探索停止→アウトボックス待機順序と `connectAccountDeletionDrain` の実配線を検証します。
    ///
    /// 責務: 削除時の停止順序・0引数 `connectAccountDeletionDrain()` による境界保持・失敗復帰時探索非再開を確認します。
    func testAccountDeletionDrainSequenceAndRootExplorerWiring() async throws {
        let telemetryFixture = LiveTelemetryModelFixture(catalog: LiveTelemetryTestDefinitions.standard([0x0C]))
        telemetryFixture.start()
        var events: [String] = []
        let drain = AccountDeletionAcquisitionDrain(
            liveTelemetry: telemetryFixture.model,
            suspendAutomaticUpload: { events.append("suspendAutoUpload") },
            drainBackgroundTransfers: { events.append("drainBg:\(telemetryFixture.model.state.isConnectionActive)") },
            resumeBackgroundTransfers: { events.append("resumeBg") },
            maximumPollCount: 1_000, pollInterval: .milliseconds(1), sleep: { _ in await Task.yield() },
            suspendCommunityPIDOutbox: { events.append("suspendOutbox") },
            stopPIDDiscovery: { events.append("stopDiscovery") },
            cancelCommunityPIDOutbox: { events.append("cancelOutbox:\(telemetryFixture.model.state.isConnectionActive)") },
            resumeCommunityPIDOutbox: { events.append("resumeOutbox") }
        )
        try await drain.endAcquisitionAndWaitUntilSaved()
        drain.resumeAfterDeletionFailure()
        XCTAssertEqual(events, ["suspendOutbox", "suspendAutoUpload", "stopDiscovery", "cancelOutbox:false", "drainBg:false", "resumeOutbox", "resumeBg"])
        telemetryFixture.model.send(.stopRequested)
        await telemetryFixture.tearDown()
        try await BLEBoundedWaiter.waitUntil("LiveTelemetry停止待機") { !telemetryFixture.model.state.isConnectionActive }

        let queue = try DatabaseQueue()
        let database = ApplicationDatabaseConnection(openDatabaseQueue: { queue })
        let sessionStorage = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let vehicleID = VehicleID()
        let rootTelemetry = LiveTelemetryModelFixture(catalog: LiveTelemetryTestDefinitions.standard([0x0C]))
        let vehicleRepo = AccountScopedVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount[Self.account] = [VehicleProfile(id: vehicleID, vin: "JF1ZD8A11P9000001", name: "BRZ")]
        let vehicleManagement = try await makeVehicleManagementModel(vehicleRepo: vehicleRepo)
        let wiring = PIDExplorerComposition.makeRootExplorer(
            liveTelemetry: rootTelemetry.model, vehicleManagement: vehicleManagement, database: database, sessionStorage: sessionStorage,
            definitionRepository: StubOBDPIDDefinitionRepository(definitions: []), vehicleRepository: vehicleRepo,
            localeProvider: { Locale(identifier: "ja_JP") }, makeTransport: { _ in GatedDiscoveryTransportStub() }
        )
        let models = try makeRootModels(
            liveTelemetry: rootTelemetry.model, vehicleManagement: vehicleManagement, sessionStorage: sessionStorage, pidExplorer: wiring.model
        )
        wiring.connectAccountDeletionDrain(models); models.connectAccountDeletionDrain()
        addTeardownBlock { @MainActor in await wiring.model.stopDiscoveryAndWait(); await rootTelemetry.tearDown() }

        models.pidExplorer.send(.accountIdentifierChanged(Self.account))
        models.pidExplorer.send(.vehicleContextChanged(vehicleID: vehicleID, modelCode: nil))
        models.pidExplorer.send(.endpointChanged(Self.endpoint))
        models.pidExplorer.send(.toggleSamplingTarget(PIDDiscoverySamplingTarget(service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8)))
        models.pidExplorer.send(.startDiscovery)
        try await BLEBoundedWaiter.waitUntil("削除前探索稼働") { models.pidExplorer.isPIDDiscoveryActive }

        try await models.authentication.acquisitionDrain?.endAcquisitionAndWaitUntilSaved()
        XCTAssertNil(models.pidExplorer.state.accountIdentifier)
        XCTAssertFalse(models.pidExplorer.isPIDDiscoveryActive)
        XCTAssertFalse(vehicleManagement.isPIDDiscoveryOccupancyOwner)

        models.authentication.acquisitionDrain?.resumeAfterDeletionFailure()
        XCTAssertFalse(models.pidExplorer.isPIDDiscoveryActive)
    }

    /// `performAfterDrainingDiscovery` の探索有無分岐と `isRemoteAvailable: false` 時の利用不能ポート配線を検証します。
    ///
    /// 責務: 非探索時の同期実行、探索中のドレイン後実行、およびリモート無効設定のエラー伝播を確認します。
    func testPerformAfterDrainingDiscoveryAndRemoteDisabledWiring() async throws {
        let queue = try DatabaseQueue()
        let database = ApplicationDatabaseConnection(openDatabaseQueue: { queue })
        let sessionStorage = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let model = PIDExplorerComposition.makeModel(
            database: database, sessionStorage: sessionStorage,
            definitionRepository: StubOBDPIDDefinitionRepository(definitions: []), vehicleRepository: AccountScopedVehicleRepositoryFake(),
            makeTransport: { _ in GatedDiscoveryTransportStub() }, isRemoteAvailable: false
        )
        addTeardownBlock { @MainActor in await model.stopDiscoveryAndWait() }

        do {
            _ = try await model.synchronizeCommunityPID?.loadSubmissions(forVehicleModelCode: "ZD8", accountIdentifier: Self.account, forceRefresh: true)
            XCTFail("isRemoteAvailable: false must fail remote load")
        } catch {}

        var syncRan = false
        PIDExplorerComposition.performAfterDrainingDiscovery({ nil }) { syncRan = true }
        XCTAssertTrue(syncRan)

        model.send(.accountIdentifierChanged(Self.account))
        model.send(.vehicleContextChanged(vehicleID: VehicleID(), modelCode: nil))
        model.send(.endpointChanged(Self.endpoint))
        model.send(.toggleSamplingTarget(PIDDiscoverySamplingTarget(service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8)))
        model.send(.startDiscovery)
        try await BLEBoundedWaiter.waitUntil("ドレイン前探索稼働") { model.isPIDDiscoveryActive }

        var drainedActionRan = false
        PIDExplorerComposition.performAfterDrainingDiscovery({ model }) {
            XCTAssertFalse(model.isPIDDiscoveryActive); drainedActionRan = true
        }
        try await BLEBoundedWaiter.waitUntil("ドレイン後アクション完了") { drainedActionRan }
    }

    private func saveCustomOilTempPID(on model: PIDExplorerModel, account: String, vehicleID: VehicleID) {
        model.send(.accountIdentifierChanged(account))
        model.send(.vehicleContextChanged(vehicleID: vehicleID, modelCode: nil))
        var draft = PIDExplorerState.FormulaDraft(vehicleID: vehicleID, vehicleModelCode: "ZD8")
        draft.pidText = "1029"; draft.headerText = "7B0"; draft.displayName = "Oil Temp"
        draft.requiredByteCount = 1; draft.formula = "A - 40"; draft.unit = "°C"; draft.isDirty = true
        model.send(.updateDraft(draft))
        model.send(.saveCustomPID(asDraft: false))
    }

    private func makeVehicleManagementModel(vehicleRepo: AccountScopedVehicleRepositoryFake) async throws -> VehicleManagementModel {
        let model = VehicleManagementModel(
            state: VehicleManagementState(), repository: vehicleRepo,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(
                identification: ScriptedVehicleIdentificationPort(result: .failure(VehicleIdentificationError.unavailable))
            ),
            photoImporter: ObservedVINRegistrationPhotoImportStub(),
            specificationLookupPort: StubVehicleSpecificationLookupPort(), documentOCRPort: StubVehicleDocumentOCRPort(),
            specificationExtractionPort: StubVehicleSpecificationExtractionPort(), webPageTextFetchPort: StubVehicleWebPageTextFetchPort(),
            localeProvider: { Locale(identifier: "ja_JP") }
        )
        model.send(.accountIdentifierChanged(Self.account))
        try await BLEBoundedWaiter.waitUntil("車両一覧読込") { model.state.hasLoadedVehicles }
        return model
    }

    private func makeRootModels(
        liveTelemetry: LiveTelemetryModel, vehicleManagement: VehicleManagementModel,
        sessionStorage: GRDBConnectionSessionRepository, pidExplorer: PIDExplorerModel
    ) throws -> ApplicationRootModels {
        let authStore = AuthenticationModelSessionStorePortFake()
        let dataEraser = AuthenticationModelAccountDataEraserFake()
        let revocation = AuthenticationModelSessionRevocationPortFake()
        let authorization = AuthenticationModelAuthorizationPortFake()
        let authentication = AuthenticationSessionModel(
            state: AuthenticationState(phase: .signedIn, session: AppleAccountSession(userIdentifier: Self.account)),
            restoreSession: RestoreAuthenticationSessionUseCase(authorizationPort: authorization, sessionStore: authStore),
            signInWithApple: SignInWithAppleUseCase(authorizationPort: authorization, sessionStore: authStore),
            deleteAccount: DeleteAccountUseCase(
                sessionRevocation: revocation,
                cloudErasers: AccountCloudDataErasers(
                    sessionTransfers: ConnectionSessionTransferRepositoryFake(),
                    vehicleDataEraser: AuthenticationModelVehicleDataEraserFake(),
                    maintenanceDataEraser: AuthenticationModelMaintenanceDataEraserFake()
                ),
                dataEraser: dataEraser, sessionStore: authStore
            ),
            remoteAccountLogout: RemoteAccountLogoutUseCase(dataEraser: dataEraser, sessionStore: authStore),
            sessionRevocation: revocation
        )
        let lifecycle = ConnectionSessionLifecycleModel(repository: ReadCountingConnectionSessionRepositoryFake(), endedSessionUploadRequested: { _ in })
        let locAuth = LocationAuthorizationFake(currentPermission: .init(level: .denied, isPreciseAccuracy: false))
        let locUseCase = SessionLocationRecordingUseCaseHarness(
            isRecordingEnabled: false, permission: .init(level: .denied, isPreciseAccuracy: false), isForeground: true
        ).useCase
        let routeSettings = RouteRecordingSettingsModel(
            preference: RouteRecordingPreferenceUseCase(preferencePort: RouteRecordingPreferenceStoreFake(isEnabled: false)),
            authorization: locAuth
        )
        let historyStorage = ConnectionHistoryQueueTestStorageFake(sessions: [])
        let history = ConnectionHistoryModel(
            repository: historyStorage,
            synchronizeSessions: SynchronizeConnectionSessionsUseCase(
                sessionRepository: historyStorage, rawLogRepository: historyStorage,
                sessionErasureRepository: historyStorage, transferRepository: ConnectionSessionTransferRepositoryFake(), role: .iPhone
            )
        )
        let maintenanceRepo = MaintenanceModelRepositoryFake(records: [])
        return ApplicationRootModels(
            authentication: authentication,
            accountSettings: AccountSettingsModel(
                settings: AccountSettings(), useCase: AccountSettingsUseCase(store: DrainAccountSettingsStoreFake(savedSettings: [:]))
            ),
            vehicleManagement: vehicleManagement,
            maintenance: MaintenanceModel(
                state: MaintenanceState(), repository: maintenanceRepo,
                synchronize: SynchronizeMaintenanceRecordsUseCase(
                    localRepository: maintenanceRepo, remoteStore: DrainMaintenanceRemoteFake(), photoStore: MaintenancePhotoRemoteStoreFake()
                ),
                photoImporter: MaintenanceModelPhotoImporterFake(), catalog: MaintenanceTestFixtures.catalog(),
                now: { MaintenanceModelHarness.now }, calendar: MaintenanceTestFixtures.calendar
            ),
            liveTelemetry: liveTelemetry, connectionSessionLifecycle: lifecycle, connectionHistory: history,
            sessionLogAnalysis: SessionLogAnalysisModel(
                state: .init(),
                decodeTimeline: DecodeSessionLogTimelineUseCase(
                    rawLogRepository: sessionStorage, definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: [])
                ),
                prepareRawLog: PrepareConnectionSessionRawLogUseCase(
                    sessionRepository: sessionStorage, rawLogRepository: sessionStorage, transferRepository: ScriptedSessionLogTransferRepository()
                )
            ),
            drivingRouteDetail: DrivingRouteDetailModelHarness().model, routeAnalysis: RouteAnalysisModelHarness().model,
            sessionLocationRecording: SessionLocationRecordingDriver(
                useCase: locUseCase, lifecycle: lifecycle, authorization: locAuth, settings: routeSettings
            ),
            roadRegulationSettings: try RoadRegulationSettingsModelHarness().makeModel(),
            sessionRoadRegulationReview: SessionRoadRegulationReviewModelHarness().model,
            pidExplorer: pidExplorer
        )
    }
}

/// 1周回分の ELM 応答を返した後にキャンセルまで待機する探索用トランスポートです。
private final class GatedDiscoveryTransportStub: OBDCommandTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var responses = ["ELM327 v1.4b\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>", "OK\r>", "62 10 29 00 10\r>"]

    /// 物理終端を開きます（責務: 即時成功）。
    func open() async throws {}
    /// 送信データを受け取ります（責務: 即時成功）。
    func write(_ data: Data) async throws {}
    /// 物理終端を閉じます（責務: 即時成功）。
    func close() async {}

    /// 初回応答列を返した後はキャンセルされるまで待機します。
    ///
    /// 責務: 初回候補反映と探索中ドレイン検証の両立を実現します。
    func readUntilPrompt() async throws -> Data {
        if let next = lock.withLock({ responses.isEmpty ? nil : responses.removeFirst() }) { return Data(next.utf8) }
        try await Task.sleep(for: .seconds(30))
        return Data()
    }
}

/// キャンセル検知と後片付け完了待機を制御できるコミュニティ遠隔ポート Spy です。
private final class ControllableCommunityRemoteSpy: CommunityPIDSubmissionRemotePort, @unchecked Sendable {
    private let lock = NSLock()
    var holdUntilCancelled = false
    var holdCleanupAfterCancel = false
    private(set) var fetchSubmissionsCallCount = 0
    private(set) var inFlightCount = 0
    private(set) var wasCancelled = false
    private var cleanupContinuation: CheckedContinuation<Void, Never>?

    /// キャンセル後の後片付け待機を解放します。
    ///
    /// 責務: `suspendAndDrain()` が 0 件完了まで待つ検証を進行させます。
    func releaseCleanup() {
        let cont: CheckedContinuation<Void, Never>? = lock.withLock {
            holdCleanupAfterCancel = false; let current = cleanupContinuation; cleanupContinuation = nil; return current
        }
        cont?.resume()
    }

    func submitDefinition(_ submission: CommunityPIDSubmission) async throws -> CommunityPIDSubmission { submission }
    func fetchSubmission(recordName: String) async throws -> CommunityPIDSubmission? { nil }
    func submitReliabilityReport(_ report: CommunityPIDReliabilityReport) async throws {}
    func fetchReliabilityReport(recordName: String) async throws -> CommunityPIDReliabilityReport? { nil }
    func fetchReliabilityReports(
        definitionKey: String, reportedFormulaDigest: String, since earliestDate: Date, until latestDate: Date, limit: Int
    ) async throws -> [CommunityPIDReliabilityReport] { [] }

    /// テスト制御下で投稿一覧取得を実行し、キャンセル時は任意で後片付け待機を挟みます。
    ///
    /// 責務: `PIDExplorerOutboxDrainController` のキャンセル伝播と待機挙動を観測可能にします。
    func fetchSubmissions(vehicleModelCode: String) async throws -> [CommunityPIDSubmission] {
        let shouldHold = lock.withLock { fetchSubmissionsCallCount += 1; inFlightCount += 1; return holdUntilCancelled }
        defer { lock.withLock { inFlightCount -= 1 } }
        if shouldHold {
            do {
                try await Task.sleep(for: .seconds(30))
            } catch {
                lock.withLock { wasCancelled = true }
                if lock.withLock({ holdCleanupAfterCancel }) {
                    await withCheckedContinuation { cont in
                        let resumeNow = lock.withLock { () -> Bool in
                            if !holdCleanupAfterCancel { return true }
                            cleanupContinuation = cont; return false
                        }
                        if resumeNow { cont.resume() }
                    }
                }
                throw error
            }
        }
        return []
    }
}
