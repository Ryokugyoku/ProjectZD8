import ZD8Domain
/// ProjectZD8が現在端末に保持する運転データ、同期設定、端末固有設定を消去します。
@MainActor
final class ProjectZD8AccountDataEraser: AccountDataErasurePort {
    /// iCloud共有設定と同じ設定の端末内コピーを保持する保存先です。
    private let accountSettingsStore: UbiquitousKeyValueStoreAccountSettingsStore

    /// 端末固有のデフォルトアダプター選択を保持する保存先です。
    private let defaultAdapterStore: UserDefaultsDefaultAdapterPreferenceStore

    /// 接続履歴と未デコードRawログを保持するローカル保存先です。
    private let connectionSessionStorage: any AccountConnectionSessionErasureRepository

    /// 車両プロフィールと写真の端末内キャッシュ削除境界です。
    private let vehicleDataEraser: any AccountVehicleDataErasurePort

    /// 登録車両別PID対応情報と収集選択のローカル削除境界です。
    private let vehiclePIDCapabilityEraser: any AccountVehiclePIDCapabilityErasureRepository

    /// 端末内の整備記録(整備写真を含む)の削除境界です。
    private let maintenanceRecordRepository: any MaintenanceRecordRepository

    /// 車両検知時の自動記録設定の端末ローカル保存先です。
    private let automaticRecordingStore: any AutomaticRecordingPreferencePort

    /// 自動記録の選択画面表示済みフラグの端末ローカル保存先です。
    private let automaticRecordingPromptStore: any AutomaticRecordingChoicePromptCompletionPort

    /// 走行ルート記録設定の端末ローカル保存先です。
    private let routeRecordingStore: any RouteRecordingPreferencePort

    /// エンジン停止とみなす時間設定の端末ローカル保存先です。
    private let vehicleOffDelayStore: any VehicleOffDetectionDelayPreferencePort

    /// OBDポーリングプリセット設定の端末ローカル保存先です。
    private let pollingPresetStore: any OBDPollingPresetPreferencePort

    /// 気象空間格子ローカルキャッシュを消去する処理です。
    private let eraseWeatherGridCache: @Sendable () async -> Void

    /// 端末内独自PID定義のローカル削除境界です（任意注入）。
    private let customOBDPIDDefinitionRepository: (any CustomOBDPIDDefinitionRepository)?

    /// ライブ探索スナップショットのローカル削除境界です（任意注入）。
    private let pidDiscoverySnapshotRepository: (any PIDDiscoverySnapshotRepository)?

    /// 公開PIDアウトボックスと信頼性キャッシュのローカル削除境界です（任意注入）。
    private let communityPIDCacheRepository: (any PIDReliabilityCacheRepository)?

    /// アカウント設定と端末固有設定の保存先を注入します。
    ///
    /// 責務: 現在のProjectZD8が永続化するローカル運転データ、同期設定、端末ローカル設定、拡張PIDローカル4表、気象格子キャッシュの削除境界を固定します。
    /// - Parameters:
    ///   - accountSettingsStore: iCloud共有設定と端末内コピーの保存先。
    ///   - defaultAdapterStore: 端末固有のデフォルトアダプター設定保存先。
    ///   - connectionSessionStorage: 接続履歴と子Rawログのローカル保存先。
    ///   - vehicleDataEraser: 車両プロフィールと写真の端末内キャッシュ削除境界。
    ///   - vehiclePIDCapabilityEraser: 登録車両別PID設定のローカル削除境界。
    ///   - maintenanceRecordRepository: 端末内整備記録の削除境界。
    ///   - automaticRecordingStore: 車両検知時の自動記録設定保存先。
    ///   - automaticRecordingPromptStore: 自動記録の選択画面表示済みフラグ保存先。
    ///   - routeRecordingStore: 走行ルート記録設定保存先。
    ///   - vehicleOffDelayStore: エンジン停止とみなす時間設定保存先。
    ///   - pollingPresetStore: OBDポーリングプリセット設定保存先。
    ///   - eraseWeatherGridCache: 気象空間格子キャッシュを消去する処理。既定は何もしません。
    ///   - customOBDPIDDefinitionRepository: 独自PID定義テーブルのローカル削除境界（未指定時は互換のため `nil`）。
    ///   - pidDiscoverySnapshotRepository: 探索スナップショットテーブルのローカル削除境界（未指定時は互換のため `nil`）。
    ///   - communityPIDCacheRepository: アウトボックス・信頼性キャッシュテーブルのローカル削除境界（未指定時は互換のため `nil`）。
    init(
        accountSettingsStore: UbiquitousKeyValueStoreAccountSettingsStore,
        defaultAdapterStore: UserDefaultsDefaultAdapterPreferenceStore,
        connectionSessionStorage: any AccountConnectionSessionErasureRepository,
        vehicleDataEraser: any AccountVehicleDataErasurePort,
        vehiclePIDCapabilityEraser: any AccountVehiclePIDCapabilityErasureRepository,
        maintenanceRecordRepository: any MaintenanceRecordRepository,
        automaticRecordingStore: (any AutomaticRecordingPreferencePort)? = nil,
        automaticRecordingPromptStore: (any AutomaticRecordingChoicePromptCompletionPort)? = nil,
        routeRecordingStore: (any RouteRecordingPreferencePort)? = nil,
        vehicleOffDelayStore: (any VehicleOffDetectionDelayPreferencePort)? = nil,
        pollingPresetStore: (any OBDPollingPresetPreferencePort)? = nil,
        eraseWeatherGridCache: @escaping @Sendable () async -> Void = {},
        customOBDPIDDefinitionRepository: (any CustomOBDPIDDefinitionRepository)? = nil,
        pidDiscoverySnapshotRepository: (any PIDDiscoverySnapshotRepository)? = nil,
        communityPIDCacheRepository: (any PIDReliabilityCacheRepository)? = nil
    ) {
        self.accountSettingsStore = accountSettingsStore
        self.defaultAdapterStore = defaultAdapterStore
        self.connectionSessionStorage = connectionSessionStorage
        self.vehicleDataEraser = vehicleDataEraser
        self.vehiclePIDCapabilityEraser = vehiclePIDCapabilityEraser
        self.maintenanceRecordRepository = maintenanceRecordRepository
        self.automaticRecordingStore = automaticRecordingStore ?? UserDefaultsAutomaticRecordingPreferenceStore()
        self.automaticRecordingPromptStore = automaticRecordingPromptStore
            ?? UserDefaultsAutomaticRecordingChoicePromptCompletionStore()
        self.routeRecordingStore = routeRecordingStore ?? UserDefaultsRouteRecordingPreferenceStore()
        self.vehicleOffDelayStore = vehicleOffDelayStore ?? UserDefaultsVehicleOffDetectionDelayStore()
        self.pollingPresetStore = pollingPresetStore ?? UserDefaultsOBDPollingPresetStore()
        self.eraseWeatherGridCache = eraseWeatherGridCache
        self.customOBDPIDDefinitionRepository = customOBDPIDDefinitionRepository
        self.pidDiscoverySnapshotRepository = pidDiscoverySnapshotRepository
        self.communityPIDCacheRepository = communityPIDCacheRepository
    }

