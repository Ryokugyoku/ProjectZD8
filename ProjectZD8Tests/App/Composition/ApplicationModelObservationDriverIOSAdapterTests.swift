#if os(iOS)
import Foundation
import GRDB
import XCTest
@testable import ProjectZD8

/// `ApplicationModelObservationDriver` の iOS 固有常駐リンク同期（初回同期・リンク状態変化追従・Classic/Demo 非上書きガード）を検証します。
@MainActor
final class ApplicationModelObservationDriverIOSAdapterTests: XCTestCase {
    private var supervisionHarnesses: [AdapterLinkSupervisionHarness] = []

    override func tearDown() async throws {
        supervisionHarnesses.forEach { $0.finishAllPending() }
        supervisionHarnesses.removeAll()
        try await super.tearDown()
    }

    /// 実機 BLE 設定時は `launch()` の初回同期および常駐リンク状態変化で `selectedAdapters[.primary]` が即時更新されることを検証します。
    ///
    /// 責務: `currentLinkState` の変化が `IOSSettingsPresentationModel.synchronizeResidentAdapter()` へ遅延なく伝播することを確認します。
    func testLaunchAndLinkStateChangesSynchronizeRealBLEAdapter() async throws {
        let blePreference = AdapterLinkSupervisionFixtures.blePreference
        let bleAdapter = DiscoveredAdapter(
            id: blePreference.adapterID,
            transportMode: .bluetooth,
            connectionTransport: .bluetoothLowEnergy,
            displayName: blePreference.displayName,
            systemIdentifier: blePreference.systemIdentifier,
            isConnected: true
        )
        let supervisionHarness = makeSupervisionHarness(defaultAdapter: blePreference)
        let link = supervisionHarness.link
        let residentState = BLEAdapterLinkResidentDiscoveryState(
            linkState: { link.state },
            activePreference: { blePreference }
        )
        let settings = makeSettingsModel(
            preference: blePreference,
            residentConnectedAdapter: { residentState.connectedBluetoothAdapter() }
        )
        let driver = try makeDriver(supervisionHarness: supervisionHarness, settings: settings)

        link.emit(.connecting)
        driver.launch()
        XCTAssertEqual(settings.state.selectedAdapters[.primary], bleAdapter)

        link.emit(.disconnected(.peripheralDisconnected(errorDescription: nil)))
        await waitUntil("未接続時のプライマリー解除") { settings.state.selectedAdapters[.primary] == nil }
        XCTAssertNil(settings.state.selectedAdapters[.primary])

        link.emit(.ready)
        await waitUntil("ready時のプライマリー同期") { settings.state.selectedAdapters[.primary] == bleAdapter }
        XCTAssertEqual(settings.state.selectedAdapters[.primary], bleAdapter)
    }

    /// Bluetooth Classic 設定時は非同期リンク状態観測が発火しても `selectedAdapters[.primary]` を上書きしないことを検証します。
    ///
    /// 責務: `observeAdapterLinkState()` 実行時に `synchronizeResidentAdapterIfBLE` の非BLEガードが働き `residentConnectedAdapter` を呼ばないことを確認します。
    func testLinkStateChangesDoNotOverwriteClassicSelection() async throws {
        let classic = DiscoveredAdapter(
            id: "classic-id",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothClassic,
            displayName: "OBDLink MX+",
            systemIdentifier: "external-accessory:42",
            isConnected: true
        )
        let classicPreference = DefaultAdapterPreference(adapter: classic)
        let supervisionHarness = makeSupervisionHarness(defaultAdapter: classicPreference)
        var residentCallCount = 0
        let settings = makeSettingsModel(
            preference: classicPreference,
            discoverExternalAccessories: { [classic] },
            residentConnectedAdapter: {
                residentCallCount += 1
                return nil
            }
        )
        let driver = try makeDriver(supervisionHarness: supervisionHarness, settings: settings)

        driver.launch()
        XCTAssertEqual(settings.state.selectedAdapters[.primary], classic)
        XCTAssertEqual(residentCallCount, 0)

        supervisionHarness.link.emit(.connecting)
        await drainObservationTasks()
        XCTAssertEqual(settings.state.selectedAdapters[.primary], classic)
        XCTAssertEqual(residentCallCount, 0)

        supervisionHarness.link.emit(.idle)
        await drainObservationTasks()
        XCTAssertEqual(settings.state.selectedAdapters[.primary], classic)
        XCTAssertEqual(residentCallCount, 0)
    }

