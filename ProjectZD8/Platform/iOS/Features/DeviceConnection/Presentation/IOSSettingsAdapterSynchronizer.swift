#if os(iOS)
import Foundation
import ZD8Domain

/// iOS設定画面における既定アダプター設定の復元・保存および接続候補の同期を担当します。
@MainActor
struct IOSSettingsAdapterSynchronizer {
    /// デフォルト設定の保存、復元、検出照合を行うユースケースです。
    private let defaultAdapterPreference: DefaultAdapterPreferenceUseCase

    /// 初期化・リセット時にフルBluetooth探索を自動開始するかどうかです。
    private let startsDiscoveryOnInit: Bool

    /// アプリが前面にいるかを返す判定クロージャです。
    private let isForeground: @MainActor () -> Bool

    /// Bluetooth Classic（ExternalAccessory）候補だけを同期取得するクロージャです。
    private let discoverExternalAccessories: (@MainActor () -> [DiscoveredAdapter])?

    /// 常駐Bluetoothリンクが接続・探索・接続試行中のアダプターを返すクロージャです。
    private let residentConnectedAdapter: (@MainActor () -> DiscoveredAdapter?)?

    /// デモBluetooth候補を同期取得するクロージャです。
    private let demoBluetoothAdapters: (@MainActor () -> [DiscoveredAdapter])?

    /// 既定アダプター同期に必要なユースケースと状態取得クロージャを注入して生成します。
    ///
    /// 責務: 既定アダプターの復元・保存・前面同期に用いる依存関係を保持します。
    /// - Parameters:
    ///   - defaultAdapterPreference: デフォルト設定の保存、復元、検出照合を行うユースケース。
    ///   - startsDiscoveryOnInit: 初期化・リセット時にBluetooth探索を開始するか。
    ///   - isForeground: 前面判定クロージャ。
    ///   - discoverExternalAccessories: ExternalAccessory の軽量同期取得クロージャ。
    ///   - residentConnectedAdapter: 常駐リンク状態の同期取得クロージャ。
    ///   - demoBluetoothAdapters: デモBluetooth候補の同期取得クロージャ。
    init(
        defaultAdapterPreference: DefaultAdapterPreferenceUseCase,
        startsDiscoveryOnInit: Bool,
        isForeground: @escaping @MainActor () -> Bool,
        discoverExternalAccessories: (@MainActor () -> [DiscoveredAdapter])?,
        residentConnectedAdapter: (@MainActor () -> DiscoveredAdapter?)?,
        demoBluetoothAdapters: (@MainActor () -> [DiscoveredAdapter])?
    ) {
        self.defaultAdapterPreference = defaultAdapterPreference
        self.startsDiscoveryOnInit = startsDiscoveryOnInit
        self.isForeground = isForeground
        self.discoverExternalAccessories = discoverExternalAccessories
        self.residentConnectedAdapter = residentConnectedAdapter
        self.demoBluetoothAdapters = demoBluetoothAdapters
    }

    /// 保存済みデフォルト設定を読み込み、設定方針に応じて初期同期を実行し、フル探索開始要否を返します。
    ///
    /// 責務: 起動・サインアウト後のデフォルト設定を復元し、バックグラウンド起動時や常駐リンク併用時の不要な探索を抑止します。
    /// - Parameter state: 更新対象の設定画面表示状態。
    /// - Returns: 初期フルBluetooth探索を即時開始すべき場合は `true`。
    func restoreDefaultAdapter(into state: inout IOSSettingsState) -> Bool {
        guard let preference = defaultAdapterPreference.load() else { return false }
        state.defaultAdapterPreference = preference
        guard startsDiscoveryOnInit else {
            if preference.isDemoAdapter {
                refreshDemoBluetoothAdapter(matching: preference, into: &state)
            } else {
                refreshForCurrentPreferenceIfReady(into: &state)
            }
            return false
        }
        return isForeground()
    }

    /// 指定された候補をプライマリー既定アダプター設定として保存し、状態へ反映します。
    ///
    /// 責務: プライマリー候補確定時の既定設定永続化と状態更新を行います。
    /// - Parameters:
    ///   - adapter: プライマリーへ確定したBluetoothアダプター候補。
    ///   - state: 更新対象の設定画面表示状態。
    func savePrimaryPreference(for adapter: DiscoveredAdapter, into state: inout IOSSettingsState) {
        state.defaultAdapterPreference = defaultAdapterPreference.save(adapter: adapter)
    }

    /// 前面状態かつ既定アダプター設定がある場合に、通信方式に応じた軽量な状態更新を行います。
    ///
    /// 責務: デモ時はデモ候補同期、非デモ BLE / Classic 時は常駐リンク（Classic は ExternalAccessory フォールバック付き）同期を行い、追加 BLE スキャンを避けます。
    /// - Parameter state: 更新対象の設定画面表示状態。
    func refreshForCurrentPreferenceIfReady(into state: inout IOSSettingsState) {
        guard isForeground(), let preference = state.defaultAdapterPreference else { return }
        if preference.isDemoAdapter {
            refreshDemoBluetoothAdapter(matching: preference, into: &state)
            return
        }
        switch preference.connectionTransport {
        case .bluetoothClassic, .bluetoothLowEnergy:
            synchronizeResidentAdapter(into: &state)
        case .serial:
            return
        }
    }

