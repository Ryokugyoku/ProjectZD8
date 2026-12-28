#if os(iOS)
import AuthenticationServices
import UIKit
import ZD8Domain

/// iOSアプリケーションで使用する実装依存関係を組み立てます。
@MainActor
enum IOSApplicationComposition: ApplicationPlatformComposing {
    /// iOSプロセスに1本だけ存在する常駐Bluetoothリンク（BLE・Bluetooth Classic）一式です。
    ///
    /// 常駐リンク監視・車両識別・PID継続取得が同じリンクとバイトストリームを共有するため、最初の参照時に1回だけ生成します。
    static let residentLink = IOSResidentAdapterLink.make()

    /// PID定義DB、iOS Bluetooth読取境界、接続中の画面自動ロック抑止を結び付けます。
    ///
    /// 責務: iOSのPID取得依存関係と接続中の画面自動ロック抑止を1件のLiveTelemetry構成へ注入します。
    /// - Returns: デモ、既知BLE UART、または構成済みBluetooth Classic終端で取得できるモデル。
    /// - Parameter sessionDidEnd: PID取得終了原因と終了時刻(`nil` は処理時刻)をLoggingへ通知する処理。
    /// - Parameter distanceDidChange: 取得元付き累積距離をLoggingへ通知する処理。
    /// - Parameter database: PID定義と車両別対応PIDの保存先が共有する製品DB接続。
    /// - Parameter connectionSessionStorage: 同じGRDB Queueを共有する接続session・取得証拠・チャンク・区間・欠損の保存先。
    /// - Parameter activeSessionID: 現在Logging sessionの識別子を返す境界。
    /// - Parameter performanceEvents: 方式B取得区間を通知する匿名計測境界。
    /// - Parameter collectsExperimentalPIDs: 対象車両が実験的PIDを収集するかどうかを返す境界（既定は `false`）。
    ///
    /// BLEおよびBluetooth Classic終端が常駐リンクの保持するアダプターなら、常駐リンク上のトランスポートを使います。
    static func makeLiveTelemetryModel(
        database: ApplicationDatabaseConnection,
        connectionSessionStorage: ConnectionSessionStorageDependencies,
        activeSessionID: @escaping @Sendable () async -> ConnectionSessionID?,
        performanceEvents: any AcquisitionPerformanceEventPort = NoOpAcquisitionPerformanceEventPort(),
        sessionDidEnd: @escaping @MainActor (ConnectionSessionEndReason, Date?) -> Void = { _, _ in },
        distanceDidChange: @escaping @MainActor (ConnectionSessionDistanceObservation) -> Void = { _ in },
        collectsExperimentalPIDs: @escaping @MainActor (VehicleID) async throws -> Bool = { _ in false }
    ) -> LiveTelemetryModel {
        let externalAccessoryConfiguration = IOSExternalAccessoryProtocolConfiguration()
        let residentLink = residentLink
        let live = OBDLinkEXPIDTelemetryAdapter { endpoint in
            try makeBluetoothOBDTransport(
                for: endpoint,
                configuration: externalAccessoryConfiguration,
                residentLink: residentLink,
                isTelemetry: true
            )
        }
        let telemetry = DemoAwareOBDPIDTelemetryAdapter(live: live, demo: DemoOBDPIDTelemetryAdapter())
        return LiveTelemetryModelAssembly.makeModel(
            telemetry: telemetry,
            linkRecovery: DemoAwareLiveTelemetryLinkRecoveryAdapter(live: live),
            definitionRepository: makeOBDPIDDefinitionRepository(database: database),
            capabilityRepository: makeVehiclePIDCapabilityRepository(database: database),
            probeStateRepository: ProductDatabaseRepositoryFactory().makeVehiclePIDProbeStateRepository(database: database),
            metricPreferenceRepository: VehiclePIDPreferenceComposition.makeMetricPreferenceRepository(database: database),
            storage: connectionSessionStorage,
            acquisitionPlatform: makeConnectionSessionAcquisitionDevice().platform,
            activeSessionID: activeSessionID,
            performanceEvents: performanceEvents,
            sessionDidEnd: sessionDidEnd,
            distanceDidChange: distanceDidChange,
            collectsExperimentalPIDs: collectsExperimentalPIDs,
            systemSleepInhibitor: IOSVehicleConnectionScreenSleepInhibitor(),
            acquisitionDiagnostics: OSLogLiveTelemetryAcquisitionDiagnosticsAdapter()
        )
    }

