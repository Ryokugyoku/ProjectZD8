#if os(iOS)
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `IOSSettingsAdapterSynchronizer` の既定アダプター復元・保存・前面同期・常駐リンク照合を検証します。
@MainActor
final class IOSSettingsAdapterSynchronizerTests: XCTestCase {
    /// 保存済み設定がない場合は復元せず `false` を返し、状態を維持することを検証します。
    ///
    /// 責務: 永続化設定が未保存の初期起動時に既定設定とフル探索開始フラグが誤って立たないことを確認します。
    func testRestoreDefaultAdapterReturnsFalseWhenNoPreferenceSaved() {
        let synchronizer = makeSynchronizer(loadedPreference: nil, startsDiscoveryOnInit: true, isForeground: { true })
        var state = IOSSettingsState()

        let shouldStartDiscovery = synchronizer.restoreDefaultAdapter(into: &state)

        XCTAssertFalse(shouldStartDiscovery)
        XCTAssertNil(state.defaultAdapterPreference)
        XCTAssertNil(state.selectedAdapters[.primary])
    }

    /// `startsDiscoveryOnInit: true` では前面時のみフルBluetooth探索開始を指示することを検証します。
    ///
    /// 責務: 起動時設定復元後の探索開始要否が `isForeground()` の判定に従って切り替わることを確認します。
    func testRestoreDefaultAdapterWithDiscoveryOnInitReflectsForegroundState() {
        let ble = makeAdapter(id: "ble-1", transport: .bluetoothLowEnergy)
        let preference = DefaultAdapterPreference(adapter: ble)
        var isForeground = true
        let synchronizer = makeSynchronizer(
            loadedPreference: preference,
            startsDiscoveryOnInit: true,
            isForeground: { isForeground }
        )

        var foregroundState = IOSSettingsState()
        XCTAssertTrue(synchronizer.restoreDefaultAdapter(into: &foregroundState))
        XCTAssertEqual(foregroundState.defaultAdapterPreference, preference)

        isForeground = false
        var backgroundState = IOSSettingsState()
        XCTAssertFalse(synchronizer.restoreDefaultAdapter(into: &backgroundState))
        XCTAssertEqual(backgroundState.defaultAdapterPreference, preference)
    }

    /// `startsDiscoveryOnInit: false` ではデモ候補を同期復元し、非デモは前面時のみ常駐同期することを検証します。
    ///
    /// 責務: フルBluetooth探索を自動開始しない構成での初期同期分岐とクロージャ欠落時の安全性を確認します。
    func testRestoreDefaultAdapterWithDiscoveryDisabledSyncsDemoAndNonDemo() {
        let demo = DemoOBDAdapter.bluetoothCandidate
        var demoState = IOSSettingsState()
        let demoSync = makeSynchronizer(
            loadedPreference: DefaultAdapterPreference(adapter: demo),
            startsDiscoveryOnInit: false,
            isForeground: { false },
            demoBluetoothAdapters: { DemoOBDAdapter.bluetoothCandidates }
        )
        XCTAssertFalse(demoSync.restoreDefaultAdapter(into: &demoState))
        XCTAssertEqual(demoState.selectedAdapters[.primary], demo)

        var missingClosureState = IOSSettingsState()
        missingClosureState.selectedAdapters[.primary] = demo
        let noDemoClosureSync = makeSynchronizer(
            loadedPreference: DefaultAdapterPreference(adapter: demo),
            startsDiscoveryOnInit: false,
            isForeground: { true },
            demoBluetoothAdapters: nil
        )
        XCTAssertFalse(noDemoClosureSync.restoreDefaultAdapter(into: &missingClosureState))
        XCTAssertEqual(missingClosureState.selectedAdapters[.primary], demo)

        let ble = makeAdapter(id: "ble-1", transport: .bluetoothLowEnergy)
        var isForeground = false
        var residentCallCount = 0
        let bleSync = makeSynchronizer(
            loadedPreference: DefaultAdapterPreference(adapter: ble),
            startsDiscoveryOnInit: false,
            isForeground: { isForeground },
            residentConnectedAdapter: {
                residentCallCount += 1
                return ble
            }
        )
        var backgroundBleState = IOSSettingsState()
        XCTAssertFalse(bleSync.restoreDefaultAdapter(into: &backgroundBleState))
        XCTAssertEqual(residentCallCount, 0)
        XCTAssertNil(backgroundBleState.selectedAdapters[.primary])

        isForeground = true
        var foregroundBleState = IOSSettingsState()
        XCTAssertFalse(bleSync.restoreDefaultAdapter(into: &foregroundBleState))
        XCTAssertEqual(residentCallCount, 1)
        XCTAssertEqual(foregroundBleState.selectedAdapters[.primary], ble)
    }

