#if os(iOS)
import XCTest
@testable import ProjectZD8
import ZD8Domain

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

    /// 前面復帰と `.settingsAppeared` で Classic は常駐リンク優先＋未接続/休止時 `discoverExternalAccessories` フォールバックを行い、背面時は何もしないことを検証します。
    ///
    /// 責務: Bluetooth Classic 設定時の常駐リンク優先、EA フォールバック、`isForeground` 背面ガード、フル探索抑止を確認します。
    func testAppDidBecomeActiveAndSettingsAppearedRefreshClassicWithoutFullDiscovery() {
        let classic = makeAdapter(id: "classic-id", transport: .bluetoothClassic, connectionState: .connected)
        let classicConnecting = makeAdapter(id: "classic-id", transport: .bluetoothClassic, connectionState: .connecting)
        let port = SpyIOSResidentDiscoveryPort()
        var isForeground = false
        var residentClassic: DiscoveredAdapter? = classicConnecting
        var residentCallCount = 0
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
            },
            residentConnectedAdapter: {
                residentCallCount += 1
                return residentClassic
            }
        )

        classicModel.appDidBecomeActive()
        classicModel.send(.settingsAppeared)
        XCTAssertEqual(residentCallCount, 0)
        XCTAssertEqual(eaCallCount, 0)
        XCTAssertEqual(port.discoverCallCount, 0)
        XCTAssertNil(classicModel.state.selectedAdapters[.primary])

        // 常駐リンク候補がある場合は EA 照合より優先して反映される
        isForeground = true
        classicModel.appDidBecomeActive()
        XCTAssertEqual(residentCallCount, 1)
        XCTAssertEqual(eaCallCount, 0)
        XCTAssertEqual(port.discoverCallCount, 0)
        XCTAssertEqual(classicModel.state.selectedAdapters[.primary], classicConnecting)

        // 常駐リンクが nil（休止・未接続）時は EA 接続済み一覧へフォールバックする
        residentClassic = nil
        classicModel.send(.settingsAppeared)
        XCTAssertEqual(residentCallCount, 2)
        XCTAssertEqual(eaCallCount, 1)
        XCTAssertEqual(port.discoverCallCount, 0)
        XCTAssertEqual(classicModel.state.selectedAdapters[.primary], classic)

        // EA 側も空になれば未検出へ戻る
        eaConnected = []
        classicModel.send(.settingsAppeared)
        XCTAssertEqual(residentCallCount, 3)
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

    /// `synchronizeResidentAdapter(_:)` がデモ・シリアルを上書きせず、Classic（EAフォールバック付き）・実機 BLE の一致候補を反映・解除することを検証します。
    ///
    /// 責務: デモ/シリアル保護ガード、Classic の常駐優先・EAフォールバック、および BLE 一致/不一致/未接続反映を確認します。
    func testSynchronizeResidentAdapterGuardsDemoAndSerialAndReflectsBLEAndClassic() {
        let classicEA = makeAdapter(id: "classic-id", transport: .bluetoothClassic, connectionState: .connected)
        let classicConnecting = makeAdapter(id: "classic-id", transport: .bluetoothClassic, connectionState: .connecting)
        let ble = makeAdapter(id: "ble-id", transport: .bluetoothLowEnergy)
        let otherBLE = makeAdapter(id: "other-ble", transport: .bluetoothLowEnergy)
        let demo = DemoOBDAdapter.bluetoothCandidate
        let serial = DiscoveredAdapter(
            id: "serial-id",
            transportMode: .usb,
            connectionTransport: .serial,
            displayName: "USB Serial",
            systemIdentifier: "/dev/cu.usbserial",
            isConnected: true
        )

        let classicModel = makeSyncModel(preference: DefaultAdapterPreference(adapter: classicEA), discoverEA: { [classicEA] })
        classicModel.synchronizeResidentAdapter(classicConnecting)
        XCTAssertEqual(classicModel.state.selectedAdapters[.primary], classicConnecting)
        classicModel.synchronizeResidentAdapter(nil)
        XCTAssertEqual(classicModel.state.selectedAdapters[.primary], classicEA)
        classicModel.synchronizeResidentAdapter(ble)
        XCTAssertEqual(classicModel.state.selectedAdapters[.primary], classicEA)

        let classicWithoutEA = makeSyncModel(preference: DefaultAdapterPreference(adapter: classicEA))
        classicWithoutEA.synchronizeResidentAdapter(classicConnecting)
        XCTAssertEqual(classicWithoutEA.state.selectedAdapters[.primary], classicConnecting)
        classicWithoutEA.synchronizeResidentAdapter(nil)
        XCTAssertNil(classicWithoutEA.state.selectedAdapters[.primary])

        let demoModel = makeSyncModel(
            preference: DefaultAdapterPreference(adapter: demo),
            demoAdapters: { DemoOBDAdapter.bluetoothCandidates }
        )
        demoModel.synchronizeResidentAdapter(nil)
        XCTAssertEqual(demoModel.state.selectedAdapters[.primary], demo)

        let serialModel = makeSyncModel(preference: DefaultAdapterPreference(adapter: serial))
        serialModel.state.selectedAdapters[.primary] = serial
        serialModel.synchronizeResidentAdapter(ble)
        XCTAssertEqual(serialModel.state.selectedAdapters[.primary], serial)
        serialModel.synchronizeResidentAdapter(nil)
        XCTAssertEqual(serialModel.state.selectedAdapters[.primary], serial)
        serialModel.appDidBecomeActive()
        XCTAssertEqual(serialModel.state.selectedAdapters[.primary], serial)

        let bleModel = makeSyncModel(preference: DefaultAdapterPreference(adapter: ble))
        bleModel.synchronizeResidentAdapter(otherBLE)
        XCTAssertNil(bleModel.state.selectedAdapters[.primary])
        bleModel.synchronizeResidentAdapter(ble)
        XCTAssertEqual(bleModel.state.selectedAdapters[.primary], ble)
        bleModel.synchronizeResidentAdapter(nil)
        XCTAssertNil(bleModel.state.selectedAdapters[.primary])
    }

    /// 引数なし `synchronizeResidentAdapter()` が注入済み常駐クロージャと EA フォールバックへ正しく転送することを検証します。
    ///
    /// 責務: 公開メソッド `synchronizeResidentAdapter()` 単体で BLE 同期・Classic EA フォールバック・デモ非上書きが完結することを確認します。
    func testSynchronizeResidentAdapterWithoutArgumentsReadsInjectedResidentAndFallback() {
        let ble = makeAdapter(id: "ble-id", transport: .bluetoothLowEnergy)
        let classicEA = makeAdapter(id: "classic-id", transport: .bluetoothClassic, connectionState: .connected)
        let demo = DemoOBDAdapter.bluetoothCandidate

        var residentBLE: DiscoveredAdapter? = ble
        var bleFetchCount = 0
        let bleModel = makeSyncModel(
            preference: DefaultAdapterPreference(adapter: ble),
            isForeground: { false },
            residentConnectedAdapter: {
                bleFetchCount += 1
                return residentBLE
            }
        )
        XCTAssertNil(bleModel.state.selectedAdapters[.primary])
        bleModel.synchronizeResidentAdapter()
        XCTAssertEqual(bleFetchCount, 1)
        XCTAssertEqual(bleModel.state.selectedAdapters[.primary], ble)

        residentBLE = nil
        bleModel.synchronizeResidentAdapter()
        XCTAssertEqual(bleFetchCount, 2)
        XCTAssertNil(bleModel.state.selectedAdapters[.primary])

        let classicModel = makeSyncModel(
            preference: DefaultAdapterPreference(adapter: classicEA),
            isForeground: { false },
            discoverEA: { [classicEA] },
            residentConnectedAdapter: { nil }
        )
        XCTAssertNil(classicModel.state.selectedAdapters[.primary])
        classicModel.synchronizeResidentAdapter()
        XCTAssertEqual(classicModel.state.selectedAdapters[.primary], classicEA)

        var demoResidentCount = 0
        let demoModel = makeSyncModel(
            preference: DefaultAdapterPreference(adapter: demo),
            isForeground: { false },
            residentConnectedAdapter: {
                demoResidentCount += 1
                return nil
            },
            demoAdapters: { DemoOBDAdapter.bluetoothCandidates }
        )
        demoModel.synchronizeResidentAdapter()
        XCTAssertEqual(demoResidentCount, 0)
        XCTAssertEqual(demoModel.state.selectedAdapters[.primary], demo)
    }

    private func makeSyncModel(
        preference: DefaultAdapterPreference?,
        isForeground: @escaping @MainActor () -> Bool = { true },
        discoverEA: (@MainActor () -> [DiscoveredAdapter])? = nil,
        residentConnectedAdapter: (@MainActor () -> DiscoveredAdapter?)? = nil,
        demoAdapters: (@MainActor () -> [DiscoveredAdapter])? = nil
    ) -> IOSSettingsPresentationModel {
        IOSSettingsPresentationModel(
            state: IOSSettingsState(),
            latestDiscovery: LatestAdapterDiscoveryUseCase(
                discoverAdapters: DiscoverAdaptersUseCase(discoveryPort: SpyIOSResidentDiscoveryPort())
            ),
            defaultAdapterPreference: DefaultAdapterPreferenceUseCase(
                preferencePort: ResidentPreferencePortFake(preference: preference)
            ),
            startsDiscoveryOnInit: false,
            isForeground: isForeground,
            discoverExternalAccessories: discoverEA,
            residentConnectedAdapter: residentConnectedAdapter,
            demoBluetoothAdapters: demoAdapters
        )
    }

    private func makeAdapter(
        id: String,
        transport: OBDConnectionEndpoint.Transport,
        connectionState: DiscoveredAdapterConnectionState = .connected
    ) -> DiscoveredAdapter {
        DiscoveredAdapter(
            id: id,
            transportMode: .bluetooth,
            connectionTransport: transport,
            displayName: "Adapter \(id)",
            systemIdentifier: id,
            isConnected: connectionState == .connected,
            connectionState: connectionState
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