    /// 共有製品DB接続からPID定義保存先を生成し、確認済みseedを非破壊登録します。
    ///
    /// 責務: iOSのPID定義永続化を利用可能なGRDB実装または明示的利用不能境界へ変換します。
    /// - Parameter database: プロセス内で共有する製品DB接続。
    /// - Returns: seed登録済みPID Repository。準備失敗時は元のエラーを診断へ残し、利用不能Repository。
    static func makeOBDPIDDefinitionRepository(
        database: ApplicationDatabaseConnection
    ) -> any OBDPIDDefinitionRepository {
        ProductDatabaseRepositoryFactory().makeOBDPIDDefinitionRepository(database: database)
    }

    /// 共有製品DB接続から車両別対応PID保存先を生成します。
    ///
    /// 責務: iOSの車両別対応PID永続化を利用可能または明示的利用不能境界へ変換します。
    /// - Parameter database: プロセス内で共有する製品DB接続。
    /// - Returns: 車両別対応PID Repository。準備失敗時は元のエラーを診断へ残し、利用不能Repository。
    static func makeVehiclePIDCapabilityRepository(
        database: ApplicationDatabaseConnection
    ) -> any VehiclePIDCapabilityRepository & AccountVehiclePIDCapabilityErasureRepository {
        ProductDatabaseRepositoryFactory().makeVehiclePIDCapabilityRepository(database: database)
    }

    /// 共有製品 DB 接続と旧キャッシュ移行境界から車両保存先を生成します。
    ///
    /// 責務: iOS の車両永続化を GRDB 正本（＋旧 `UserDefaults` 移行）または明示的利用不能境界へ結び付けます。
    /// - Parameter database: プロセス内で共有する製品 DB 接続。
    /// - Returns: 旧キャッシュ移行付きの車両 Repository。
    static func makeLocalVehicleRepository(database: ApplicationDatabaseConnection) -> any VehicleRepository {
        LegacyMigratingVehicleRepository(
            base: ProductDatabaseRepositoryFactory().makeVehicleRepository(database: database),
            legacyMigration: UserDefaultsLegacyVehicleCatalogStore()
        )
    }