    /// デモ BLE 設定時は非同期リンク状態観測が発火しても `selectedAdapters[.primary]` を上書きしないことを検証します。
    ///
    /// 責務: `synchronizeResidentAdapterIfBLE` の `!preference.isDemoAdapter` ガードがデモ選択状態を維持することを確認します。
    func testLinkStateChangesDoNotOverwriteDemoSelection() async throws {
        let demo = DemoOBDAdapter.bluetoothCandidate
        let demoPreference = DefaultAdapterPreference(adapter: demo)
        let supervisionHarness = makeSupervisionHarness(defaultAdapter: demoPreference)
        var residentCallCount = 0
        let settings = makeSettingsModel(
            preference: demoPreference,
            residentConnectedAdapter: {
                residentCallCount += 1
                return nil
            },
            demoBluetoothAdapters: { DemoOBDAdapter.bluetoothCandidates }
        )
        let driver = try makeDriver(supervisionHarness: supervisionHarness, settings: settings)

        driver.launch()
        XCTAssertEqual(settings.state.selectedAdapters[.primary], demo)
        XCTAssertEqual(residentCallCount, 0)

        supervisionHarness.link.emit(.connecting)
        await drainObservationTasks()
        XCTAssertEqual(settings.state.selectedAdapters[.primary], demo)
        XCTAssertEqual(residentCallCount, 0)

        supervisionHarness.link.emit(.idle)
        await drainObservationTasks()
        XCTAssertEqual(settings.state.selectedAdapters[.primary], demo)
        XCTAssertEqual(residentCallCount, 0)
    }

    /// 起動後に既定アダプター設定が Classic から実機 BLE へ変化した場合、監視更新と常駐リンク同期が連動することを検証します。
    ///
    /// 責務: `observeDefaultAdapterPreference()` 経由の `defaultAdapterPreferenceDidChange()` と `synchronizeResidentAdapterIfBLE` を確認します。
    func testDefaultAdapterPreferenceChangeAfterLaunchDrivesSupervisionAndResidentSync() async throws {
        let classic = DiscoveredAdapter(
            id: "classic-id",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothClassic,
            displayName: "OBDLink MX+",
            systemIdentifier: "external-accessory:42",
            isConnected: true
        )
        let blePreference = AdapterLinkSupervisionFixtures.blePreference
        let bleAdapter = DiscoveredAdapter(
            id: blePreference.adapterID,
            transportMode: .bluetooth,
            connectionTransport: .bluetoothLowEnergy,
            displayName: blePreference.displayName,
            systemIdentifier: blePreference.systemIdentifier,
            isConnected: true
        )
        let preferencePort = FixedIOSDriverPreferencePort(preference: DefaultAdapterPreference(adapter: classic))
        let supervisionHarness = makeSupervisionHarness(defaultAdapter: DefaultAdapterPreference(adapter: classic))
        supervisionHarness.useCase.authenticationDidChange(isSignedIn: true)
        supervisionHarness.useCase.start()

        let residentState = BLEAdapterLinkResidentDiscoveryState(
            linkState: { supervisionHarness.link.state },
            activePreference: { blePreference }
        )
        let settings = IOSSettingsPresentationModel(
            state: IOSSettingsState(),
            latestDiscovery: LatestAdapterDiscoveryUseCase(
                discoverAdapters: DiscoverAdaptersUseCase(discoveryPort: EmptyIOSDriverDiscoveryPort())
            ),
            defaultAdapterPreference: DefaultAdapterPreferenceUseCase(preferencePort: preferencePort),
            startsDiscoveryOnInit: false,
            discoverExternalAccessories: { [classic] },
            residentConnectedAdapter: { residentState.connectedBluetoothAdapter() }
        )
        let driver = try makeDriver(supervisionHarness: supervisionHarness, settings: settings)
        driver.launch()
        XCTAssertEqual(supervisionHarness.link.startedPreferences, [])

        supervisionHarness.preferenceStore.preference = blePreference
        supervisionHarness.link.emit(.connecting)
        settings.state.defaultAdapterPreference = blePreference
        await waitUntil("既定アダプター変更による常駐リンク開始と同期") {
            supervisionHarness.link.startedPreferences == [blePreference]
                && settings.state.selectedAdapters[.primary] == bleAdapter
        }
        XCTAssertEqual(supervisionHarness.link.startedPreferences, [blePreference])
        XCTAssertEqual(settings.state.selectedAdapters[.primary], bleAdapter)
    }

