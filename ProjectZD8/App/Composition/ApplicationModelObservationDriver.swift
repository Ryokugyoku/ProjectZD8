import Observation
import ZD8Domain

/// 画面表示(`.onAppear` / `.onChange`)に依存せず、モデル間の状態連携を `withObservationTracking` で駆動します。
///
/// iOS と macOS で共通の連携(自動アップロード設定・車両一覧・走行距離)と、
/// iOS 固有の連携(既定アダプター設定変更・未登録VIN警告・車両不明ログ警告)を分離して観測し、
/// `Equatable` 差分比較により不要な再送や `refreshRequested` 再帰を防ぎます。
@MainActor
final class ApplicationModelObservationDriver {
    /// iOS と macOS で共通のモデル間観測対象です。
    @MainActor
    struct CommonTargets {
        /// 接続を除くアカウント同期設定モデルです。
        let accountSettings: AccountSettingsModel
        /// 接続セッションのライフサイクルモデルです。
        let connectionSessionLifecycle: ConnectionSessionLifecycleModel
        /// 接続履歴モデルです。
        let connectionHistory: ConnectionHistoryModel
        /// 車両管理モデルです。
        let vehicleManagement: VehicleManagementModel
        /// 整備モデルです。
        let maintenance: MaintenanceModel
        /// 車両コンディション・性能総括モデルです（未指定時は通知しません）。
        let vehicleConditionSummary: VehicleConditionSummaryModel?
        /// 刷新された全体解析ワークスペースモデルです（未指定時は通知しません）。
        let analysisWorkspace: AnalysisWorkspaceModel?

        /// 共通観測ターゲットを初期化します。
        ///
        /// 責務: 既存テスト互換のデフォルト引数付きで各モデルを結び付けます。
        init(
            accountSettings: AccountSettingsModel,
            connectionSessionLifecycle: ConnectionSessionLifecycleModel,
            connectionHistory: ConnectionHistoryModel,
            vehicleManagement: VehicleManagementModel,
            maintenance: MaintenanceModel,
            vehicleConditionSummary: VehicleConditionSummaryModel? = nil,
            analysisWorkspace: AnalysisWorkspaceModel? = nil
        ) {
            self.accountSettings = accountSettings
            self.connectionSessionLifecycle = connectionSessionLifecycle
            self.connectionHistory = connectionHistory
            self.vehicleManagement = vehicleManagement
            self.maintenance = maintenance
            self.vehicleConditionSummary = vehicleConditionSummary
            self.analysisWorkspace = analysisWorkspace
        }
    }

    /// 未登録VIN警告と車両不明セッション警告の観測対象です(iOS で使用します)。
    @MainActor
    struct WarningTargets {
        /// 未登録車両の警告モデルです。
        let unassignedVINWarning: UnassignedObservedVINWarningModel
        /// 車両を特定できなかったログの警告モデルです。
        let vehicleUnknownSessions: VehicleUnknownSessionModel
    }

    #if os(iOS)
    /// iOS 固有の既定アダプター設定変更の観測対象です。
    @MainActor
    struct IOSAdapterTargets {
        /// 既定アダプター選択状態を保持するiOS設定モデルです。
        let settings: IOSSettingsPresentationModel
        /// 常駐Bluetoothリンク監視ドライバーです。
        let adapterLinkSupervision: IOSAdapterLinkSupervisionDriver
        /// 自動記録設定と記録開始方法の選択画面のモデルです。
        let automaticRecording: AutomaticRecordingPreferenceModel?

        /// iOS 固有の既定アダプター観測対象を初期化します。
        ///
        /// 責務: 既存テスト互換のデフォルト引数付きで設定・常駐リンク・自動記録モデルを結び付けます。
        init(
            settings: IOSSettingsPresentationModel,
            adapterLinkSupervision: IOSAdapterLinkSupervisionDriver,
            automaticRecording: AutomaticRecordingPreferenceModel? = nil
        ) {
            self.settings = settings
            self.adapterLinkSupervision = adapterLinkSupervision
            self.automaticRecording = automaticRecording
        }
    }
    #endif

    /// 共通観測対象です。
    private let common: CommonTargets
    /// 警告更新の観測対象です。不要なプラットフォームでは `nil` です。
    private let warnings: WarningTargets?
    #if os(iOS)
    /// iOS 固有の既定アダプター変更の観測対象です。
    private let iosAdapters: IOSAdapterTargets?
    #endif

    /// 観測開始済みであれば `true` です。重複起動を防ぎます。
    private var isLaunched = false
    /// 直近に反映した自動アップロード設定です。
    private var lastAutomaticUploadEnabled: Bool?
    /// 直近に反映した登録車両一覧です。
    private var lastVehicles: [VehicleProfile]?
    /// 直近に反映した車両別最新走行距離です。
    private var lastOdometerReadings: [VehicleID: Double]?
    /// 直近に反映した接続履歴一覧です。
    private var lastHistorySessions: [ConnectionSession]?
    /// 直近に反映した整備記録一覧です。
    private var lastMaintenanceRecords: [MaintenanceRecord]?
    #if os(iOS)
    /// 直近に反映した既定アダプター設定です。
    private var lastDefaultAdapterPreference: DefaultAdapterPreference?
    /// 直近に反映した常駐Bluetoothリンク状態です。
    private var lastAdapterLinkState: AdapterLinkState?
    #endif