    /// GRDB ローカル正本＋CloudKit 同期と iOS Bluetooth 識別・PR2 諸元補完境界を注入した車両管理モデルを生成します。
    ///
    /// 責務: iOS の車両保存・双方向同期・カスケード削除・識別境界と `localeProvider` を VehicleManagement へ結び付けます。
    static func makeVehicleManagementModel(
        database: ApplicationDatabaseConnection,
        vehicleRepository: any VehicleRepository,
        connectionSessionRepository: any ConnectionSessionRepository & ConnectionSessionErasureRepository,
        localeProvider: @escaping @Sendable () -> Locale,
        isReprobeConnectionActive: @escaping @MainActor () -> Bool = { false },
        performSynchronizedHistoryOperation: @escaping @MainActor (@escaping @MainActor () async throws -> Void) async throws -> Void = { try await $0() },
        vehicleSessionsDidDelete: @escaping @MainActor () -> Void = {},
        vehicleMaintenanceDidDelete: @escaping @MainActor () -> Void = {},
        connectionVehicleDidResolve: @escaping @MainActor (VehicleProfile, OBDConnectionEndpoint, VehicleIdentificationSnapshot) -> Void = { _, _, _ in },
        unregisteredConnectionDidStart: @escaping @MainActor (OBDConnectionEndpoint, VehicleIdentificationSnapshot) -> Void = { _, _ in },
        unregisteredConnectionVehicleDidRegister: @escaping @MainActor (VehicleProfile) -> Void = { _ in },
        registeredVehicleDidUpdate: @escaping @MainActor (VehicleProfile) -> Void = { _ in },
        vehicleDidRegister: @escaping @MainActor (VehicleProfile, String) throws -> Void = { _, _ in },
        connectionIdentificationWillBegin: @escaping @MainActor () -> Void = {},
        connectionIdentificationDidEnd: @escaping @MainActor () -> Void = {}
    ) -> VehicleManagementModel {
        let capabilityRepo = makeVehiclePIDCapabilityRepository(database: database)
        let defRepo = makeOBDPIDDefinitionRepository(database: database)
        return VehicleManagementModelComposition.makeModel(
            database: database, vehicleRepository: vehicleRepository, connectionSessionRepository: connectionSessionRepository,
            identifyForConnection: makeVehicleIdentificationUseCase(), pidCapabilityRepository: capabilityRepo,
            pidDefinitionRepository: defRepo,
            pidMetricPreferenceRepository: VehiclePIDPreferenceComposition.makeMetricPreferenceRepository(database: database),
            pidReprobePort: VehiclePIDPreferenceComposition.makeIOSReprobePort(
                database: database, pidCapabilityRepository: capabilityRepo, pidDefinitionRepository: defRepo,
                residentLink: residentLink, isConnectionActive: isReprobeConnectionActive
            ),
            publicPIDMasterRemotePort: CloudKitPublicPIDMasterStore(),
            publicPIDMasterSyncStateRepository: ProductDatabaseRepositoryFactory().makePublicPIDMasterSyncStateRepository(database: database),
            localeProvider: localeProvider, performSynchronizedHistoryOperation: performSynchronizedHistoryOperation,
            vehicleSessionsDidDelete: vehicleSessionsDidDelete, vehicleMaintenanceDidDelete: vehicleMaintenanceDidDelete,
            connectionVehicleDidResolve: connectionVehicleDidResolve, unregisteredConnectionDidStart: unregisteredConnectionDidStart,
            unregisteredConnectionVehicleDidRegister: unregisteredConnectionVehicleDidRegister,
            registeredVehicleDidUpdate: registeredVehicleDidUpdate, vehicleDidRegister: vehicleDidRegister,
            connectionIdentificationWillBegin: connectionIdentificationWillBegin, connectionIdentificationDidEnd: connectionIdentificationDidEnd
        )
    }

    /// GRDB・CloudKit・iOS Bluetooth 境界を注入した `PIDExplorerModel` を生成します。
    ///
    /// 責務: iOS の探索・Hex抽出・独自PID管理・コミュニティ同期を `PIDExplorerComposition` 経由で組み立てます。
    static func makePIDExplorerModel(
        database: ApplicationDatabaseConnection,
        sessionStorage: any ConnectionSessionRepository & ConnectionSessionRawLogRepository,
        definitionRepository: any OBDPIDDefinitionRepository,
        vehicleRepository: any VehicleRepository,
        localeProvider: @escaping @Sendable () -> Locale = { .autoupdatingCurrent },
        canStartDiscovery: @escaping @MainActor () -> Bool = { true },
        requestAdapterOccupancy: @escaping @MainActor (UInt64) -> Bool = { _ in true },
        releaseAdapterOccupancy: @escaping @MainActor (UInt64) -> Void = { _ in },
        outboxDrainController: PIDExplorerOutboxDrainController? = nil
    ) -> PIDExplorerModel {
        let externalAccessoryConfiguration = IOSExternalAccessoryProtocolConfiguration()
        let residentLink = residentLink
        return PIDExplorerComposition.makeModel(
            database: database, sessionStorage: sessionStorage,
            definitionRepository: definitionRepository, vehicleRepository: vehicleRepository,
            makeTransport: { endpoint in
                try makeBluetoothOBDTransport(
                    for: endpoint, configuration: externalAccessoryConfiguration,
                    residentLink: residentLink, isTelemetry: true
                )
            },
            localeProvider: localeProvider, canStartDiscovery: canStartDiscovery,
            requestAdapterOccupancy: requestAdapterOccupancy, releaseAdapterOccupancy: releaseAdapterOccupancy,
            outboxDrainController: outboxDrainController
        )
    }