    /// 指定アカウントのローカル運転データ、整備記録、共有設定、端末内アダプター設定を消去します。
    ///
    /// 責務: 1件のアカウント削除要求を、現在の車両キャッシュから控えた車両IDを使った全端末内データの消去へ変換します。
    /// - Parameter userIdentifier: Appleがこのアプリへ割り当てた空でないユーザー識別子。
    /// - Throws: ローカル接続履歴、Rawログ、または整備記録を完全に削除できない場合の保存先エラー。
    func eraseAllData(for userIdentifier: String) async throws {
        let vehicleIDs = try await vehicleDataEraser.localVehicleIDs(for: userIdentifier)
        try await eraseAllData(for: userIdentifier, knownVehicleIDs: vehicleIDs)
    }

    /// 控えた車両IDを使って、指定アカウントの端末内データを消去します。
    ///
    /// 責務: セッションと整備記録を消す前に、車両キャッシュ・接続セッション・整備記録から対象車両IDを統合収集して
    /// `vehicle_pid_capabilities` を削除し、続けて運転データ・同期設定・端末ローカル設定をすべて消去します。
    /// - Parameters:
    ///   - userIdentifier: Appleがこのアプリへ割り当てた空でないユーザー識別子。
    ///   - vehicleIDs: 車両キャッシュ削除より前に控えた登録車両ID群。
    /// - Throws: ローカル接続履歴、Rawログ、または整備記録を完全に削除できない場合の保存先エラー。
    func eraseAllData(for userIdentifier: String, knownVehicleIDs vehicleIDs: [VehicleID]) async throws {
        let sessionVehicleIDs = try connectionSessionStorage.vehicleIDs(for: userIdentifier)
        let maintenanceVehicleIDs = try await maintenanceRecordRepository.records(for: userIdentifier).map(\.vehicleID)
        let currentLocalVehicleIDs = try await vehicleDataEraser.localVehicleIDs(for: userIdentifier)
        let mergedVehicleIDs = Self.deduplicatedVehicleIDs(
            vehicleIDs,
            currentLocalVehicleIDs,
            sessionVehicleIDs,
            maintenanceVehicleIDs
        )
        try vehiclePIDCapabilityEraser.deleteCapabilities(for: mergedVehicleIDs)
        try connectionSessionStorage.deleteSessions(for: userIdentifier)
        try await maintenanceRecordRepository.replaceAll([], for: userIdentifier)
        try customOBDPIDDefinitionRepository?.deleteAll(for: userIdentifier)
        try pidDiscoverySnapshotRepository?.deleteAll(for: userIdentifier)
        try communityPIDCacheRepository?.deleteAll(for: userIdentifier)
        try await vehicleDataEraser.removeLocalVehicleCache(for: userIdentifier)
        accountSettingsStore.remove(for: userIdentifier)
        eraseDeviceLocalPreferences()
        await eraseWeatherGridCache()
    }

    /// 端末ローカルに保持している設定5項目と既定アダプター選択をすべて消去します。
    ///
    /// 責務: アカウント切替や次期サインインへ端末ローカル設定を持ち越さないよう、DB 消去とは独立して `UserDefaults` を初期化します。
    func eraseDeviceLocalPreferences() {
        automaticRecordingStore.remove()
        automaticRecordingPromptStore.remove()
        routeRecordingStore.remove()
        vehicleOffDelayStore.remove()
        pollingPresetStore.remove()
        defaultAdapterStore.remove()
    }

    /// 複数経路から収集した車両ID配列を、出現順を保ったまま重複排除します。
    ///
    /// 責務: 車両キャッシュ・セッション・整備記録等から集めたID群を1つの一意な削除対象配列へ統合します。
    /// - Parameter groups: 統合対象の車両ID配列群。
    /// - Returns: 重複を除いた車両ID配列。
    private static func deduplicatedVehicleIDs(_ groups: [VehicleID]...) -> [VehicleID] {
        var seen = Set<VehicleID>()
        var result: [VehicleID] = []
        for group in groups {
            for vehicleID in group where seen.insert(vehicleID).inserted {
                result.append(vehicleID)
            }
        }
        return result
    }
}