    private func makeSupervisionHarness(defaultAdapter: DefaultAdapterPreference?) -> AdapterLinkSupervisionHarness {
        let harness = AdapterLinkSupervisionHarness(defaultAdapter: defaultAdapter)
        supervisionHarnesses.append(harness)
        return harness
    }

    private func makeSettingsModel(
        preference: DefaultAdapterPreference?,
        discoverExternalAccessories: (@MainActor () -> [DiscoveredAdapter])? = nil,
        residentConnectedAdapter: (@MainActor () -> DiscoveredAdapter?)? = nil,
        demoBluetoothAdapters: (@MainActor () -> [DiscoveredAdapter])? = nil
    ) -> IOSSettingsPresentationModel {
        IOSSettingsPresentationModel(
            state: IOSSettingsState(),
            latestDiscovery: LatestAdapterDiscoveryUseCase(
                discoverAdapters: DiscoverAdaptersUseCase(discoveryPort: EmptyIOSDriverDiscoveryPort())
            ),
            defaultAdapterPreference: DefaultAdapterPreferenceUseCase(
                preferencePort: FixedIOSDriverPreferencePort(preference: preference)
            ),
            startsDiscoveryOnInit: false,
            discoverExternalAccessories: discoverExternalAccessories,
            residentConnectedAdapter: residentConnectedAdapter,
            demoBluetoothAdapters: demoBluetoothAdapters
        )
    }

    private func makeDriver(
        supervisionHarness: AdapterLinkSupervisionHarness,
        settings: IOSSettingsPresentationModel
    ) throws -> ApplicationModelObservationDriver {
        let queue = try DatabaseQueue()
        let sessionRepo = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let supervisionDriver = IOSAdapterLinkSupervisionDriver(
            supervision: supervisionHarness.useCase,
            authentication: makeSignedOutAuth()
        )
        return ApplicationModelObservationDriver(
            common: ApplicationModelObservationDriver.CommonTargets(
                accountSettings: AccountSettingsModel(
                    settings: AccountSettings(),
                    useCase: AccountSettingsUseCase(store: EmptyIOSDriverSettingsStore())
                ),
                connectionSessionLifecycle: ConnectionSessionLifecycleModel(repository: sessionRepo),
                connectionHistory: ConnectionHistoryModel(repository: sessionRepo),
                vehicleManagement: VehicleManagementModel(
                    state: VehicleManagementState(),
                    repository: AccountScopedVehicleRepositoryFake(),
                    identifyForConnection: IdentifyVehicleForConnectionUseCase(identification: DemoVehicleIdentificationAdapter()),
                    photoImporter: ObservedVINRegistrationPhotoImportStub()
                ),
                maintenance: MaintenanceModel(
                    state: MaintenanceState(),
                    repository: MaintenanceModelRepositoryFake(),
                    synchronize: SynchronizeMaintenanceRecordsUseCase(
                        localRepository: MaintenanceModelRepositoryFake(),
                        remoteStore: EmptyIOSDriverMaintenanceRemote(),
                        photoStore: MaintenancePhotoRemoteStoreFake()
                    ),
                    photoImporter: MaintenanceModelPhotoImporterFake(),
                    catalog: MaintenanceTestFixtures.catalog(),
                    now: { MaintenanceModelHarness.now },
                    calendar: MaintenanceTestFixtures.calendar
                )
            ),
            iosAdapters: ApplicationModelObservationDriver.IOSAdapterTargets(
                settings: settings,
                adapterLinkSupervision: supervisionDriver
            )
        )
    }

    private func makeSignedOutAuth() -> AuthenticationSessionModel {
        let authorization = AuthenticationModelAuthorizationPortFake()
        let store = AuthenticationModelSessionStorePortFake()
        let dataEraser = AuthenticationModelAccountDataEraserFake()
        let revocation = AuthenticationModelSessionRevocationPortFake()
        return AuthenticationSessionModel(
            state: AuthenticationState(phase: .signedOut),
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

    private func drainObservationTasks() async {
        for _ in 0..<20 {
            await Task.yield()
        }
    }

    private func waitUntil(
        _ description: String,
        file: StaticString = #filePath,
        line: UInt = #line,
        condition: () -> Bool
    ) async {
        for _ in 0..<2_000 where !condition() {
            await Task.yield()
        }
        if !condition() {
            XCTFail("待機タイムアウト: \(description)", file: file, line: line)
        }
    }
}
#endif