    /// 常駐Bluetoothリンクの最新接続中候補をプライマリー選択状態へ同期します。
    ///
    /// 責務: 非デモのBLE・Bluetooth Classic設定時に、常駐リンク参照またはClassicフォールバック照合を用いてプライマリー状態を更新します。
    /// - Parameter state: 更新対象の設定画面表示状態。
    func synchronizeResidentAdapter(into state: inout IOSSettingsState) {
        guard let preference = state.defaultAdapterPreference,
              !preference.isDemoAdapter else {
            return
        }
        switch preference.connectionTransport {
        case .bluetoothLowEnergy:
            guard let residentConnectedAdapter else { return }
            synchronizeResidentAdapter(residentConnectedAdapter(), into: &state)
        case .bluetoothClassic:
            synchronizeResidentAdapter(residentConnectedAdapter?(), into: &state)
        case .serial:
            return
        }
    }

    /// 指定された常駐Bluetoothリンクの接続中候補をプライマリー選択状態へ反映します。
    ///
    /// 責務: 既定アダプターが非デモのBLEまたはBluetooth Classicの場合に `selectedAdapters[.primary]` を更新します。
    /// Classicでは常駐リンク候補を優先し、`nil` または不一致時はExternalAccessoryの接続済み一覧へフォールバックして
    /// 常駐リンク休止中やエラー時に未検出へ落ちることを防ぎます。デモ・シリアル設定は上書きしません。
    /// - Parameters:
    ///   - adapter: 常駐リンクが接続・探索・接続試行中として返す候補。未接続時は `nil`。
    ///   - state: 更新対象の設定画面表示状態。
    func synchronizeResidentAdapter(_ adapter: DiscoveredAdapter?, into state: inout IOSSettingsState) {
        guard let preference = state.defaultAdapterPreference,
              !preference.isDemoAdapter else {
            return
        }
        switch preference.connectionTransport {
        case .bluetoothLowEnergy:
            state.selectedAdapters[.primary] = resolvedResidentAdapter(adapter, matching: preference)
        case .bluetoothClassic:
            if let resident = resolvedResidentAdapter(adapter, matching: preference) {
                state.selectedAdapters[.primary] = resident
            } else {
                refreshExternalAccessories(matching: preference, into: &state)
            }
        case .serial:
            return
        }
    }

    /// 最新探索結果に合わせて保存済みデフォルト候補のプライマリー割当を同期します。
    ///
    /// 責務: 最新Bluetooth探索で保存済みデフォルトと一致した候補だけをプライマリーへ保持します。
    /// - Parameters:
    ///   - adapters: 最新Bluetooth探索で検出した候補一覧。
    ///   - state: 更新対象の設定画面表示状態。
    func synchronizeDetectedDefaultAdapter(with adapters: [DiscoveredAdapter], into state: inout IOSSettingsState) {
        guard let preference = state.defaultAdapterPreference else {
            state.selectedAdapters[.primary] = nil
            return
        }
        state.selectedAdapters[.primary] = defaultAdapterPreference.detectedAdapter(
            matching: preference,
            in: adapters
        )
    }

    /// 常駐リンク候補が既定アダプター設定と一致する場合のみ返します。
    ///
    /// 責務: 非対象アダプターや不一致候補の誤反映を防ぎます。
    /// - Parameters:
    ///   - adapter: 常駐リンクから取得した候補。
    ///   - preference: 照合対象の既定アダプター設定。
    /// - Returns: 一致する場合は候補、それ以外は `nil`。
    private func resolvedResidentAdapter(
        _ adapter: DiscoveredAdapter?,
        matching preference: DefaultAdapterPreference
    ) -> DiscoveredAdapter? {
        guard let adapter, preference.matches(adapter) else { return nil }
        return adapter
    }

    /// デモBluetooth候補だけを同期照合し、`CoreBluetooth` を起動せずにプライマリー選択状態を復元します。
    ///
    /// 責務: 再起動後やサインアウト後にデモアダプター設定が「未検出」へ落ちることを防ぎます。
    /// - Parameters:
    ///   - preference: 照合対象の既定デモアダプター設定。
    ///   - state: 更新対象の設定画面表示状態。
    private func refreshDemoBluetoothAdapter(
        matching preference: DefaultAdapterPreference,
        into state: inout IOSSettingsState
    ) {
        guard let demoBluetoothAdapters else { return }
        let candidates = demoBluetoothAdapters()
        state.selectedAdapters[.primary] = defaultAdapterPreference.detectedAdapter(
            matching: preference,
            in: candidates
        )
    }

    /// Bluetooth Classic（ExternalAccessory）のみを再照合し、プライマリー選択状態を更新します。
    ///
    /// 責務: `CBCentralManager` を起動せずに接続済み Classic アダプターの有無を即時反映します。
    /// - Parameters:
    ///   - preference: 照合対象の既定アダプター設定。
    ///   - state: 更新対象の設定画面表示状態。
    private func refreshExternalAccessories(
        matching preference: DefaultAdapterPreference,
        into state: inout IOSSettingsState
    ) {
        guard let discoverExternalAccessories else {
            state.selectedAdapters[.primary] = nil
            return
        }
        let accessories = discoverExternalAccessories()
        state.selectedAdapters[.primary] = defaultAdapterPreference.detectedAdapter(
            matching: preference,
            in: accessories
        )
    }
}
#endif