    /// iOS Bluetooth 識別アダプターとデモ境界を束ねた車両識別ユースケースを生成します。
    ///
    /// 責務: 常駐リンク・ExternalAccessory・デモモードを切替可能な識別ユースケースを構築します。
    private static func makeVehicleIdentificationUseCase() -> IdentifyVehicleForConnectionUseCase {
        let residentLink = residentLink
        let externalAccessoryConfiguration = IOSExternalAccessoryProtocolConfiguration()
        return IdentifyVehicleForConnectionUseCase(
            identification: DemoAwareVehicleIdentificationAdapter(
                live: SerialELMVehicleIdentificationAdapter { endpoint in
                    try makeBluetoothOBDTransport(
                        for: endpoint,
                        configuration: externalAccessoryConfiguration,
                        residentLink: residentLink,
                        isTelemetry: false
                    )
                },
                demo: DemoVehicleIdentificationAdapter()
            )
        )
    }

    /// GRDBとCloudKitを注入したiPhone向け整備モデルを生成します。
    ///
    /// 責務: iPhoneの車両別整備保存、写真取込、端末間同期をMaintenanceへ結び付けます。
    /// - Parameter database: プロセス内で共有する製品DB接続。
    /// - Returns: オフライン保存とCloudKit双方向同期を使用する整備モデル。DB準備失敗時は保存先が利用不能境界になります。
    static func makeMaintenanceModel(database: ApplicationDatabaseConnection) -> MaintenanceModel {
        let repository = ProductDatabaseRepositoryFactory().makeMaintenanceRecordRepository(database: database)
        return MaintenanceModel(
            state: MaintenanceState(),
            repository: repository,
            synchronize: SynchronizeMaintenanceRecordsUseCase(
                localRepository: repository,
                remoteStore: CloudKitMaintenanceRemoteStore(accountDeletionCheck: AccountDeletionMarkerComposition.check),
                photoStore: CloudKitMaintenancePhotoRemoteStore(recordStore: CKDatabasePrivateRecordStore()),
                accountDeletionCheck: AccountDeletionMarkerComposition.check
            ),
            photoImporter: MaintenancePhotoFileImporter()
        )
    }

    /// 明示測定buildだけに匿名signpost adapterを生成します。
    ///
    /// 責務: compile条件と外部run識別子をiOS取得性能event境界へ変換します。
    /// - Returns: 有効な測定条件ではsignpost adapter、それ以外はno-op境界。
    static func makeAcquisitionPerformanceEventPort() -> any AcquisitionPerformanceEventPort {
        #if ACQUISITION_PERFORMANCE_MEASUREMENT
        return OSSignpostAcquisitionPerformanceAdapter.makeIfValid(
            runIdentifier: ProcessInfo.processInfo.environment["PROJECTZD8_ACQUISITION_PERFORMANCE_RUN_ID"]
        ) ?? NoOpAcquisitionPerformanceEventPort()
        #else
        return NoOpAcquisitionPerformanceEventPort()
        #endif
    }

    /// 現在のiOS端末を新規セッションの取得元表示へ変換します。
    ///
    /// 責務: 現在の端末種別とユーザー設定名を1件の取得元端末スナップショットとして生成します。
    /// - Returns: iPhoneまたはiPadの種別と現在端末名。
    static func makeConnectionSessionAcquisitionDevice() -> ConnectionSessionAcquisitionDevice {
        let device = UIDevice.current
        let platform: ConnectionSessionAcquisitionPlatform = device.userInterfaceIdiom == .pad ? .iPad : .iPhone
        let name = device.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return ConnectionSessionAcquisitionDevice(
            platform: platform,
            name: name.isEmpty ? device.model : name
        )
    }

