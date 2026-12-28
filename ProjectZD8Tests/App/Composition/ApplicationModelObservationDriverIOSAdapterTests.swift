#if os(iOS)
import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ApplicationModelObservationDriver` の iOS 固有常駐リンク同期（初回同期・リンク状態変化追従・Demo非上書きガード）を検証します。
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
        let bleConnected = DiscoveredAdapter(
            id: blePreference.adapterID,
            transportMode: .bluetooth,
            connectionTransport: .bluetoothLowEnergy,
            displayName: blePreference.displayName,
            systemIdentifier: blePreference.systemIdentifier,
            isConnected: true,
            connectionState: .connected
        )
        let bleConnecting = DiscoveredAdapter(
            id: blePreference.adapterID,
            transportMode: .bluetooth,
            connectionTransport: .bluetoothLowEnergy,
            displayName: blePreference.displayName,
            systemIdentifier: blePreference.systemIdentifier,
            isConnected: true,
            connectionState: .connecting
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
        XCTAssertEqual(settings.state.selectedAdapters[.primary], bleConnecting)

        link.emit(.disconnected(.peripheralDisconnected(errorDescription: nil)))
        await waitUntil("未接続時のプライマリー解除") { settings.state.selectedAdapters[.primary] == nil }
        XCTAssertNil(settings.state.selectedAdapters[.primary])

        link.emit(.ready)
        await waitUntil("ready時のプライマリー同期") { settings.state.selectedAdapters[.primary] == bleConnected }
        XCTAssertEqual(settings.state.selectedAdapters[.primary], bleConnected)
    }

    /// Bluetooth Classic 設定時も `launch()` と常駐リンク状態変化で同期され、休止・切断時は EA フォールバックが働くことを検証します。
    ///
    /// 責務: `observeAdapterLinkState()` 実行時に `synchronizeResidentAdapterIfSupported` が Classic 状態と EA フォールバックを同期することを確認します。
    func testLaunchAndLinkStateChangesSynchronizeClassicAdapter() async throws {
        let classicConnected = DiscoveredAdapter(
            id: "classic-id",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothClassic,
            displayName: "OBDLink MX+",
            systemIdentifier: "external-accessory:42",
            isConnected: true,
            connectionState: .connected
        )
        let classicConnecting = DiscoveredAdapter(
            id: "classic-id",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothClassic,
            displayName: "OBDLink MX+",
            systemIdentifier: "external-accessory:42",
            isConnected: true,
            connectionState: .connecting
        )
        let classicPreference = DefaultAdapterPreference(adapter: classicConnected)
        let supervisionHarness = makeSupervisionHarness(defaultAdapter: classicPreference)
        let link = supervisionHarness.link
        let residentState = BLEAdapterLinkResidentDiscoveryState(
            linkState: { link.state },
            activePreference: { classicPreference }
        )
        var eaAccessories: [DiscoveredAdapter] = []
        let settings = makeSettingsModel(
            preference: classicPreference,
            discoverExternalAccessories: { eaAccessories },
            residentConnectedAdapter: { residentState.connectedBluetoothAdapter() }
        )
        let driver = try makeDriver(supervisionHarness: supervisionHarness, settings: settings)

        link.emit(.connecting)
        driver.launch()
        XCTAssertEqual(settings.state.selectedAdapters[.primary], classicConnecting)

        link.emit(.disconnected(.peripheralDisconnected(errorDescription: nil)))
        await waitUntil("切断かつEA未接続時のプライマリー解除") { settings.state.selectedAdapters[.primary] == nil }

        eaAccessories = [classicConnected]
        link.emit(.idle)
        await waitUntil("休止・未接続時のEAフォールバック復元") { settings.state.selectedAdapters[.primary] == classicConnected }

        eaAccessories = []
        link.emit(.ready)
        await waitUntil("ready時の常駐Classic同期") { settings.state.selectedAdapters[.primary] == classicConnected }
    }

    /// デモ BLE 設定時は非同期リンク状態観測が発火しても `selectedAdapters[.primary]` を上書きしないことを検証します。
    ///
    /// 責務: `synchronizeResidentAdapterIfSupported` の `!preference.isDemoAdapter` ガードがデモ選択状態を維持することを確認します。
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

    /// 起動後に既定アダプター設定がシリアルから Bluetooth Classic へ変化した場合、監視更新と常駐リンク同期が連動することを検証します。
    ///
    /// 責務: `observeDefaultAdapterPreference()` 経由の `defaultAdapterPreferenceDidChange()` と `synchronizeResidentAdapterIfSupported` を確認します。
    func testDefaultAdapterPreferenceChangeAfterLaunchDrivesSupervisionAndResidentSync() async throws {
        let serial = DiscoveredAdapter(
            id: "serial-id",
            transportMode: .usb,
            connectionTransport: .serial,
            displayName: "USB OBD",
            systemIdentifier: "/dev/cu.usbserial",
            isConnected: true
        )
        let classicAdapter = DiscoveredAdapter(
            id: "classic-id",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothClassic,
            displayName: "OBDLink MX+",
            systemIdentifier: "external-accessory:42",
            isConnected: true,
            connectionState: .connecting
        )
        let classicPreference = DefaultAdapterPreference(adapter: classicAdapter)
        let preferencePort = FixedIOSDriverPreferencePort(preference: DefaultAdapterPreference(adapter: serial))
        let supervisionHarness = makeSupervisionHarness(defaultAdapter: DefaultAdapterPreference(adapter: serial))
        supervisionHarness.useCase.authenticationDidChange(isSignedIn: true)
        supervisionHarness.useCase.start()

        let residentState = BLEAdapterLinkResidentDiscoveryState(
            linkState: { supervisionHarness.link.state },
            activePreference: { classicPreference }
        )
        let settings = IOSSettingsPresentationModel(
            state: IOSSettingsState(),
            latestDiscovery: LatestAdapterDiscoveryUseCase(
                discoverAdapters: DiscoverAdaptersUseCase(discoveryPort: EmptyIOSDriverDiscoveryPort())
            ),
            defaultAdapterPreference: DefaultAdapterPreferenceUseCase(preferencePort: preferencePort),
            startsDiscoveryOnInit: false,
            residentConnectedAdapter: { residentState.connectedBluetoothAdapter() }
        )
        let driver = try makeDriver(supervisionHarness: supervisionHarness, settings: settings)
        driver.launch()
        XCTAssertEqual(supervisionHarness.link.startedPreferences, [])

        supervisionHarness.preferenceStore.preference = classicPreference
        supervisionHarness.link.emit(.connecting)
        settings.state.defaultAdapterPreference = classicPreference
        await waitUntil("既定アダプター変更による常駐リンク開始と同期") {
            supervisionHarness.link.startedPreferences == [classicPreference]
                && settings.state.selectedAdapters[.primary] == classicAdapter
        }
        XCTAssertEqual(supervisionHarness.link.startedPreferences, [classicPreference])
        XCTAssertEqual(settings.state.selectedAdapters[.primary], classicAdapter)
    }

    /// `launch()` 時に保存済みの実アダプター有無を `automaticRecording.state.hasPrimaryAdapter` へ初期同期することを検証します。
    ///
    /// 責務: 実アダプター設定時は `true`、デモアダプター設定時および未設定時は `false` に揃うことを確認します。
    func testLaunchSynchronizesPrimaryAdapterAvailabilityToAutomaticRecording() throws {
        let bleHarness = makeSupervisionHarness(defaultAdapter: AdapterLinkSupervisionFixtures.blePreference)
        let bleSettings = makeSettingsModel(preference: AdapterLinkSupervisionFixtures.blePreference)
        let bleAutoRecording = makeAutomaticRecordingModel(initialHasPrimaryAdapter: false)
        let bleDriver = try makeDriver(
            supervisionHarness: bleHarness,
            settings: bleSettings,
            automaticRecording: bleAutoRecording
        )
        bleDriver.launch()
        XCTAssertTrue(bleAutoRecording.state.hasPrimaryAdapter)

        let demoPreference = DefaultAdapterPreference(adapter: DemoOBDAdapter.bluetoothCandidate)
        let demoHarness = makeSupervisionHarness(defaultAdapter: demoPreference)
        let demoSettings = makeSettingsModel(preference: demoPreference)
        let demoAutoRecording = makeAutomaticRecordingModel(initialHasPrimaryAdapter: true)
        let demoDriver = try makeDriver(
            supervisionHarness: demoHarness,
            settings: demoSettings,
            automaticRecording: demoAutoRecording
        )
        demoDriver.launch()
        XCTAssertFalse(demoAutoRecording.state.hasPrimaryAdapter)

        let emptyHarness = makeSupervisionHarness(defaultAdapter: nil)
        let emptySettings = makeSettingsModel(preference: nil)
        let emptyAutoRecording = makeAutomaticRecordingModel(initialHasPrimaryAdapter: true)
        let emptyDriver = try makeDriver(
            supervisionHarness: emptyHarness,
            settings: emptySettings,
            automaticRecording: emptyAutoRecording
        )
        emptyDriver.launch()
        XCTAssertFalse(emptyAutoRecording.state.hasPrimaryAdapter)
    }

    /// 起動後にデモアダプターを選択しても `hasPrimaryAdapter == false` を維持することを検証します。
    ///
    /// 責務: `isDemoAdapter == true` の既定アダプター更新を `syncPrimaryAdapterAvailability` が除外することを確認します。
    func testDemoAdapterSelectionAfterLaunchKeepsHasPrimaryAdapterFalse() async throws {
        let demoPreference = DefaultAdapterPreference(adapter: DemoOBDAdapter.bluetoothCandidate)
        XCTAssertTrue(demoPreference.isDemoAdapter)
        let supervisionHarness = makeSupervisionHarness(defaultAdapter: nil)
        let settings = makeSettingsModel(preference: nil)
        let automaticRecording = makeAutomaticRecordingModel()
        let driver = try makeDriver(
            supervisionHarness: supervisionHarness,
            settings: settings,
            automaticRecording: automaticRecording
        )

        driver.launch()
        XCTAssertFalse(automaticRecording.state.hasPrimaryAdapter)

        settings.state.defaultAdapterPreference = demoPreference
        await drainObservationTasks()
        XCTAssertFalse(automaticRecording.state.hasPrimaryAdapter)
    }

    /// 起動後に実 BLE / Classic アダプター設定で `true`、削除（`nil`）およびデモ切替で `false` へ追従することを検証します。
    ///
    /// 責務: `observeDefaultAdapterPreference()` が非デモ実アダプターの追加・削除を `automaticRecording` へ即時同期することを確認します。
    func testRealBLEAndClassicAdapterChangesAndRemovalSyncPrimaryAdapterAvailability() async throws {
        let blePreference = AdapterLinkSupervisionFixtures.blePreference
        let classicPreference = DefaultAdapterPreference(
            adapter: DiscoveredAdapter(
                id: "classic-id",
                transportMode: .bluetooth,
                connectionTransport: .bluetoothClassic,
                displayName: "OBDLink MX+",
                systemIdentifier: "external-accessory:42",
                isConnected: false
            )
        )
        let demoPreference = DefaultAdapterPreference(adapter: DemoOBDAdapter.bluetoothCandidate)
        let supervisionHarness = makeSupervisionHarness(defaultAdapter: nil)
        let settings = makeSettingsModel(preference: nil)
        let automaticRecording = makeAutomaticRecordingModel()
        let driver = try makeDriver(
            supervisionHarness: supervisionHarness,
            settings: settings,
            automaticRecording: automaticRecording
        )

        driver.launch()
        XCTAssertFalse(automaticRecording.state.hasPrimaryAdapter)

        settings.state.defaultAdapterPreference = blePreference
        await waitUntil("実BLEアダプター設定でhasPrimaryAdapterがtrueになる") {
            automaticRecording.state.hasPrimaryAdapter
        }

        settings.state.defaultAdapterPreference = nil
        await waitUntil("既定アダプター削除でhasPrimaryAdapterがfalseになる") {
            !automaticRecording.state.hasPrimaryAdapter
        }

        settings.state.defaultAdapterPreference = classicPreference
        await waitUntil("実Classicアダプター設定でhasPrimaryAdapterがtrueになる") {
            automaticRecording.state.hasPrimaryAdapter
        }

        settings.state.defaultAdapterPreference = demoPreference
        await waitUntil("デモアダプターへの切替でhasPrimaryAdapterがfalseになる") {
            !automaticRecording.state.hasPrimaryAdapter
        }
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

    private func makeAutomaticRecordingModel(
        initialHasPrimaryAdapter: Bool = false
    ) -> AutomaticRecordingPreferenceModel {
        AutomaticRecordingPreferenceModel(
            preference: AutomaticRecordingPreferenceUseCase(
                preferencePort: AutomaticRecordingPreferenceFake(isEnabled: false)
            ),
            promptCompletion: AutomaticRecordingChoicePromptCompletionUseCase(
                completionPort: AutomaticRecordingChoicePromptCompletionFake(isCompleted: false)
            ),
            hasPrimaryAdapter: { initialHasPrimaryAdapter }
        )
    }

    private func makeDriver(
        supervisionHarness: AdapterLinkSupervisionHarness,
        settings: IOSSettingsPresentationModel,
        automaticRecording: AutomaticRecordingPreferenceModel? = nil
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
                adapterLinkSupervision: supervisionDriver,
                automaticRecording: automaticRecording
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
