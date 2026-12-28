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
        XCTAssertEqual(harness.models.analysisWorkspace.accountIdentifier, "user-a")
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
        XCTAssertNil(revokingHarness.models.analysisWorkspace.accountIdentifier)
        XCTAssertEqual(revokingHarness.models.analysisWorkspace.state, AnalysisWorkspaceState())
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
        XCTAssertNil(directHarness.models.analysisWorkspace.accountIdentifier)
        XCTAssertEqual(directHarness.models.analysisWorkspace.state, AnalysisWorkspaceState())
        XCTAssertEqual(directHarness.vehicleOffDelay.section.selectedDelay, .seconds10)
        XCTAssertEqual(
            directHarness.platformEvents,
            ["platformDetach", "resetPlatformSettings", "platformReloadPreferences"]
        )
    }

    /// 遠隔失効および直接サインアウト時の `resetLocalStateOnSignOut` により `pollingPreset` が再読込されることを検証します。
    ///
    /// 責務: サインアウト前の保存先削除・変更がサインアウト時に `.reloadPreference` 経由で `pollingPreset` へ反映されることを確認します。
    func testRevokingSessionAndDirectSignOutReloadPollingPresetPreference() async throws {
        let revokingHarness = try makeHarness(
            initialAuthState: AuthenticationState(
                phase: .signedIn,
                session: AppleAccountSession(userIdentifier: "user-rev-preset")
            ),
            initialPollingPreset: .comprehensive
        )
        revokingHarness.authStore.identifier = "user-rev-preset"
        revokingHarness.driver.launch()
        revokingHarness.platformEvents.removeAll()
        XCTAssertEqual(revokingHarness.pollingPreset.section.selectedPreset, .comprehensive)

        revokingHarness.pollingPresetPort.remove()
        XCTAssertEqual(revokingHarness.pollingPreset.section.selectedPreset, .comprehensive)
        revokingHarness.revocation.deliverRevocation()
        await waitUntil {
            revokingHarness.authentication.state.phase == .signedOut
                && revokingHarness.platformEvents.contains("platformReloadPreferences")
        }
        XCTAssertEqual(revokingHarness.pollingPreset.section.selectedPreset, .balanced)

        let directHarness = try makeHarness(
            initialAuthState: AuthenticationState(
                phase: .signedIn,
                session: AppleAccountSession(userIdentifier: "user-direct-preset")
            ),
            initialPollingPreset: .comprehensive
        )
        directHarness.driver.launch()
        directHarness.platformEvents.removeAll()
        XCTAssertEqual(directHarness.pollingPreset.section.selectedPreset, .comprehensive)

        directHarness.pollingPresetPort.save(.fast)
        XCTAssertEqual(directHarness.pollingPreset.section.selectedPreset, .comprehensive)
        directHarness.authentication.state.session = nil
        directHarness.authentication.state.phase = .signedOut
        await waitUntil { directHarness.platformEvents.contains("platformReloadPreferences") }
        XCTAssertEqual(directHarness.pollingPreset.section.selectedPreset, .fast)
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

    /// `makeObservationTargets().vehicleConditionSummary` が `nil` であり、`appDidBecomeActive()` でも旧総括が再集計されないことを検証します。
    ///
    /// 責務: Phase 2 の二重観測・前面復帰再集計停止が `ApplicationRootModels` 境界で保証されていることを確認します。
    func testObservationTargetsAndAppDidBecomeActiveDoNotTriggerLegacyVehicleConditionSummary() async throws {
        let vehicle = VehicleProfile(vin: "JF1ZD8A11P9000001", name: "BRZ")
        let harness = try makeHarness(
            initialAuthState: AuthenticationState(
                phase: .signedIn,
                session: AppleAccountSession(userIdentifier: "user-a")
            ),
            storedAccountSettings: ["user-a": AccountSettings()],
            vehicles: [vehicle]
        )
        XCTAssertNil(harness.models.makeObservationTargets().vehicleConditionSummary)
        XCTAssertIdentical(harness.models.makeObservationTargets().analysisWorkspace, harness.models.analysisWorkspace)

        harness.driver.launch()
        await waitUntil { harness.models.vehicleManagement.state.hasLoadedVehicles }
        harness.models.vehicleConditionSummary.send(.vehicleSelected(vehicle.id))
        await harness.models.vehicleConditionSummary.waitUntilIdle()
        XCTAssertEqual(harness.models.vehicleConditionSummary.state.phase, .loaded)
        XCTAssertEqual(harness.models.vehicleConditionSummary.state.profile?.totalSessionCount, 0)

        var newSession = ConnectionSession(
            accountIdentifier: "user-a",
            startedAt: Date(timeIntervalSince1970: 2_000),
            vehicle: ConnectionSessionVehicle(profile: vehicle)
        )
        newSession.endedAt = Date(timeIntervalSince1970: 2_100)
        newSession.endReason = .userDisconnected
        newSession.rawLogSummary = .empty
        try harness.sessionRepository.save(newSession)

        let vehicleLoadsBefore = harness.vehicleRepository.loadedAccounts.count
        let maintenanceFetchesBefore = harness.maintenanceRemote.fetchCount
        harness.driver.appDidBecomeActive()
        await waitUntil {
            harness.models.connectionHistory.state.sessions.count == 1
                && harness.vehicleRepository.loadedAccounts.count > vehicleLoadsBefore
                && harness.maintenanceRemote.fetchCount > maintenanceFetchesBefore
        }
        await settle()
        await harness.models.vehicleConditionSummary.waitUntilIdle()

        XCTAssertEqual(harness.models.connectionHistory.state.sessions.count, 1)
        XCTAssertEqual(harness.models.vehicleConditionSummary.state.phase, .loaded)
        XCTAssertEqual(harness.models.vehicleConditionSummary.state.profile?.totalSessionCount, 0)
    }

    /// 結合テスト用の全モデル・ターゲット束・ドライバーを構築します。
    ///
    /// 責務: 本番ストレージへ触れずインメモリDBとテストFakeだけで `ApplicationRootModels` 一式を組み立てます。
    private func makeHarness(
        initialAuthState: AuthenticationState,
        storedAccountSettings: [String: AccountSettings] = [:],
        vehicles: [VehicleProfile] = [],
        maintenanceRecords: [MaintenanceRecord] = [],
        initialVehicleOffDelay: VehicleOffDetectionDelay = .seconds30,
        initialPollingPreset: OBDPollingPreset = .standard
    ) throws -> RootScopeHarness {
        let harness = try RootScopeHarness(
            initialAuthState: initialAuthState,
            storedAccountSettings: storedAccountSettings,
            vehicles: vehicles,
            maintenanceRecords: maintenanceRecords,
            initialVehicleOffDelay: initialVehicleOffDelay,
            initialPollingPreset: initialPollingPreset
        )
        let targets = harness.models.makeAccountScopeTargets(
            vehicleOffDelay: harness.vehicleOffDelay,
            pollingPreset: harness.pollingPreset,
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