    /// iPhone向けセッション同期ユースケースを生成します。
    ///
    /// 責務: iPhoneのローカルセッション概要とRaw保管をCloudKit双方向同期へ結び付けます。
    /// - Parameter storage: 接続履歴とRawログを保持する共通ローカル保存先。
    /// - Returns: iPhoneで概要を送受信しRawをCloudKitへ保管する同期ユースケース。
    static func makeConnectionSessionSynchronization(
        storage: any ConnectionSessionRepository & ConnectionSessionRawLogRepository & ConnectionSessionErasureRepository
    ) -> SynchronizeConnectionSessionsUseCase {
        SynchronizeConnectionSessionsUseCase(
            sessionRepository: storage,
            rawLogRepository: storage,
            sessionErasureRepository: storage,
            transferRepository: CloudKitConnectionSessionTransferRepository(),
            role: .iPhone,
            accountDeletionCheck: AccountDeletionMarkerComposition.check
        )
    }

    /// iPhone向けの手動アップロード時位置軌跡送信と未送信セッションID照会を生成します。
    ///
    /// 責務: 軌跡の単一セッション送信ユースケースと未送信・要再送ID照会クロージャを履歴モデル向けに組み立てます。
    /// - Parameters:
    ///   - database: プロセス内で共有する製品DB接続。
    ///   - sessionErasureRepository: 他端末削除済み検出時にローカル整合を行う削除境界。
    /// - Returns: 軌跡送信クロージャと未送信ID照会クロージャの組。
    static func makeConnectionHistoryLocationTrackSync(
        database: ApplicationDatabaseConnection,
        sessionErasureRepository: any ConnectionSessionErasureRepository
    ) -> (
        upload: (@MainActor (ConnectionSessionID, String) async throws -> Void)?,
        loadPendingSessionIDs: (@MainActor (String) throws -> Set<ConnectionSessionID>)?
    ) {
        let uploadUseCase = ConnectionSessionLocationTrackSyncComposition.makeUploadUseCase(
            database: database,
            sessionErasureRepository: sessionErasureRepository
        )
        let loadPendingSessionIDs = ConnectionSessionLocationTrackSyncComposition.makePendingSessionIDsLoader(
            database: database
        )
        return (
            upload: { sessionID, accountIdentifier in
                _ = try await uploadUseCase.execute(sessionID: sessionID, accountIdentifier: accountIdentifier)
            },
            loadPendingSessionIDs: loadPendingSessionIDs
        )
    }

    /// iCloud同期とローカル保持を注入したアカウント設定モデルを生成します。
    ///
    /// 責務: iOSの軽量設定保存実装をSettingsユースケースとアカウント設定状態へ結び付けます。
    /// - Returns: Connectionを除く設定をアカウント単位で保持するモデル。
    static func makeAccountSettingsModel() -> AccountSettingsModel {
        AccountSettingsModel(
            settings: AccountSettings(),
            useCase: AccountSettingsUseCase(
                store: UbiquitousKeyValueStoreAccountSettingsStore()
            )
        )
    }

    /// CoreLocationのアダプターを入れた走行ルート記録の部品を生成します。
    ///
    /// 責務: 許可用と取得用の別々の `CLLocationManager` を持つアダプター、端末ローカルの設定の保存先、
    /// 背面でなければ前面とみなす判定を部品へ入れます。メインスレッドで呼びます。
    /// - Returns: 走行ルート記録の部品一式。
    static func makeSessionLocationPlatformComponents() -> SessionLocationPlatformComponents {
        SessionLocationPlatformComponents(
            authorization: IOSCoreLocationAuthorizationAdapter(),
            source: IOSCoreLocationUpdateSource(),
            preference: UserDefaultsRouteRecordingPreferenceStore(),
            isForeground: { UIApplication.shared.applicationState != .background }
        )
    }

