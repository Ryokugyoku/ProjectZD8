#if os(iOS)
import XCTest
@testable import ProjectZD8

/// `IOSSettingsPresentationModel` の起動時スキャン抑止、デモ同期復元、前面復帰・`.settingsAppeared` 照合、常駐リンク同期ガードを検証します。
@MainActor
final class IOSSettingsPresentationModelResidentSyncTests: XCTestCase {
    /// `startsDiscoveryOnInit: false` ではバックグラウンド起動でも前面起動でも `latestDiscovery` を自動起動しないことを検証します。
    ///
    /// 責務: 起動時二重 `CBCentralManager` 起動および状態復元起動時の Bluetooth 警告抑止を確認します。
    func testStartsDiscoveryOnInitFalseSkipsBluetoothDiscoveryInBackgroundAndForeground() {
        let ble = makeAdapter(id: "ble-id", transport: .bluetoothLowEnergy)
        for isForeground in [false, true] {
            let port = SpyIOSResidentDiscoveryPort()
            var residentFetchCount = 0
            let model = IOSSettingsPresentationModel(
                state: IOSSettingsState(),
                latestDiscovery: LatestAdapterDiscoveryUseCase(discoverAdapters: DiscoverAdaptersUseCase(discoveryPort: port)),
                defaultAdapterPreference: DefaultAdapterPreferenceUseCase(
                    preferencePort: ResidentPreferencePortFake(preference: DefaultAdapterPreference(adapter: ble))
                ),
                startsDiscoveryOnInit: false,
                isForeground: { isForeground },
                residentConnectedAdapter: {
                    residentFetchCount += 1
                    return isForeground ? ble : nil
                }
            )

            XCTAssertEqual(port.discoverCallCount, 0, "isForeground=\(isForeground)")
            XCTAssertEqual(model.state.bluetoothDiscoveryStatus, .idle, "isForeground=\(isForeground)")
            XCTAssertEqual(residentFetchCount, isForeground ? 1 : 0)
            XCTAssertEqual(model.state.selectedAdapters[.primary], isForeground ? ble : nil)
        }
    }

    /// デモアダプター設定時は `startsDiscoveryOnInit: false` の初期復元・サインアウト初期化・前面復帰で `CoreBluetooth` を使わず復元します。
    ///
    /// 責務: `demoBluetoothAdapters` による同期復元と、未検出固定にならない回帰防止を確認します。
    func testStartsDiscoveryOnInitFalseRestoresDemoAdapterSynchronouslyAcrossInitSignOutAndActive() {
        let demo = DemoOBDAdapter.bluetoothCandidate
        let port = SpyIOSResidentDiscoveryPort()
        var isForeground = false
        let model = IOSSettingsPresentationModel(
            state: IOSSettingsState(),
            latestDiscovery: LatestAdapterDiscoveryUseCase(discoverAdapters: DiscoverAdaptersUseCase(discoveryPort: port)),
            defaultAdapterPreference: DefaultAdapterPreferenceUseCase(
                preferencePort: ResidentPreferencePortFake(preference: DefaultAdapterPreference(adapter: demo))
            ),
            startsDiscoveryOnInit: false,
            isForeground: { isForeground },
            demoBluetoothAdapters: { DemoOBDAdapter.bluetoothCandidates }
        )

        XCTAssertEqual(port.discoverCallCount, 0)
        XCTAssertEqual(model.state.defaultAdapterPreference, DefaultAdapterPreference(adapter: demo))
        XCTAssertEqual(model.state.selectedAdapters[.primary], demo)

        model.state.selectedAdapters[.primary] = nil
        isForeground = true
        model.appDidBecomeActive()
        XCTAssertEqual(port.discoverCallCount, 0)
        XCTAssertEqual(model.state.selectedAdapters[.primary], demo)

        model.resetForSignOut()
        XCTAssertEqual(port.discoverCallCount, 0)
        XCTAssertEqual(model.state.selectedAdapters[.primary], demo)
    }