    /// プライマリー既定設定の保存が永続境界と表示状態の双方を更新することを検証します。
    ///
    /// 責務: `savePrimaryPreference` が保存後の `DefaultAdapterPreference` を状態へ反映することを確認します。
    func testSavePrimaryPreferencePersistsAndUpdatesState() {
        let adapter = makeAdapter(id: "primary-1", transport: .bluetoothLowEnergy)
        let preferencePort = SynchronizerPreferencePortFake(loadedPreference: nil)
        let synchronizer = IOSSettingsAdapterSynchronizer(
            defaultAdapterPreference: DefaultAdapterPreferenceUseCase(preferencePort: preferencePort),
            startsDiscoveryOnInit: false,
            isForeground: { true },
            discoverExternalAccessories: nil,
            residentConnectedAdapter: nil,
            demoBluetoothAdapters: nil
        )
        var state = IOSSettingsState()

        synchronizer.savePrimaryPreference(for: adapter, into: &state)

        let expected = DefaultAdapterPreference(adapter: adapter)
        XCTAssertEqual(preferencePort.savedPreference, expected)
        XCTAssertEqual(state.defaultAdapterPreference, expected)
    }

    /// 背面状態または既定設定なしでは前面再照合を実行せず、外部取得クロージャも呼ばないことを検証します。
    ///
    /// 責務: バックグラウンド遷移中の不要なアダプター再照合と状態破壊を防ぐガードを確認します。
    func testRefreshForCurrentPreferenceSkipsWhenBackgroundOrNoPreference() {
        let ble = makeAdapter(id: "ble-1", transport: .bluetoothLowEnergy)
        var isForeground = false
        var callCount = 0
        let synchronizer = makeSynchronizer(
            loadedPreference: nil,
            startsDiscoveryOnInit: false,
            isForeground: { isForeground },
            discoverExternalAccessories: { callCount += 1; return [ble] },
            residentConnectedAdapter: { callCount += 1; return ble },
            demoBluetoothAdapters: { callCount += 1; return [ble] }
        )

        var backgroundState = IOSSettingsState()
        backgroundState.defaultAdapterPreference = DefaultAdapterPreference(adapter: ble)
        synchronizer.refreshForCurrentPreferenceIfReady(into: &backgroundState)
        XCTAssertEqual(callCount, 0)
        XCTAssertNil(backgroundState.selectedAdapters[.primary])

        isForeground = true
        var noPrefState = IOSSettingsState()
        synchronizer.refreshForCurrentPreferenceIfReady(into: &noPrefState)
        XCTAssertEqual(callCount, 0)
        XCTAssertNil(noPrefState.selectedAdapters[.primary])
    }

    /// 前面再照合がデモ・BLE・Classic・シリアルの通信方式ごとに適切な同期処理へ分岐することを検証します。
    ///
    /// 責務: 前面状態での通信方式別ディスパッチとシリアル設定非上書きを確認します。
    func testRefreshForCurrentPreferenceDispatchesByTransportAndDemoMode() {
        let demo = DemoOBDAdapter.bluetoothCandidate
        let ble = makeAdapter(id: "ble-1", transport: .bluetoothLowEnergy)
        let classic = makeAdapter(id: "classic-1", transport: .bluetoothClassic)
        let serial = makeAdapter(id: "serial-1", transport: .serial, transportMode: .usb)
        var demoCandidates: [DiscoveredAdapter] = []

        let synchronizer = makeSynchronizer(
            loadedPreference: nil,
            startsDiscoveryOnInit: false,
            isForeground: { true },
            discoverExternalAccessories: { [classic] },
            residentConnectedAdapter: { ble },
            demoBluetoothAdapters: { demoCandidates }
        )

        var demoState = IOSSettingsState()
        demoState.defaultAdapterPreference = DefaultAdapterPreference(adapter: demo)
        demoState.selectedAdapters[.primary] = demo
        synchronizer.refreshForCurrentPreferenceIfReady(into: &demoState)
        XCTAssertNil(demoState.selectedAdapters[.primary])
        demoCandidates = DemoOBDAdapter.bluetoothCandidates
        synchronizer.refreshForCurrentPreferenceIfReady(into: &demoState)
        XCTAssertEqual(demoState.selectedAdapters[.primary], demo)

        var bleState = IOSSettingsState()
        bleState.defaultAdapterPreference = DefaultAdapterPreference(adapter: ble)
        synchronizer.refreshForCurrentPreferenceIfReady(into: &bleState)
        XCTAssertEqual(bleState.selectedAdapters[.primary], ble)

        var classicState = IOSSettingsState()
        classicState.defaultAdapterPreference = DefaultAdapterPreference(adapter: classic)
        synchronizer.refreshForCurrentPreferenceIfReady(into: &classicState)
        XCTAssertEqual(classicState.selectedAdapters[.primary], classic)

        var serialState = IOSSettingsState()
        serialState.defaultAdapterPreference = DefaultAdapterPreference(adapter: serial)
        serialState.selectedAdapters[.primary] = serial
        synchronizer.refreshForCurrentPreferenceIfReady(into: &serialState)
        XCTAssertEqual(serialState.selectedAdapters[.primary], serial)
    }