    /// 実Apple認証とKeychain保存を注入した認証セッションモデルを生成します。
    ///
    /// 責務: iOS表示ウインドウ、Apple認証、Keychain保存をAuthenticationユースケースへ結び付けます。
    /// - Parameter database: アカウント削除時に消去する車両別対応PIDの保存先が共有する製品DB接続。
    /// - Parameter vehicleRepository: プロセス内で共有する車両 Repository。
    /// - Parameter connectionSessionStorage: アカウント削除時に接続履歴とRawログを消去する共通保存先。
    /// - Returns: 実Appleアカウント認証を使用する認証セッションモデル。
    static func makeAuthenticationSessionModel(
        database: ApplicationDatabaseConnection,
        vehicleRepository: any VehicleRepository,
        connectionSessionStorage: any AccountConnectionSessionErasureRepository
    ) -> AuthenticationSessionModel {
        let authorization = AuthenticationServicesAppleAccountAuthorizationClient {
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first(where: \.isKeyWindow)
        }
        let sessionStore = KeychainAuthenticationSessionStore()
        let accountSettingsStore = UbiquitousKeyValueStoreAccountSettingsStore()
        let defaultAdapterStore = UserDefaultsDefaultAdapterPreferenceStore()
        let sessionRevocation = UbiquitousKeyValueStoreAccountSessionRevocationStore()
        let vehicleDataEraser = VehicleCascadeDeletionAdapters.makeAccountVehicleDataEraser(
            localRepository: vehicleRepository, remoteStore: CloudKitVehicleRemoteStore(), legacyStore: UserDefaultsLegacyVehicleCatalogStore()
        )
        let dataEraser = ProjectZD8AccountDataEraser(
            accountSettingsStore: accountSettingsStore, defaultAdapterStore: defaultAdapterStore,
            connectionSessionStorage: connectionSessionStorage, vehicleDataEraser: vehicleDataEraser,
            vehiclePIDCapabilityEraser: makeVehiclePIDCapabilityRepository(database: database),
            maintenanceRecordRepository: ProductDatabaseRepositoryFactory().makeMaintenanceRecordRepository(database: database),
            automaticRecordingStore: UserDefaultsAutomaticRecordingPreferenceStore(),
            automaticRecordingPromptStore: UserDefaultsAutomaticRecordingChoicePromptCompletionStore(),
            routeRecordingStore: UserDefaultsRouteRecordingPreferenceStore(),
            vehicleOffDelayStore: UserDefaultsVehicleOffDetectionDelayStore(),
            pollingPresetStore: UserDefaultsOBDPollingPresetStore(),
            eraseWeatherGridCache: { await DrivingEnvironmentComposition.sharedWeatherGridCache.clearAll() },
            customOBDPIDDefinitionRepository: PIDExplorerComposition.makeCustomOBDPIDDefinitionRepository(database: database),
            pidDiscoverySnapshotRepository: PIDExplorerComposition.makePIDDiscoverySnapshotRepository(database: database),
            communityPIDCacheRepository: PIDExplorerComposition.makeCommunityPIDCacheRepository(database: database)
        )
        return AccountDeletionComposition.makeAuthenticationSessionModel(
            state: initialAuthenticationState, authorization: authorization, sessionStore: sessionStore,
            sessionRevocation: sessionRevocation, vehicleDataEraser: vehicleDataEraser, dataEraser: dataEraser,
            eraseDeviceLocalPreferencesOnDrainFailure: { dataEraser.eraseDeviceLocalPreferences() }
        )
    }

