#if os(iOS)
import Foundation
import Observation
import ZD8Domain

/// iOS設定画面の操作をBluetooth探索ユースケースと表示状態へ変換します。
@MainActor
@Observable
final class IOSSettingsPresentationModel {
    /// 設定画面が描画する現在の表示状態です。
    var state: IOSSettingsState

    /// 最新要求だけを通知するBluetooth候補探索ユースケースです。
    @ObservationIgnored
    private let latestDiscovery: LatestAdapterDiscoveryUseCase

    /// 既定アダプターの復元・保存・同期を担う同期コーディネーターです。
    @ObservationIgnored
    private var adapterSynchronizer: IOSSettingsAdapterSynchronizer

    /// 初期表示状態と探索ユースケースを注入してモデルを生成します。
    ///
    /// 責務: iOS設定画面の表示状態をBluetooth探索とデフォルト設定のユースケースへ結び付けます。
    /// - Parameters:
    ///   - state: 設定画面の初期表示状態。
    ///   - latestDiscovery: 最新要求だけを通知するBluetooth候補探索ユースケース。
    ///   - defaultAdapterPreference: デフォルト設定の保存、復元、検出照合を行うユースケース。
    ///   - startsDiscoveryOnInit: 初期化・リセット時にBluetooth探索を開始するか。既定は `true`。
    ///   - isForeground: 前面判定クロージャ。既定は常に `true`。
    ///   - discoverExternalAccessories: ExternalAccessory の軽量同期取得クロージャ。
    ///   - residentConnectedAdapter: 常駐リンク状態の同期取得クロージャ。
    ///   - demoBluetoothAdapters: デモBluetooth候補の同期取得クロージャ。
    init(
        state: IOSSettingsState,
        latestDiscovery: LatestAdapterDiscoveryUseCase,
        defaultAdapterPreference: DefaultAdapterPreferenceUseCase,
        startsDiscoveryOnInit: Bool = true,
        isForeground: @escaping @MainActor () -> Bool = { true },
        discoverExternalAccessories: (@MainActor () -> [DiscoveredAdapter])? = nil,
        residentConnectedAdapter: (@MainActor () -> DiscoveredAdapter?)? = nil,
        demoBluetoothAdapters: (@MainActor () -> [DiscoveredAdapter])? = nil
    ) {
        self.state = state
        self.latestDiscovery = latestDiscovery
        self.adapterSynchronizer = IOSSettingsAdapterSynchronizer(
            defaultAdapterPreference: defaultAdapterPreference,
            startsDiscoveryOnInit: startsDiscoveryOnInit,
            isForeground: isForeground,
            discoverExternalAccessories: discoverExternalAccessories,
            residentConnectedAdapter: residentConnectedAdapter,
            demoBluetoothAdapters: demoBluetoothAdapters
        )
        restoreDefaultAdapter()
    }

    /// 設定画面から受け取った操作を表示状態またはBluetooth探索へ反映します。
    ///
    /// 責務: 1件のiOS設定操作を対応する表示状態遷移と副作用実行へ変換します。
    /// - Parameter action: 設定画面から通知された型付き操作。
    func send(_ action: IOSSettingsAction) {
        let effects = IOSSettingsActionTransition.apply(action, to: &state)
        applyEffects(effects)
    }

    /// アプリの前面復帰時に、既定アダプター方式に応じた軽量な状態同期・再照合を行います。
    ///
    /// 責務: デモ設定時はデモ候補を、非デモ BLE / Classic 設定時は常駐リンクおよび Classic フォールバックを同期して
    /// 二重 `CBCentralManager` スキャンによる競合を防ぎます。
    func appDidBecomeActive() {
        adapterSynchronizer.refreshForCurrentPreferenceIfReady(into: &state)
    }

    /// 常駐Bluetoothリンクの最新接続中候補をプライマリー選択状態へ同期します。
    ///
    /// 責務: 非デモのBLE・Bluetooth Classic設定時に、常駐リンク参照またはClassicフォールバック照合を用いてプライマリー状態を更新します。
    func synchronizeResidentAdapter() {
        adapterSynchronizer.synchronizeResidentAdapter(into: &state)
    }