    /// 前面復帰と `.settingsAppeared` で Classic は EA のみ同期照合し、背面時は何もしないことを検証します。
    ///
    /// 責務: Bluetooth Classic 設定時の軽量再照合と `isForeground` 背面ガードを確認します。
    func testAppDidBecomeActiveAndSettingsAppearedRefreshClassicWithoutFullDiscovery() {
        let classic = makeAdapter(id: "classic-id", transport: .bluetoothClassic)
        let port = SpyIOSResidentDiscoveryPort()
        var isForeground = false
        var eaConnected: [DiscoveredAdapter] = [classic]
        var eaCallCount = 0

        let classicModel = IOSSettingsPresentationModel(
            state: IOSSettingsState(),
            latestDiscovery: LatestAdapterDiscoveryUseCase(discoverAdapters: DiscoverAdaptersUseCase(discoveryPort: port)),
            defaultAdapterPreference: DefaultAdapterPreferenceUseCase(
                preferencePort: ResidentPreferencePortFake(preference: DefaultAdapterPreference(adapter: classic))
            ),
            startsDiscoveryOnInit: false,
            isForeground: { isForeground },
            discoverExternalAccessories: {
                eaCallCount += 1
                return eaConnected
            }
        )

        classicModel.appDidBecomeActive()
        classicModel.send(.settingsAppeared)
        XCTAssertEqual(eaCallCount, 0)
        XCTAssertEqual(port.discoverCallCount, 0)
        XCTAssertNil(classicModel.state.selectedAdapters[.primary])

        isForeground = true
        classicModel.appDidBecomeActive()
        XCTAssertEqual(eaCallCount, 1)
        XCTAssertEqual(port.discoverCallCount, 0)
        XCTAssertEqual(classicModel.state.selectedAdapters[.primary], classic)

        eaConnected = []
        classicModel.send(.settingsAppeared)
        XCTAssertEqual(eaCallCount, 2)
        XCTAssertEqual(port.discoverCallCount, 0)
        XCTAssertNil(classicModel.state.selectedAdapters[.primary])
    }

    /// 前面復帰と `.settingsAppeared` で実機 BLE は常駐リンク同期のみを行い、背面時は何もしないことを検証します。
    ///
    /// 責務: 実機 BLE 設定時の二重 `CBCentralManager` 起動抑止と `isForeground` 背面ガードを確認します。
    func testAppDidBecomeActiveAndSettingsAppearedRefreshRealBLEWithoutFullDiscovery() {
        let ble = makeAdapter(id: "ble-id", transport: .bluetoothLowEnergy)
        let port = SpyIOSResidentDiscoveryPort()
        var isForeground = false
        var residentAdapter: DiscoveredAdapter? = ble
        var residentCallCount = 0

        let bleModel = IOSSettingsPresentationModel(
            state: IOSSettingsState(),
            latestDiscovery: LatestAdapterDiscoveryUseCase(discoverAdapters: DiscoverAdaptersUseCase(discoveryPort: port)),
            defaultAdapterPreference: DefaultAdapterPreferenceUseCase(
                preferencePort: ResidentPreferencePortFake(preference: DefaultAdapterPreference(adapter: ble))
            ),
            startsDiscoveryOnInit: false,
            isForeground: { isForeground },
            residentConnectedAdapter: {
                residentCallCount += 1
                return residentAdapter
            }
        )

        bleModel.appDidBecomeActive()
        bleModel.send(.settingsAppeared)
        XCTAssertEqual(residentCallCount, 0)
        XCTAssertEqual(port.discoverCallCount, 0)
        XCTAssertNil(bleModel.state.selectedAdapters[.primary])

        isForeground = true
        bleModel.appDidBecomeActive()
        XCTAssertEqual(residentCallCount, 1)
        XCTAssertEqual(port.discoverCallCount, 0)
        XCTAssertEqual(bleModel.state.selectedAdapters[.primary], ble)

        residentAdapter = nil
        bleModel.send(.settingsAppeared)
        XCTAssertEqual(residentCallCount, 2)
        XCTAssertEqual(port.discoverCallCount, 0)
        XCTAssertNil(bleModel.state.selectedAdapters[.primary])
    }