    #if os(iOS)
    /// iOS 用の共通観測・警告観測・既定アダプター観測を注入して生成します。
    ///
    /// 責務: 共通対象と iOS 固有の警告・既定アダプター監視先を固定します。観測は `launch()` で開始します。
    /// - Parameters:
    ///   - common: iOS と macOS で共通の観測対象。
    ///   - warnings: 警告再読込先。不要時は `nil`。
    ///   - iosAdapters: 既定アダプター変更通知先。不要時は `nil`。
    init(
        common: CommonTargets,
        warnings: WarningTargets? = nil,
        iosAdapters: IOSAdapterTargets? = nil
    ) {
        self.common = common
        self.warnings = warnings
        self.iosAdapters = iosAdapters
    }
    #else
    /// 共通観測および警告観測を注入して生成します。
    ///
    /// 責務: 共通対象と任意指定の警告監視先を固定します。観測は `launch()` で開始します。
    /// - Parameters:
    ///   - common: iOS と macOS で共通の観測対象。
    ///   - warnings: 警告再読込先。macOS では通常 `nil`、テストでは注入可能です。
    init(
        common: CommonTargets,
        warnings: WarningTargets? = nil
    ) {
        self.common = common
        self.warnings = warnings
    }
    #endif

    /// 起動時の初期スナップショットを記録し、すべてのモデル間観測を開始します。
    ///
    /// 責務: 二重起動を防ぎ、現在値を初期基準として登録した上で以後の状態変化を画面表示の有無にかかわらず監視します。
    func launch() {
        guard !isLaunched else { return }
        isLaunched = true
        lastAutomaticUploadEnabled = common.accountSettings.settings.automaticSessionUploadEnabled
        lastVehicles = common.vehicleManagement.state.vehicles
        lastOdometerReadings = currentOdometerReadings()
        observeAutomaticUpload()
        observeVehicles()
        observeOdometerReadings()
        if warnings != nil || common.analysisWorkspace != nil {
            lastHistorySessions = common.connectionHistory.state.sessions
            observeHistorySessions()
        }
        if common.analysisWorkspace != nil {
            lastMaintenanceRecords = common.maintenance.state.records
            observeMaintenanceRecords()
        }
        #if os(iOS)
        if let iosAdapters {
            lastDefaultAdapterPreference = iosAdapters.settings.state.defaultAdapterPreference
            syncPrimaryAdapterAvailability(for: lastDefaultAdapterPreference, using: iosAdapters)
            observeDefaultAdapterPreference()
            lastAdapterLinkState = iosAdapters.adapterLinkSupervision.currentLinkState
            synchronizeResidentAdapterIfSupported(using: iosAdapters)
            observeAdapterLinkState()
        }
        #endif
    }