    /// 引数なし `synchronizeResidentAdapter` のガード条件と常駐・EAフォールバック分岐を検証します。
    ///
    /// 責務: 既定設定なし・デモ・シリアル・クロージャ欠落時の保護と Classic フォールバックを確認します。
    func testSynchronizeResidentAdapterWithoutArgGuardsAndDispatches() {
        let ble = makeAdapter(id: "ble-1", transport: .bluetoothLowEnergy)
        let classic = makeAdapter(id: "classic-1", transport: .bluetoothClassic)
        let serial = makeAdapter(id: "serial-1", transport: .serial, transportMode: .usb)
        let demo = DemoOBDAdapter.bluetoothCandidate
        var eaCallCount = 0

        let noResidentSync = makeSynchronizer(
            loadedPreference: nil,
            startsDiscoveryOnInit: false,
            isForeground: { true },
            discoverExternalAccessories: {
                eaCallCount += 1
                return [classic]
            },
            residentConnectedAdapter: nil
        )

        var emptyPrefState = IOSSettingsState()
        emptyPrefState.selectedAdapters[.primary] = ble
        noResidentSync.synchronizeResidentAdapter(into: &emptyPrefState)
        XCTAssertEqual(emptyPrefState.selectedAdapters[.primary], ble)

        var demoState = IOSSettingsState()
        demoState.defaultAdapterPreference = DefaultAdapterPreference(adapter: demo)
        demoState.selectedAdapters[.primary] = demo
        noResidentSync.synchronizeResidentAdapter(into: &demoState)
        XCTAssertEqual(demoState.selectedAdapters[.primary], demo)

        var bleWithoutClosureState = IOSSettingsState()
        bleWithoutClosureState.defaultAdapterPreference = DefaultAdapterPreference(adapter: ble)
        bleWithoutClosureState.selectedAdapters[.primary] = ble
        noResidentSync.synchronizeResidentAdapter(into: &bleWithoutClosureState)
        XCTAssertEqual(bleWithoutClosureState.selectedAdapters[.primary], ble)

        var classicFallbackState = IOSSettingsState()
        classicFallbackState.defaultAdapterPreference = DefaultAdapterPreference(adapter: classic)
        noResidentSync.synchronizeResidentAdapter(into: &classicFallbackState)
        XCTAssertEqual(eaCallCount, 1)
        XCTAssertEqual(classicFallbackState.selectedAdapters[.primary], classic)

        var serialState = IOSSettingsState()
        serialState.defaultAdapterPreference = DefaultAdapterPreference(adapter: serial)
        serialState.selectedAdapters[.primary] = serial
        noResidentSync.synchronizeResidentAdapter(into: &serialState)
        XCTAssertEqual(serialState.selectedAdapters[.primary], serial)
    }