    /// iOS Bluetooth探索とConnection設定保存を注入した設定プレゼンテーションモデルを生成します。
    ///
    /// 責務: iOSの探索・保存実装をDeviceConnectionユースケースと設定表示境界へ結び付けます。
    /// バックグラウンド状態復元起動時の二重 `CBCentralManager` 起動を防ぐため、初期化時の自動BLE探索は無効化します。
    /// - Returns: 接続済みExternalAccessoryとBLE探索およびデフォルト設定保存を使用するモデル。
    static func makeSettingsPresentationModel() -> IOSSettingsPresentationModel {
        let externalAccessoryConfiguration = IOSExternalAccessoryProtocolConfiguration()
        let externalAccessoryDiscovery = IOSExternalAccessoryAdapterDiscovery(configuration: externalAccessoryConfiguration)
        let residentDiscoveryState = residentLink.discoveryState
        let discovery = DemoIncludedAdapterDiscovery(
            wrapping: IOSBluetoothAdapterDiscovery(
                externalAccessoryDiscovery: externalAccessoryDiscovery,
                lowEnergyDiscovery: AppleCoreBluetoothAdapterDiscovery(),
                residentAdapterState: residentDiscoveryState
            ),
            demoCandidates: DemoOBDAdapter.bluetoothCandidates
        )
        let latestDiscovery = LatestAdapterDiscoveryUseCase(discoverAdapters: DiscoverAdaptersUseCase(discoveryPort: discovery))
        return IOSSettingsPresentationModel(
            state: IOSSettingsState(), latestDiscovery: latestDiscovery,
            defaultAdapterPreference: DefaultAdapterPreferenceUseCase(preferencePort: UserDefaultsDefaultAdapterPreferenceStore()),
            startsDiscoveryOnInit: false, isForeground: { UIApplication.shared.applicationState != .background },
            discoverExternalAccessories: { externalAccessoryDiscovery.connectedAdapters() },
            residentConnectedAdapter: { residentDiscoveryState.connectedBluetoothAdapter() },
            demoBluetoothAdapters: { DemoOBDAdapter.bluetoothCandidates }
        )
    }

    /// 端末ローカルの自動記録設定・選択画面の表示済みフラグ・プライマリーアダプター設定有無を注入したモデルを生成します。
    ///
    /// 責務: iOSの `UserDefaults` 保存実装を自動記録設定・記録開始方法の選択画面・非デモプライマリーアダプター有無の初期読込へ結び付けます。
    /// - Returns: 保存済みの値を読み込んだ自動記録設定モデル。
    static func makeAutomaticRecordingPreferenceModel() -> AutomaticRecordingPreferenceModel {
        let defaultAdapterPreference = DefaultAdapterPreferenceUseCase(
            preferencePort: UserDefaultsDefaultAdapterPreferenceStore()
        )
        return AutomaticRecordingPreferenceModel(
            preference: AutomaticRecordingPreferenceUseCase(preferencePort: UserDefaultsAutomaticRecordingPreferenceStore()),
            promptCompletion: AutomaticRecordingChoicePromptCompletionUseCase(
                completionPort: UserDefaultsAutomaticRecordingChoicePromptCompletionStore()
            ),
            hasPrimaryAdapter: {
                defaultAdapterPreference.load().map { !$0.isDemoAdapter } ?? false
            }
        )
    }

    /// 接続履歴の保存先を注入した未登録車両の警告モデルを生成します。
    ///
    /// 責務: 観測VIN付きセッションの照会境界を未登録車両の警告へ結び付けます。
    /// - Parameter repository: 車両未割当かつ観測VINを持つセッションを照会する保存先。
    /// - Returns: 未サインインの非表示状態から始まる警告モデル。
    static func makeUnassignedObservedVINWarningModel(
        repository: any ObservedVINConnectionSessionRepository
    ) -> UnassignedObservedVINWarningModel {
        UnassignedObservedVINWarningModel(
            loadSessions: LoadUnassignedObservedVINConnectionSessionsUseCase(repository: repository)
        )
    }