    /// 自動アップロード設定の次の変化を観測し、変化時にライフサイクルと履歴へ伝えます。
    ///
    /// 責務: `Equatable` 差分で重複通知を防ぎつつ、設定変更をセッション管理と履歴へ同期し、
    /// 認証中に未反映の OFF→ON 切替を検知した場合は即座に同期を要求します。
    private func observeAutomaticUpload() {
        let current = withObservationTracking {
            common.accountSettings.settings.automaticSessionUploadEnabled
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.observeAutomaticUpload() }
        }
        guard current != lastAutomaticUploadEnabled else { return }
        let wasEnabled = lastAutomaticUploadEnabled ?? false
        lastAutomaticUploadEnabled = current
        let needsImmediateSync = !wasEnabled
            && current
            && !common.connectionHistory.state.automaticUploadEnabled
            && common.connectionHistory.accountIdentifier != nil
        common.connectionSessionLifecycle.send(.automaticUploadChanged(current))
        common.connectionHistory.send(.automaticUploadChanged(current))
        if needsImmediateSync {
            common.connectionHistory.send(.refreshRequested)
        }
    }

    /// 登録車両一覧の次の変化を観測し、変化時に整備と未登録VIN警告へ伝えます。
    ///
    /// 責務: `Equatable` 差分で重複通知を防ぎつつ、車両一覧変更を整備と必要時の未登録VIN警告へ反映します。
    private func observeVehicles() {
        let current = withObservationTracking {
            common.vehicleManagement.state.vehicles
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.observeVehicles() }
        }
        guard current != lastVehicles else { return }
        lastVehicles = current
        common.maintenance.send(.vehiclesChanged(current))
        warnings?.unassignedVINWarning.send(.refreshRequested)
        common.analysisWorkspace?.send(.vehiclesChanged(current))
    }

    /// 車両別集計の次の変化を観測し、走行距離に差分がある場合のみ整備へ伝えます。
    ///
    /// 責務: 最新走行距離マップの `Equatable` 差分で不要な再通知を防ぎつつ、整備へ距離を連携します。
    private func observeOdometerReadings() {
        let current = withObservationTracking {
            currentOdometerReadings()
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.observeOdometerReadings() }
        }
        guard current != lastOdometerReadings else { return }
        lastOdometerReadings = current
        common.maintenance.send(.odometerReadingsChanged(current))
    }

    /// 接続履歴一覧の次の変化を観測し、セッション配列に差分がある場合のみ警告モデルを更新します。
    ///
    /// 責務: `ConnectionHistoryState.sessions` の `Equatable` 比較により不要な `refreshRequested` 再帰を防ぎます。
    private func observeHistorySessions() {
        let current = withObservationTracking {
            common.connectionHistory.state.sessions
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.observeHistorySessions() }
        }
        guard current != lastHistorySessions else { return }
        lastHistorySessions = current
        warnings?.unassignedVINWarning.send(.refreshRequested)
        warnings?.vehicleUnknownSessions.send(.refreshRequested)
        common.analysisWorkspace?.send(.dataChanged(nil))
    }

    /// 整備記録一覧の次の変化を観測し、差分がある場合のみ解析ワークスペースへ再集計を通知します。
    ///
    /// 責務: `MaintenanceState.records` の `Equatable` 比較により不要な再集計を抑止します。
    private func observeMaintenanceRecords() {
        let current = withObservationTracking {
            common.maintenance.state.records
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.observeMaintenanceRecords() }
        }
        guard current != lastMaintenanceRecords else { return }
        lastMaintenanceRecords = current
        common.analysisWorkspace?.send(.dataChanged(nil))
    }

    #if os(iOS)
    /// 既定アダプター設定の次の変化を観測し、差分がある場合のみ常駐リンク監視と自動記録モデルへ伝えます。
    ///
    /// 責務: iOS 設定画面または設定変更による既定アダプター更新を、`Equatable` 差分チェック付きで監視ドライバーと自動記録設定へ伝えます。
    private func observeDefaultAdapterPreference() {
        guard let iosAdapters else { return }
        let current = withObservationTracking {
            iosAdapters.settings.state.defaultAdapterPreference
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.observeDefaultAdapterPreference() }
        }
        guard current != lastDefaultAdapterPreference else { return }
        lastDefaultAdapterPreference = current
        syncPrimaryAdapterAvailability(for: current, using: iosAdapters)
        iosAdapters.adapterLinkSupervision.defaultAdapterPreferenceDidChange()
        synchronizeResidentAdapterIfSupported(using: iosAdapters)
    }

    /// 既定アダプター設定から非デモのプライマリーアダプター有無を算出し、自動記録設定モデルへ通知します。
    ///
    /// 責務: デモアダプターを除外したプライマリーアダプター設定有無を自動記録の選択画面提示判定へ同期します。
    /// - Parameters:
    ///   - preference: 現在の既定アダプター設定。未設定時は `nil`。
    ///   - iosAdapters: 通知先となる自動記録設定モデルを含む iOS 固有ターゲット。
    private func syncPrimaryAdapterAvailability(
        for preference: DefaultAdapterPreference?,
        using iosAdapters: IOSAdapterTargets
    ) {
        let hasPrimaryAdapter = preference.map { !$0.isDemoAdapter } ?? false
        iosAdapters.automaticRecording?.send(
            .primaryAdapterAvailabilityChanged(hasPrimaryAdapter: hasPrimaryAdapter)
        )
    }

    /// 常駐Bluetoothリンク状態の次の変化を観測し、常駐対応方式の非デモ設定時に設定モデルのプライマリー状態を即時同期します。
    ///
    /// 責務: 常駐リンク（BLE・Bluetooth Classic）が接続・探索・切断した変化を設定画面・ホーム画面の表示へ遅延なく反映します。
    private func observeAdapterLinkState() {
        guard let iosAdapters else { return }
        let current = withObservationTracking {
            iosAdapters.adapterLinkSupervision.currentLinkState
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.observeAdapterLinkState() }
        }
        guard current != lastAdapterLinkState else { return }
        lastAdapterLinkState = current
        synchronizeResidentAdapterIfSupported(using: iosAdapters)
    }

    /// 既定アダプターが非デモのBLEまたはBluetooth Classicの場合に限り、常駐リンク状態を `settings` へ同期します。
    ///
    /// 責務: デモアダプターやシリアル設定時の `selectedAdapters[.primary]` を誤って消去しないよう種別を検査します。
    private func synchronizeResidentAdapterIfSupported(using iosAdapters: IOSAdapterTargets) {
        guard let preference = iosAdapters.settings.state.defaultAdapterPreference,
              preference.connectionTransport == .bluetoothLowEnergy
                || preference.connectionTransport == .bluetoothClassic,
              !preference.isDemoAdapter else {
            return
        }
        iosAdapters.settings.synchronizeResidentAdapter()
    }
    #endif

    /// 車両別の最新走行距離だけを抽出します。
    ///
    /// 責務: 活動集計から走行距離が判明している車両だけを辞書へ変換します。
    /// - Returns: 車両IDごとの最新走行距離(km)。
    private func currentOdometerReadings() -> [VehicleID: Double] {
        common.vehicleManagement.state.activityByVehicleID.compactMapValues(\.latestOdometerKilometers)
    }
}