    /// 引数付き `synchronizeResidentAdapter(_:)` が BLE 一致・不一致・`nil` と保護対象を正しく扱うことを検証します。
    ///
    /// 責務: 一致時のみプライマリーへ反映し、デモ・シリアル・設定未保存を上書きしないことを確認します。
    func testSynchronizeResidentAdapterWithArgHandlesBLEClassicSerialAndDemo() {
        let ble = makeAdapter(id: "ble-1", transport: .bluetoothLowEnergy)
        let otherBLE = makeAdapter(id: "ble-2", transport: .bluetoothLowEnergy)
        let demo = DemoOBDAdapter.bluetoothCandidate
        let serial = makeAdapter(id: "serial-1", transport: .serial, transportMode: .usb)
        let synchronizer = makeSynchronizer(loadedPreference: nil, startsDiscoveryOnInit: false, isForeground: { true })

        var noPrefState = IOSSettingsState()
        noPrefState.selectedAdapters[.primary] = ble
        synchronizer.synchronizeResidentAdapter(otherBLE, into: &noPrefState)
        XCTAssertEqual(noPrefState.selectedAdapters[.primary], ble)

        var demoState = IOSSettingsState()
        demoState.defaultAdapterPreference = DefaultAdapterPreference(adapter: demo)
        demoState.selectedAdapters[.primary] = demo
        synchronizer.synchronizeResidentAdapter(nil, into: &demoState)
        XCTAssertEqual(demoState.selectedAdapters[.primary], demo)

        var serialState = IOSSettingsState()
        serialState.defaultAdapterPreference = DefaultAdapterPreference(adapter: serial)
        serialState.selectedAdapters[.primary] = serial
        synchronizer.synchronizeResidentAdapter(nil, into: &serialState)
        XCTAssertEqual(serialState.selectedAdapters[.primary], serial)

        var bleState = IOSSettingsState()
        bleState.defaultAdapterPreference = DefaultAdapterPreference(adapter: ble)
        synchronizer.synchronizeResidentAdapter(ble, into: &bleState)
        XCTAssertEqual(bleState.selectedAdapters[.primary], ble)
        synchronizer.synchronizeResidentAdapter(otherBLE, into: &bleState)
        XCTAssertNil(bleState.selectedAdapters[.primary])
        synchronizer.synchronizeResidentAdapter(ble, into: &bleState)
        synchronizer.synchronizeResidentAdapter(nil, into: &bleState)
        XCTAssertNil(bleState.selectedAdapters[.primary])
    }

    /// Bluetooth Classic では常駐候補優先・不一致または `nil` 時 EA フォールバック・EA 欠落時クリアを行うことを検証します。
    ///
    /// 責務: Classic 同期の優先順位と `discoverExternalAccessories == nil` 時の未検出遷移を確認します。
    func testSynchronizeResidentAdapterClassicFallsBackToExternalAccessories() {
        let classic = makeAdapter(id: "classic-1", transport: .bluetoothClassic, connectionState: .connected)
        let classicConnecting = makeAdapter(id: "classic-1", transport: .bluetoothClassic, connectionState: .connecting)
        let otherClassic = makeAdapter(id: "classic-other", transport: .bluetoothClassic)
        var eaAdapters: [DiscoveredAdapter] = [classic]
        var eaCallCount = 0

        let withEASync = makeSynchronizer(
            loadedPreference: nil,
            startsDiscoveryOnInit: false,
            isForeground: { true },
            discoverExternalAccessories: {
                eaCallCount += 1
                return eaAdapters
            }
        )

        var state = IOSSettingsState()
        state.defaultAdapterPreference = DefaultAdapterPreference(adapter: classic)

        withEASync.synchronizeResidentAdapter(classicConnecting, into: &state)
        XCTAssertEqual(eaCallCount, 0)
        XCTAssertEqual(state.selectedAdapters[.primary], classicConnecting)

        withEASync.synchronizeResidentAdapter(otherClassic, into: &state)
        XCTAssertEqual(eaCallCount, 1)
        XCTAssertEqual(state.selectedAdapters[.primary], classic)

        eaAdapters = []
        withEASync.synchronizeResidentAdapter(nil, into: &state)
        XCTAssertEqual(eaCallCount, 2)
        XCTAssertNil(state.selectedAdapters[.primary])

        let withoutEASync = makeSynchronizer(
            loadedPreference: nil,
            startsDiscoveryOnInit: false,
            isForeground: { true },
            discoverExternalAccessories: nil
        )
        state.selectedAdapters[.primary] = classic
        withoutEASync.synchronizeResidentAdapter(nil, into: &state)
        XCTAssertNil(state.selectedAdapters[.primary])
    }