    /// 接続履歴の保存先を注入した、車両を特定できなかったログの警告と紐付けのモデルを生成します。
    ///
    /// 責務: 車両不明ログの照会と紐付けを保存先へ結び付け、紐付け後の履歴再読込・メタデータ同期を通知へ結び付けます。
    /// - Parameters:
    ///   - repository: 車両不明ログの照会と紐付けを行う保存先。
    ///   - historyDidChange: 1件以上紐付けた後に履歴を読み込み直させる処理。
    ///   - metadataNeedsSync: 1件以上紐付けた後にCloudKitメタデータ再同期を要求する処理。
    /// - Returns: 未サインインの非表示状態から始まるモデル。
    static func makeVehicleUnknownSessionModel(
        repository: any VehicleUnknownConnectionSessionRepository,
        historyDidChange: @escaping @MainActor () -> Void,
        metadataNeedsSync: @escaping @MainActor () -> Void = {}
    ) -> VehicleUnknownSessionModel {
        VehicleUnknownSessionModel(
            loadSessions: LoadVehicleUnknownConnectionSessionsUseCase(repository: repository),
            assignVehicle: AssignVehicleToVehicleUnknownConnectionSessionsUseCase(
                repository: repository,
                historyDidChange: historyDidChange,
                metadataNeedsSync: metadataNeedsSync
            )
        )
    }

    /// 選択済みiOS Bluetooth終端に対応するELM/STNバイトストリームを生成します。
    ///
    /// 責務: 1件のBLEまたはBluetooth Classic終端を対応するOBDコマンドTransportへ変換します。
    /// BLE・Bluetooth Classic終端は、常駐リンクが同じアダプターを `ready` で保持していれば常駐リンク上のTransportを、
    /// そうでなければ自前のTransportを使います。ただしPID取得では、常駐リンクで始めた記録の間は常駐リンクだけを使い、
    /// `ready` でなければ自前の接続を開かずに失敗します。
    /// - Parameters:
    ///   - endpoint: 選択済みアダプターの物理終端。
    ///   - configuration: Bluetooth Classic用にInfo.plistから読み取ったExternalAccessoryプロトコル許可集合。
    ///   - residentLink: 常駐リンク一式。
    ///   - isTelemetry: PID取得(回復操作を含む)のTransportなら `true`、車両識別なら `false`。
    /// - Returns: 選択済み終端のELM/STN連続バイト通信に使用するTransport。
    /// - Throws: 未構成、対象外Transport、UUID不正、または通信生成条件を満たさない場合の識別エラー。
    ///   常駐リンクで始めた記録の取得で常駐リンクが `ready` でない場合は `OBDPIDTelemetryError.connectionLost`。
    static func makeBluetoothOBDTransport(
        for endpoint: OBDConnectionEndpoint,
        configuration: IOSExternalAccessoryProtocolConfiguration,
        residentLink: IOSResidentAdapterLink,
        isTelemetry: Bool
    ) throws -> any OBDCommandTransport {
        let makeOwnTransport: (OBDConnectionEndpoint) throws -> any OBDCommandTransport
        switch endpoint.transport {
        case .bluetoothLowEnergy:
            makeOwnTransport = { try AppleCoreBluetoothOBDTransport(endpoint: $0) }
        case .bluetoothClassic:
            makeOwnTransport = { try IOSExternalAccessoryOBDTransport(endpoint: $0, configuration: configuration) }
        case .serial:
            throw VehicleIdentificationError.transportUnsupported
        }
        guard isTelemetry else {
            return try residentLink.transportSelector.transport(for: endpoint, fallback: makeOwnTransport)
        }
        return try residentLink.transportSelector.telemetryTransport(for: endpoint, fallback: makeOwnTransport)
    }

    /// Debug UIテストまたは単体テストホストが要求した初期状態、または通常の確認中状態です。
    private static var initialAuthenticationState: AuthenticationState {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-authenticated") {
            return AuthenticationState(
                phase: .signedIn,
                session: AppleAccountSession(userIdentifier: "ui-test-apple-account")
            )
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-test-signed-out") {
            return AuthenticationState(phase: .signedOut)
        }
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return AuthenticationState(phase: .signedOut)
        }
        #endif
        return AuthenticationState()
    }
}
#endif