    /// 指定された常駐Bluetoothリンクの接続中候補をプライマリー選択状態へ反映します。
    ///
    /// 責務: 既定アダプターが非デモのBLEまたはBluetooth Classicの場合に `selectedAdapters[.primary]` を更新します。
    /// Classicでは常駐リンク候補を優先し、`nil` または不一致時はExternalAccessoryの接続済み一覧へフォールバックして
    /// 常駐リンク休止中やエラー時に未検出へ落ちることを防ぎます。デモ・シリアル設定は上書きしません。
    /// - Parameter adapter: 常駐リンクが接続・探索・接続試行中として返す候補。未接続時は `nil`。
    func synchronizeResidentAdapter(_ adapter: DiscoveredAdapter?) {
        adapterSynchronizer.synchronizeResidentAdapter(adapter, into: &state)
    }

    /// サインアウト時に進行中の探索を停止し、表示状態を初期値へ戻して既定アダプター設定を再読込します。
    ///
    /// 責務: アカウント削除や遠隔失効で端末ローカル設定が消去された後に、同インスタンス上で設定画面の表示状態を初期化します。
    func resetForSignOut() {
        latestDiscovery.cancel()
        state = IOSSettingsState()
        restoreDefaultAdapter()
    }

    /// 保存済みデフォルト設定を読み込み、必要に応じてフルBluetooth探索を開始します。
    ///
    /// 責務: 同期コーディネーターへ既定設定復元を委譲し、指示された場合のみBluetooth探索を開始します。
    private func restoreDefaultAdapter() {
        if adapterSynchronizer.restoreDefaultAdapter(into: &state) {
            startBluetoothDiscovery()
        }
    }

    /// 状態遷移から返却された副作用を順次実行します。
    ///
    /// 責務: 遷移ロジックが要求した探索開始・中止・設定保存・再照合をユースケースおよび同期処理へディスパッチします。
    /// - Parameter effects: 実行すべき副作用の一覧。
    private func applyEffects(_ effects: [IOSSettingsActionEffect]) {
        for effect in effects {
            switch effect {
            case .startBluetoothDiscovery:
                startBluetoothDiscovery()
            case .cancelDiscovery:
                latestDiscovery.cancel()
            case .refreshPreference:
                adapterSynchronizer.refreshForCurrentPreferenceIfReady(into: &state)
            case let .savePrimaryPreference(adapter):
                adapterSynchronizer.savePrimaryPreference(for: adapter, into: &state)
            }
        }
    }

    /// 以前の探索を終了してBluetooth専用の最新探索を開始します。
    ///
    /// 責務: 最新世代のBluetooth候補または区別可能な利用不可理由だけをiOS表示状態へ反映します。
    private func startBluetoothDiscovery() {
        state.discoveredAdapters = []
        state.bluetoothDiscoveryStatus = .searching

        latestDiscovery.start(for: .bluetooth) { [weak self] outcome in
            guard let self else { return }
            switch outcome {
            case let .discovered(adapters):
                state.discoveredAdapters = adapters
                state.bluetoothDiscoveryStatus = .loaded
                adapterSynchronizer.synchronizeDetectedDefaultAdapter(with: adapters, into: &state)
            case let .unavailable(error):
                state.discoveredAdapters = []
                state.bluetoothDiscoveryStatus = status(for: error)
                adapterSynchronizer.synchronizeDetectedDefaultAdapter(with: [], into: &state)
            case .failed:
                state.discoveredAdapters = []
                state.bluetoothDiscoveryStatus = .failed
                adapterSynchronizer.synchronizeDetectedDefaultAdapter(with: [], into: &state)
            }
        }
    }

    /// Application探索エラーをiOS表示状態へ変換します。
    ///
    /// 責務: 1件の探索エラーを空一覧とは異なるiOS利用不可または失敗状態へ写像します。
    /// - Parameter error: Application探索境界から通知されたエラー。
    /// - Returns: 設定画面が描画する探索状態。
    private func status(for error: AdapterDiscoveryError) -> IOSBluetoothDiscoveryStatus {
        switch error {
        case .bluetoothPoweredOff:
            .unavailable(.poweredOff)
        case .bluetoothUnauthorized:
            .unavailable(.unauthorized)
        case .bluetoothUnsupported:
            .unavailable(.unsupported)
        case .transportUnsupported, .bluetoothStateUnavailable:
            .failed
        }
    }
}
#endif