    /// 最新探索結果の照合で一致候補の反映と設定未保存・不一致時のクリアが行われることを検証します。
    ///
    /// 責務: `synchronizeDetectedDefaultAdapter` が古いプライマリー残留を防ぎ一致候補だけを反映することを確認します。
    func testSynchronizeDetectedDefaultAdapterMatchesOrClearsPrimary() {
        let saved = makeAdapter(id: "ble-saved", transport: .bluetoothLowEnergy)
        let other = makeAdapter(id: "ble-other", transport: .bluetoothLowEnergy)
        let synchronizer = makeSynchronizer(loadedPreference: nil, startsDiscoveryOnInit: false, isForeground: { true })

        var noPrefState = IOSSettingsState()
        noPrefState.selectedAdapters[.primary] = saved
        synchronizer.synchronizeDetectedDefaultAdapter(with: [saved], into: &noPrefState)
        XCTAssertNil(noPrefState.selectedAdapters[.primary])

        var state = IOSSettingsState()
        state.defaultAdapterPreference = DefaultAdapterPreference(adapter: saved)
        synchronizer.synchronizeDetectedDefaultAdapter(with: [other, saved], into: &state)
        XCTAssertEqual(state.selectedAdapters[.primary], saved)

        synchronizer.synchronizeDetectedDefaultAdapter(with: [other], into: &state)
        XCTAssertNil(state.selectedAdapters[.primary])
    }

    /// テスト対象の `IOSSettingsAdapterSynchronizer` を生成します。
    ///
    /// 責務: 既定アダプター同期の検証に必要なテスト用依存を注入した同期コーディネーターを構築します。
    private func makeSynchronizer(
        loadedPreference: DefaultAdapterPreference?,
        startsDiscoveryOnInit: Bool,
        isForeground: @escaping @MainActor () -> Bool,
        discoverExternalAccessories: (@MainActor () -> [DiscoveredAdapter])? = nil,
        residentConnectedAdapter: (@MainActor () -> DiscoveredAdapter?)? = nil,
        demoBluetoothAdapters: (@MainActor () -> [DiscoveredAdapter])? = nil
    ) -> IOSSettingsAdapterSynchronizer {
        IOSSettingsAdapterSynchronizer(
            defaultAdapterPreference: DefaultAdapterPreferenceUseCase(
                preferencePort: SynchronizerPreferencePortFake(loadedPreference: loadedPreference)
            ),
            startsDiscoveryOnInit: startsDiscoveryOnInit,
            isForeground: isForeground,
            discoverExternalAccessories: discoverExternalAccessories,
            residentConnectedAdapter: residentConnectedAdapter,
            demoBluetoothAdapters: demoBluetoothAdapters
        )
    }

    /// テスト用の `DiscoveredAdapter` を生成します。
    ///
    /// 責務: 通信方式と接続状態を指定したテスト用アダプター候補を構築します。
    private func makeAdapter(
        id: String,
        transport: OBDConnectionEndpoint.Transport,
        transportMode: AdapterTransportMode = .bluetooth,
        connectionState: DiscoveredAdapterConnectionState = .connected
    ) -> DiscoveredAdapter {
        DiscoveredAdapter(
            id: id,
            transportMode: transportMode,
            connectionTransport: transport,
            displayName: "Adapter \(id)",
            systemIdentifier: id,
            isConnected: connectionState == .connected,
            connectionState: connectionState
        )
    }
}

/// `IOSSettingsAdapterSynchronizerTests` 用の既定アダプター設定保存フェイクです。
private final class SynchronizerPreferencePortFake: DefaultAdapterPreferencePort {
    /// 読み込み時に返す設定値です。
    var loadedPreference: DefaultAdapterPreference?

    /// 最後に保存された設定値です。
    private(set) var savedPreference: DefaultAdapterPreference?

    /// 初期読み込み値を指定してフェイクを生成します。
    ///
    /// 責務: テストケースごとに初期保存状態を固定します。
    init(loadedPreference: DefaultAdapterPreference?) {
        self.loadedPreference = loadedPreference
    }

    /// 保存済みデフォルト設定を返します。
    ///
    /// 責務: 保持している設定値を復元結果として返却します。
    func load() -> DefaultAdapterPreference? {
        loadedPreference
    }

    /// デフォルト設定を保存します。
    ///
    /// 責務: 渡された設定値を記録し、以後の `load()` でも返せるよう保持します。
    func save(_ preference: DefaultAdapterPreference) {
        savedPreference = preference
        loadedPreference = preference
    }
}
#endif