    /// `synchronizeResidentAdapter(_:)` が Classic・デモ・未設定を上書きせず、一致する実機 BLE だけ反映・解除することを検証します。
    ///
    /// 責務: 非 BLE/デモ保護ガードおよび一致/不一致/未接続反映を確認します。
    func testSynchronizeResidentAdapterGuardsClassicAndDemoAndReflectsMatchingBLE() {
        let classic = makeAdapter(id: "classic-id", transport: .bluetoothClassic)
        let ble = makeAdapter(id: "ble-id", transport: .bluetoothLowEnergy)
        let otherBLE = makeAdapter(id: "other-ble", transport: .bluetoothLowEnergy)
        let demo = DemoOBDAdapter.bluetoothCandidate
        let port = SpyIOSResidentDiscoveryPort()

        let classicModel = IOSSettingsPresentationModel(
            state: IOSSettingsState(),
            latestDiscovery: LatestAdapterDiscoveryUseCase(discoverAdapters: DiscoverAdaptersUseCase(discoveryPort: port)),
            defaultAdapterPreference: DefaultAdapterPreferenceUseCase(
                preferencePort: ResidentPreferencePortFake(preference: DefaultAdapterPreference(adapter: classic))
            ),
            startsDiscoveryOnInit: false,
            discoverExternalAccessories: { [classic] }
        )
        classicModel.synchronizeResidentAdapter(nil)
        classicModel.synchronizeResidentAdapter(ble)
        XCTAssertEqual(classicModel.state.selectedAdapters[.primary], classic)

        let demoModel = IOSSettingsPresentationModel(
            state: IOSSettingsState(),
            latestDiscovery: LatestAdapterDiscoveryUseCase(discoverAdapters: DiscoverAdaptersUseCase(discoveryPort: port)),
            defaultAdapterPreference: DefaultAdapterPreferenceUseCase(
                preferencePort: ResidentPreferencePortFake(preference: DefaultAdapterPreference(adapter: demo))
            ),
            startsDiscoveryOnInit: false,
            demoBluetoothAdapters: { DemoOBDAdapter.bluetoothCandidates }
        )
        demoModel.synchronizeResidentAdapter(nil)
        XCTAssertEqual(demoModel.state.selectedAdapters[.primary], demo)

        let bleModel = IOSSettingsPresentationModel(
            state: IOSSettingsState(),
            latestDiscovery: LatestAdapterDiscoveryUseCase(discoverAdapters: DiscoverAdaptersUseCase(discoveryPort: port)),
            defaultAdapterPreference: DefaultAdapterPreferenceUseCase(
                preferencePort: ResidentPreferencePortFake(preference: DefaultAdapterPreference(adapter: ble))
            ),
            startsDiscoveryOnInit: false
        )
        bleModel.synchronizeResidentAdapter(otherBLE)
        XCTAssertNil(bleModel.state.selectedAdapters[.primary])
        bleModel.synchronizeResidentAdapter(ble)
        XCTAssertEqual(bleModel.state.selectedAdapters[.primary], ble)
        bleModel.synchronizeResidentAdapter(nil)
        XCTAssertNil(bleModel.state.selectedAdapters[.primary])
    }

    private func makeAdapter(id: String, transport: OBDConnectionEndpoint.Transport) -> DiscoveredAdapter {
        DiscoveredAdapter(
            id: id,
            transportMode: .bluetooth,
            connectionTransport: transport,
            displayName: "Adapter \(id)",
            systemIdentifier: id,
            isConnected: true
        )
    }
}

@MainActor
private final class SpyIOSResidentDiscoveryPort: AdapterDiscoveryPort {
    private(set) var discoverCallCount = 0

    func discoverAdapters(for _: AdapterTransportMode) async throws -> [DiscoveredAdapter] {
        discoverCallCount += 1
        return []
    }
}

private final class ResidentPreferencePortFake: DefaultAdapterPreferencePort {
    var preference: DefaultAdapterPreference?

    init(preference: DefaultAdapterPreference?) {
        self.preference = preference
    }

    func load() -> DefaultAdapterPreference? {
        preference
    }

    func save(_ preference: DefaultAdapterPreference) {
        self.preference = preference
    }
}
#endif
