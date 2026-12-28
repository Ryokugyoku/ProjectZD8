import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ApplicationRootModels.connectAccountDeletionDrain()` と `activateCommonAccountScope(_:)` のドレイン・再開結合配線を検証します。
@MainActor
final class ApplicationRootModelsDeletionDrainTests: XCTestCase {
    /// 削除ドレイン接続後の停止順序、共有コーディネータ待機、および失敗復帰時の再開・設定復元を検証します。
    ///
    /// 責務: 同期停止ゲート閉鎖 → 取得停止待機 → プラットフォーム/共有コーディネータドレイン待機 → 失敗復帰復元を確認します。
    func testConnectAccountDeletionDrainEnforcesStopOrderAndRestoresSettingsOnFailure() async throws {
        var events: [String] = []
        let coordinatorGate = ConnectionHistoryQueuePauseBox<String, Void>()
        var harnessRef: ApplicationRootModelsDeletionDrainHarness?
        let harness = try makeHarness(
            initialAuthState: AuthenticationState(
                phase: .signedIn,
                session: AppleAccountSession(userIdentifier: "user-drain")
            ),
            storedAccountSettings: ["user-drain": AccountSettings(automaticSessionUploadEnabled: true)],
            beginPlatformDrain: {
                guard let current = harnessRef else { return }
                let telemetryActive = current.models.liveTelemetry.state.isConnectionActive
                let historyAuto = current.models.connectionHistory.state.automaticUploadEnabled
                events.append("beginDrain:telemetry=\(telemetryActive):historyAuto=\(historyAuto)")
            },
            waitForPlatformDrain: {
                guard let current = harnessRef else { return }
                events.append("waitDrain:telemetry=\(current.models.liveTelemetry.state.isConnectionActive)")
            },
            resumePlatformTransfers: { events.append("resumePlatform") }
        )
        harnessRef = harness
        harness.models.connectAccountDeletionDrain()
        harness.driver.launch()
        await waitUntil { harness.models.connectionHistory.state.automaticUploadEnabled }
        events.removeAll()

        harness.liveTelemetryFixture.start()
        let activeCoordinatorTask = Task { @MainActor in
            try await harness.coordinator.perform { try await coordinatorGate.pause(for: "active") }
        }
        await waitUntil { coordinatorGate.isWaiting(for: "active") }

        try await harness.authentication.acquisitionDrain?.endAcquisitionAndWaitUntilSaved()

        XCTAssertEqual(events, ["beginDrain:telemetry=true:historyAuto=false", "waitDrain:telemetry=false"])
        XCTAssertFalse(harness.models.liveTelemetry.state.isConnectionActive)
        XCTAssertFalse(harness.coordinator.isActive)
        _ = try? await activeCoordinatorTask.value

        harness.models.connectionSessionLifecycle.send(.startRequested)
        harness.models.connectionSessionLifecycle.send(.endRequested(.userDisconnected))
        XCTAssertEqual(harness.uploadedSessionIDs.count, 0)

        harness.authentication.acquisitionDrain?.resumeAfterDeletionFailure()
        XCTAssertEqual(
            events,
            ["beginDrain:telemetry=true:historyAuto=false", "waitDrain:telemetry=false", "resumePlatform"]
        )
        XCTAssertTrue(harness.models.connectionHistory.state.automaticUploadEnabled)
        let resumedValue = try await harness.coordinator.perform { 99 }
        XCTAssertEqual(resumedValue, 99)
        harness.models.connectionSessionLifecycle.send(.startRequested)
        harness.models.connectionSessionLifecycle.send(.endRequested(.userDisconnected))
        XCTAssertEqual(harness.uploadedSessionIDs.count, 1)
    }

    /// 停止状態からの再サインイン（`activateCommonAccountScope`）時に、`connectionHistory` の同期より先に停止ゲートが再開されることを検証します。
    ///
    /// 責務: `logHistorySynchronizationCoordinator.resume()` と `resumePlatformBackgroundTransfers` の先頭呼出しを確認します。
    func testActivateCommonAccountScopeResumesCoordinatorAndPlatformTransfersBeforeHistorySync() async throws {
        var events: [String] = []
        let harness = try makeHarness(
            initialAuthState: AuthenticationState(phase: .signedOut),
            storedAccountSettings: ["user-relogin": AccountSettings(automaticSessionUploadEnabled: true)],
            resumePlatformTransfers: { events.append("resumePlatform") },
            onFetchDeletedSessionIDs: { events.append("historySync") }
        )
        harness.driver.launch()
        harness.coordinator.beginSuspension()
        events.removeAll()

        harness.authentication.state.session = AppleAccountSession(userIdentifier: "user-relogin")
        harness.authentication.state.phase = .signedIn

        await waitUntil {
            harness.models.connectionHistory.state.syncPhase == .synchronized
                && harness.models.vehicleManagement.state.hasLoadedVehicles
        }

        XCTAssertEqual(events, ["resumePlatform", "historySync"])
        XCTAssertEqual(harness.models.connectionHistory.state.syncPhase, .synchronized)
        XCTAssertTrue(harness.models.connectionHistory.state.automaticUploadEnabled)
    }

    /// 同期 `detachCommonAccountScope()` が解析ワークスペースを同期キャンセルし、非同期ドレイン待機は `connectAccountDeletionDrain()` 側で順序保証されることを検証します。
    ///
    /// 責務: 同期キャンセルと非同期ドレインの分離（C3）、および消去前の `suspendAndDrain()`・一括 DL 完了待機順序を確認します。
    func testConnectAccountDeletionDrainSeparatesSyncCancelFromAsyncAnalysisAndCoordinatorDrain() async throws {
        var events: [String] = []
        let coordinatorGate = ConnectionHistoryQueuePauseBox<String, Void>()
        let analysisDrainGate = ConnectionHistoryQueuePauseBox<String, Void>()
        let harness = try makeHarness(
            initialAuthState: AuthenticationState(
                phase: .signedIn,
                session: AppleAccountSession(userIdentifier: "user-analysis-drain")
            ),
            storedAccountSettings: ["user-analysis-drain": AccountSettings(automaticSessionUploadEnabled: true)],
            beginPlatformDrain: { events.append("beginPlatform") },
            waitForPlatformDrain: { events.append("waitPlatform") },
            cancelAnalysisWorkspaceWork: { events.append("cancelAnalysisSync") },
            waitForAnalysisWorkspaceDrain: {
                events.append("waitAnalysisStart")
                try? await analysisDrainGate.pause(for: "analysis")
                events.append("waitAnalysisEnd")
            }
        )
        harness.models.connectAccountDeletionDrain()
        harness.driver.launch()
        await waitUntil { harness.models.connectionHistory.state.automaticUploadEnabled }
        events.removeAll()

        let activeCoordinatorTask = Task { @MainActor in
            try await harness.coordinator.perform { try await coordinatorGate.pause(for: "active") }
        }
        await waitUntil { coordinatorGate.isWaiting(for: "active") }

        let drainTask = Task { @MainActor in
            try await harness.authentication.acquisitionDrain?.endAcquisitionAndWaitUntilSaved()
            events.append("drainCompleted")
        }
        await waitUntil { analysisDrainGate.isWaiting(for: "analysis") }

        XCTAssertEqual(events, ["cancelAnalysisSync", "beginPlatform", "waitAnalysisStart"])
        XCTAssertTrue(harness.coordinator.isSuspended)

        analysisDrainGate.resume(for: "analysis", returning: ())
        try await drainTask.value
        _ = try? await activeCoordinatorTask.value

        XCTAssertEqual(
            events,
            ["cancelAnalysisSync", "beginPlatform", "waitAnalysisStart", "waitAnalysisEnd", "waitPlatform", "drainCompleted"]
        )
        XCTAssertFalse(harness.coordinator.isActive)

        events.removeAll()
        harness.authentication.state.phase = .deletingAccount
        await waitUntil { !events.isEmpty }
        XCTAssertEqual(events, ["cancelAnalysisSync"])
    }

    /// 実 `AnalysisWorkspaceModel` を接続した `ApplicationRootModels` が、進行中ロード完了まで
    /// `endAcquisitionAndWaitUntilSaved()` で実際にドレイン待機することを検証します。
    ///
    /// 責務: テスト用フックではなく実 `resolvedAnalysisWorkspace.cancelAllWork()` / `waitUntilIdle()` 貫通を保証します。
    func testConnectAccountDeletionDrainWaitsForRealAnalysisWorkspaceInflightTask() async throws {
        let account = "user-real-analysis-drain"
        let vehicle = VehicleProfile(vin: "JF1ZD8DRAIN000001", name: "Drain BRZ")
        let vehicleRepo = AnalysisWorkspaceVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount[account] = [vehicle]
        vehicleRepo.holdsLoad = true
        let loadUseCase = LoadAnalysisWorkspaceDataUseCase(
            vehicleRepository: vehicleRepo,
            sessionRepository: MutableConnectionSessionRepositoryFake(),
            rawLogRepository: ScriptedSessionLogRawRepository(),
            definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: []),
            capabilityRepository: AnalysisCapabilityRepositoryFake(),
            environmentRepository: AnalysisEnvironmentRepositoryFake(),
            locationRepository: AnalysisLocationRepositoryFake(),
            maintenanceReadPort: AnalysisMaintenanceReadPortFake(),
            roadRegulationPort: AnalysisRoadRegulationSummaryPortFake(),
            deletedSessionIDsProvider: { _ in [] }
        )
        let workspace = AnalysisWorkspaceModel(loadWorkspace: loadUseCase)
        let harness = try makeHarness(
            initialAuthState: AuthenticationState(phase: .signedIn, session: AppleAccountSession(userIdentifier: account)),
            storedAccountSettings: [account: AccountSettings()],
            analysisWorkspace: workspace
        )
        harness.models.connectAccountDeletionDrain()
        harness.driver.launch()
        await waitUntil { harness.models.analysisWorkspace.accountIdentifier == account }

        workspace.send(.vehicleSelected(vehicle.id))
        await waitUntil { vehicleRepo.waitingCount == 1 }
        XCTAssertEqual(workspace.state.phase, .loading)

        var drainCompleted = false
        let drainTask = Task { @MainActor in
            try await harness.authentication.acquisitionDrain?.endAcquisitionAndWaitUntilSaved()
            drainCompleted = true
        }
        for _ in 0..<20 {
            await Task.yield()
        }
        XCTAssertEqual(workspace.state, AnalysisWorkspaceState())
        XCTAssertFalse(drainCompleted, "実 AnalysisWorkspaceModel が完了するまで待機し続けるべきです")

        vehicleRepo.holdsLoad = false
        vehicleRepo.resumeAll(with: .success([vehicle]))
        try await drainTask.value
        XCTAssertTrue(drainCompleted)
    }

    /// 結合テスト用のモデル・ターゲット束・ドライバーを構築します。
    ///
    /// 責務: 共有コーディネータ・インメモリDB・Fake で `ApplicationRootModels` と `AccountScopeDriver` を組み立てます。
    private func makeHarness(
        initialAuthState: AuthenticationState,
        storedAccountSettings: [String: AccountSettings],
        analysisWorkspace: AnalysisWorkspaceModel? = nil,
        beginPlatformDrain: @escaping @MainActor () -> Void = {},
        waitForPlatformDrain: @escaping @MainActor () async -> Void = {},
        resumePlatformTransfers: @escaping @MainActor () -> Void = {},
        onFetchDeletedSessionIDs: @escaping @MainActor () -> Void = {},
        cancelAnalysisWorkspaceWork: @escaping @MainActor () -> Void = {},
        waitForAnalysisWorkspaceDrain: @escaping @MainActor () async -> Void = {}
    ) throws -> ApplicationRootModelsDeletionDrainHarness {
        let harness = try ApplicationRootModelsDeletionDrainHarness(
            initialAuthState: initialAuthState,
            storedAccountSettings: storedAccountSettings,
            analysisWorkspace: analysisWorkspace,
            beginPlatformDrain: beginPlatformDrain,
            waitForPlatformDrain: waitForPlatformDrain,
            resumePlatformTransfers: resumePlatformTransfers,
            onFetchDeletedSessionIDs: onFetchDeletedSessionIDs,
            cancelAnalysisWorkspaceWork: cancelAnalysisWorkspaceWork,
            waitForAnalysisWorkspaceDrain: waitForAnalysisWorkspaceDrain
        )
        let targets = harness.models.makeAccountScopeTargets(
            vehicleOffDelay: harness.vehicleOffDelay,
            pollingPreset: harness.pollingPreset,
            resetPlatformSettings: {}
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
}

/// 結合テスト用のアカウント設定保存 Fake です。
@MainActor
final class DrainAccountSettingsStoreFake: AccountSettingsStorePort {
    /// アカウント別の保存済み設定です。
    var savedSettings: [String: AccountSettings]

    /// 初期設定を指定して生成します。
    ///
    /// 責務: テスト用設定辞書を保持します。
    init(savedSettings: [String: AccountSettings]) {
        self.savedSettings = savedSettings
    }

    /// 設定を読み込みます。
    ///
    /// 責務: 指定アカウントの設定を返します。
    func load(for accountIdentifier: String) -> AccountSettings? { savedSettings[accountIdentifier] }

    /// 設定を保存します。
    ///
    /// 責務: 指定アカウントの設定を更新します。
    func save(_ settings: AccountSettings, for accountIdentifier: String) { savedSettings[accountIdentifier] = settings }

    /// 監視開始を無操作で受理します。
    ///
    /// 責務: プロトコル準拠のための空実装です。
    func startObserving(for _: String, receive _: @escaping (AccountSettings) -> Void) {}

    /// 監視終了を無操作で受理します。
    ///
    /// 責務: プロトコル準拠のための空実装です。
    func stopObserving() {}
}

/// 結合テスト用の空整備リモートストアです。
@MainActor
final class DrainMaintenanceRemoteFake: MaintenanceRemoteStore {
    /// 空配列を返します。
    ///
    /// 責務: テスト対象外の整備読込を空で満たします。
    func fetchCatalog(for _: String) async throws -> MaintenanceRemoteCatalogSnapshot {
        MaintenanceRemoteCatalogSnapshot(records: [], changeTag: nil)
    }

    /// 保存を無操作で受理します。
    ///
    /// 責務: テスト対象外の整備保存を受理します。
    func saveCatalog(_: [MaintenanceRecord], expectedChangeTag _: String?, for _: String) async throws {}
}
