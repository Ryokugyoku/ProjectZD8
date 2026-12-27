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

    /// デフォルト設定の保存、復元、検出照合を行うユースケースです。
    @ObservationIgnored
    private let defaultAdapterPreference: DefaultAdapterPreferenceUseCase

    /// 初期化・リセット時にフルBluetooth探索を自動開始するかどうかです。
    @ObservationIgnored
    private let startsDiscoveryOnInit: Bool

    /// アプリが前面にいるかを返す判定クロージャです。
    @ObservationIgnored
    private let isForeground: @MainActor () -> Bool

    /// Bluetooth Classic（ExternalAccessory）候補だけを同期取得するクロージャです。
    @ObservationIgnored
    private let discoverExternalAccessories: (@MainActor () -> [DiscoveredAdapter])?

    /// 常駐Bluetoothリンクが接続・探索・接続試行中のアダプターを返すクロージャです。
    @ObservationIgnored
    private let residentConnectedAdapter: (@MainActor () -> DiscoveredAdapter?)?

    /// デモBluetooth候補を同期取得するクロージャです。
    @ObservationIgnored
    private let demoBluetoothAdapters: (@MainActor () -> [DiscoveredAdapter])?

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
        self.defaultAdapterPreference = defaultAdapterPreference
        self.startsDiscoveryOnInit = startsDiscoveryOnInit
        self.isForeground = isForeground
        self.discoverExternalAccessories = discoverExternalAccessories
        self.residentConnectedAdapter = residentConnectedAdapter
        self.demoBluetoothAdapters = demoBluetoothAdapters
        restoreDefaultAdapter()
    }

    /// 設定画面から受け取った操作を表示状態またはBluetooth探索へ反映します。
    ///
    /// 責務: 1件のiOS設定操作を対応する表示状態遷移へ変換します。
    /// - Parameter action: 設定画面から通知された型付き操作。
    func send(_ action: IOSSettingsAction) {
        if handleAdapterSelectionAction(action) {
            return
        }
        handleSettingsPresentationAction(action)
    }

    /// アプリの前面復帰時に、既定アダプター方式に応じた軽量な状態同期・再照合を行います。
    ///
    /// 責務: デモ設定時はデモ候補を、非デモ BLE / Classic 設定時は常駐リンクおよび Classic フォールバックを同期して
    /// 二重 `CBCentralManager` スキャンによる競合を防ぎます。
    func appDidBecomeActive() {
        refreshForCurrentPreferenceIfReady()
    }

    /// 常駐Bluetoothリンクの最新接続中候補をプライマリー選択状態へ同期します。
    ///
    /// 責務: 非デモのBLE・Bluetooth Classic設定時に、常駐リンク参照またはClassicフォールバック照合を用いてプライマリー状態を更新します。
    func synchronizeResidentAdapter() {
        guard let preference = state.defaultAdapterPreference,
              !preference.isDemoAdapter else {
            return
        }
        switch preference.connectionTransport {
        case .bluetoothLowEnergy:
            guard let residentConnectedAdapter else { return }
            synchronizeResidentAdapter(residentConnectedAdapter())
        case .bluetoothClassic:
            synchronizeResidentAdapter(residentConnectedAdapter?())
        case .serial:
            return
        }
    }

    /// 指定された常駐Bluetoothリンクの接続中候補をプライマリー選択状態へ反映します。
    ///
    /// 責務: 既定アダプターが非デモのBLEまたはBluetooth Classicの場合に `selectedAdapters[.primary]` を更新します。
    /// Classicでは常駐リンク候補を優先し、`nil` または不一致時はExternalAccessoryの接続済み一覧へフォールバックして
    /// 常駐リンク休止中やエラー時に未検出へ落ちることを防ぎます。デモ・シリアル設定は上書きしません。
    /// - Parameter adapter: 常駐リンクが接続・探索・接続試行中として返す候補。未接続時は `nil`。
    func synchronizeResidentAdapter(_ adapter: DiscoveredAdapter?) {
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
                refreshExternalAccessories(matching: preference)
            }
        case .serial:
            return
        }
    }

    /// サインアウト時に進行中の探索を停止し、表示状態を初期値へ戻して既定アダプター設定を再読込します。
    ///
    /// 責務: アカウント削除や遠隔失効で端末ローカル設定が消去された後に、同インスタンス上で設定画面の表示状態を初期化します。
    func resetForSignOut() {
        latestDiscovery.cancel()
        state = IOSSettingsState()
        restoreDefaultAdapter()
    }

    /// 詳細確認中のBluetooth候補を現在のスロットへ確定し、プライマリーなら既定設定として保存します。
    ///
    /// 責務: 役割重複の検証後にアダプター割当を確定し、選択シートを閉じます。
    private func confirmInspectedAdapter() {
        guard let adapter = state.inspectedAdapter,
              let slot = state.presentedAdapterSlot else { return }
        guard AdapterAssignmentPolicy.conflictingRole(
            for: adapter,
            assigningTo: slot,
            assignments: state.selectedAdapters
        ) == nil else {
            state.hasAdapterAssignmentConflict = true
            return
        }
        state.selectedAdapters[slot] = adapter
        if slot == .primary {
            state.defaultAdapterPreference = defaultAdapterPreference.save(adapter: adapter)
        }
        closeAdapterSelection()
        if slot == .primary, state.settingsPresentationOrigin == .homeAdapterSetup {
            state.isSettingsPresented = false
            state.settingsPresentationOrigin = nil
        }
    }

    /// アダプター候補の探索と選択・詳細確認に関する操作を処理します。
    ///
    /// 責務: アダプター選択フローの操作を処理した場合は `true` を返し、設定シート系操作の判定を分離します。
    /// - Parameter action: 設定画面から通知された型付き操作。
    /// - Returns: このサブルーターで操作を処理した場合は `true`。
    private func handleAdapterSelectionAction(_ action: IOSSettingsAction) -> Bool {
        switch action {
        case let .adapterSelectionRequested(slot):
            state.presentedAdapterSlot = slot
            startBluetoothDiscovery()
        case .bluetoothRefreshRequested:
            startBluetoothDiscovery()
        case let .adapterCandidateSelected(adapter):
            state.inspectedAdapter = adapter
            state.hasAdapterAssignmentConflict = false
        case .inspectedAdapterConfirmed:
            confirmInspectedAdapter()
        case .inspectedAdapterDeclined, .adapterDetailsDismissed:
            dismissInspectedAdapterDetails()
        case .adapterSelectionCancelled:
            closeAdapterSelection()
        default:
            return false
        }
        return true
    }

    /// 設定シート開閉・注目誘導・再照合に関する操作を処理します。
    ///
    /// 責務: 設定シートの提示起点管理と表示中更新の操作を状態へ反映します。
    /// - Parameter action: 設定画面から通知された型付き操作。
    private func handleSettingsPresentationAction(_ action: IOSSettingsAction) {
        switch action {
        case let .settingsOpened(origin):
            state.isSettingsPresented = true
            state.settingsPresentationOrigin = origin
            if origin == .homeAdapterSetup {
                state.adapterAttentionSequence &+= 1
            }
        case .settingsDismissed:
            state.isSettingsPresented = false
            state.settingsPresentationOrigin = nil
            if state.presentedAdapterSlot != nil || state.inspectedAdapter != nil {
                closeAdapterSelection()
            }
        case .adapterAttentionRequested:
            state.adapterAttentionSequence &+= 1
        case let .adapterAttentionConsumed(sequence):
            consumeAdapterAttention(sequence)
        case .settingsAppeared:
            refreshForCurrentPreferenceIfReady()
        default:
            break
        }
    }

    /// 未消費の注目要求番号が現在の要求と一致する場合に限り消費済みとして記録します。
    ///
    /// 責務: 一致した注目要求番号だけを消費済みへ進め、重複アニメーションを抑止します。
    /// - Parameter sequence: 画面が処理完了した注目要求番号。
    private func consumeAdapterAttention(_ sequence: UInt) {
        guard sequence == state.adapterAttentionSequence else { return }
        state.consumedAdapterAttentionSequence = sequence
    }

    /// 保存済みデフォルト設定を読み込み、設定方針に応じて初期同期または探索を開始します。
    ///
    /// 責務: 起動・サインアウト後のデフォルト設定を復元し、バックグラウンド起動時や常駐リンク併用時の不要な探索を抑止します。
    private func restoreDefaultAdapter() {
        guard let preference = defaultAdapterPreference.load() else { return }
        state.defaultAdapterPreference = preference
        guard startsDiscoveryOnInit else {
            if preference.isDemoAdapter {
                refreshDemoBluetoothAdapter(matching: preference)
            } else {
                refreshForCurrentPreferenceIfReady()
            }
            return
        }
        if isForeground() {
            startBluetoothDiscovery()
        }
    }

    /// 前面状態かつ既定アダプター設定がある場合に、通信方式に応じた軽量な状態更新を行います。
    ///
    /// 責務: デモ時はデモ候補同期、非デモ BLE / Classic 時は常駐リンク（Classic は ExternalAccessory フォールバック付き）同期を行い、追加 BLE スキャンを避けます。
    private func refreshForCurrentPreferenceIfReady() {
        guard isForeground(), let preference = state.defaultAdapterPreference else { return }
        if preference.isDemoAdapter {
            refreshDemoBluetoothAdapter(matching: preference)
            return
        }
        switch preference.connectionTransport {
        case .bluetoothClassic, .bluetoothLowEnergy:
            synchronizeResidentAdapter()
        case .serial:
            return
        }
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
    /// - Parameter preference: 照合対象の既定デモアダプター設定。
    private func refreshDemoBluetoothAdapter(matching preference: DefaultAdapterPreference) {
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
    /// - Parameter preference: 照合対象の既定アダプター設定。
    private func refreshExternalAccessories(matching preference: DefaultAdapterPreference) {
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
                synchronizeDetectedDefaultAdapter(with: adapters)
            case let .unavailable(error):
                state.discoveredAdapters = []
                state.bluetoothDiscoveryStatus = status(for: error)
                synchronizeDetectedDefaultAdapter(with: [])
            case .failed:
                state.discoveredAdapters = []
                state.bluetoothDiscoveryStatus = .failed
                synchronizeDetectedDefaultAdapter(with: [])
            }
        }
    }

    /// 最新探索結果に合わせて保存済みデフォルト候補のプライマリー割当を同期します。
    ///
    /// 責務: 最新Bluetooth探索で保存済みデフォルトと一致した候補だけをプライマリーへ保持します。
    /// - Parameter adapters: 最新Bluetooth探索で検出した候補一覧。
    private func synchronizeDetectedDefaultAdapter(with adapters: [DiscoveredAdapter]) {
        guard let preference = state.defaultAdapterPreference else {
            state.selectedAdapters[.primary] = nil
            return
        }
        state.selectedAdapters[.primary] = defaultAdapterPreference.detectedAdapter(
            matching: preference,
            in: adapters
        )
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

    /// Bluetooth候補探索と関連モーダルを終了します。
    ///
    /// 責務: アダプター選択に伴う一時表示状態を閉じて以後の探索結果を無効化します。
    private func closeAdapterSelection() {
        latestDiscovery.cancel()
        state.inspectedAdapter = nil
        state.hasAdapterAssignmentConflict = false
        state.presentedAdapterSlot = nil
    }

    /// 接続情報の詳細表示だけを閉じ、候補一覧と探索状態を維持します。
    ///
    /// 責務: 詳細シート閉鎖時に選択候補と役割競合フラグだけを解除して候補一覧へ戻します。
    private func dismissInspectedAdapterDetails() {
        state.inspectedAdapter = nil
        state.hasAdapterAssignmentConflict = false
    }
}
#endif
