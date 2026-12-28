#if os(macOS)
import AppKit
import AuthenticationServices
import ZD8Domain

/// macOSアプリケーションで使用する実装依存関係を組み立てます。
@MainActor
enum MacOSApplicationComposition: ApplicationPlatformComposing {
    /// PID定義DB、EX USB／MX+ Bluetooth読取、接続中スリープ抑止を結び付けます。
    ///
    /// 責務: macOSのPID取得依存関係と接続中スリープ抑止を1件のLiveTelemetry構成へ注入します。
    /// - Returns: DB登録済みPIDを読み取れるモデル。
    /// - Parameter sessionDidEnd: PID取得終了原因と終了時刻(`nil` は処理時刻)をLoggingへ通知する処理。
    /// - Parameter distanceDidChange: 取得元付き累積距離をLoggingへ通知する処理。
    /// - Parameter database: PID定義と車両別対応PIDの保存先が共有する製品DB接続。
    /// - Parameter connectionSessionStorage: 同じGRDB Queueを共有する接続session・取得証拠・チャンク・区間・欠損の保存先。
    /// - Parameter activeSessionID: 現在Logging sessionの識別子を返す境界。
    /// - Parameter performanceEvents: 方式B取得区間を通知する匿名計測境界。
    /// - Parameter collectsExperimentalPIDs: 対象車両が実験的PIDを収集するかどうかを返す境界（既定は `false`）。
    static func makeLiveTelemetryModel(
        database: ApplicationDatabaseConnection,
        connectionSessionStorage: ConnectionSessionStorageDependencies,
        activeSessionID: @escaping @Sendable () async -> ConnectionSessionID?,
        performanceEvents: any AcquisitionPerformanceEventPort = NoOpAcquisitionPerformanceEventPort(),
        sessionDidEnd: @escaping @MainActor (ConnectionSessionEndReason, Date?) -> Void = { _, _ in },
        distanceDidChange: @escaping @MainActor (ConnectionSessionDistanceObservation) -> Void = { _ in },
        collectsExperimentalPIDs: @escaping @MainActor (VehicleID) async throws -> Bool = { _ in false }
    ) -> LiveTelemetryModel {
        let live = OBDLinkEXPIDTelemetryAdapter { endpoint in
            try makeOBDCommandTransport(for: endpoint)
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
            acquisitionPlatform: .macOS,
            activeSessionID: activeSessionID,
            performanceEvents: performanceEvents,
            sessionDidEnd: sessionDidEnd,
            distanceDidChange: distanceDidChange,
            collectsExperimentalPIDs: collectsExperimentalPIDs,
            systemSleepInhibitor: ProcessInfoVehicleConnectionSystemSleepInhibitor(),
            acquisitionDiagnostics: OSLogLiveTelemetryAcquisitionDiagnosticsAdapter()
        )
    }

    /// 共有製品DB接続からPID定義保存先を生成し、確認済みseedを非破壊登録します。
    ///
    /// 責務: macOSのPID定義永続化を利用可能なGRDB実装または明示的利用不能境界へ変換します。
    /// - Parameter database: プロセス内で共有する製品DB接続。
    /// - Returns: seed登録済みPID Repository。準備失敗時は元のエラーを診断へ残し、利用不能Repository。
    static func makeOBDPIDDefinitionRepository(
        database: ApplicationDatabaseConnection
    ) -> any OBDPIDDefinitionRepository {
        ProductDatabaseRepositoryFactory().makeOBDPIDDefinitionRepository(database: database)
    }

    /// 共有製品DB接続から車両別対応PID保存先を生成します。
    ///
    /// 責務: macOSの車両別対応PID永続化を利用可能または明示的利用不能境界へ変換します。
    /// - Parameter database: プロセス内で共有する製品DB接続。
    /// - Returns: 車両別対応PID Repository。準備失敗時は元のエラーを診断へ残し、利用不能Repository。
    static func makeVehiclePIDCapabilityRepository(
        database: ApplicationDatabaseConnection
    ) -> any VehiclePIDCapabilityRepository & AccountVehiclePIDCapabilityErasureRepository {
        ProductDatabaseRepositoryFactory().makeVehiclePIDCapabilityRepository(database: database)
    }

    /// 共有製品 DB 接続と旧キャッシュ移行境界から車両保存先を生成します。
    ///
    /// 責務: macOS の車両永続化を GRDB 正本（＋旧 `UserDefaults` 移行）または明示的利用不能境界へ結び付けます。
    /// - Parameter database: プロセス内で共有する製品 DB 接続。
    /// - Returns: 旧キャッシュ移行付きの車両 Repository。
    static func makeLocalVehicleRepository(database: ApplicationDatabaseConnection) -> any VehicleRepository {
        LegacyMigratingVehicleRepository(
            base: ProductDatabaseRepositoryFactory().makeVehicleRepository(database: database),
            legacyMigration: UserDefaultsLegacyVehicleCatalogStore()
        )
    }

    /// GRDB ローカル正本＋CloudKit 同期と選択済み ELM/STN アダプター通信・PR2 諸元補完境界を注入した車両管理モデルを生成します。
    ///
    /// 責務: macOS の車両保存・双方向同期・カスケード削除・USB／Bluetooth 識別と `localeProvider` を VehicleManagement へ結び付けます。
    static func makeVehicleManagementModel(
        database: ApplicationDatabaseConnection,
        vehicleRepository: any VehicleRepository,
        connectionSessionRepository: any ConnectionSessionRepository & ConnectionSessionErasureRepository,
        localeProvider: @escaping @Sendable () -> Locale,
        isReprobeConnectionActive: @escaping @MainActor () -> Bool = { false },
        performSynchronizedHistoryOperation: @escaping @MainActor (
            @escaping @MainActor () async throws -> Void
        ) async throws -> Void = { try await $0() },
        vehicleSessionsDidDelete: @escaping @MainActor () -> Void = {},
        vehicleMaintenanceDidDelete: @escaping @MainActor () -> Void = {},
        connectionVehicleDidResolve: @escaping @MainActor (
            VehicleProfile,
            OBDConnectionEndpoint,
            VehicleIdentificationSnapshot
        ) -> Void = { _, _, _ in },
        unregisteredConnectionDidStart: @escaping @MainActor (
            OBDConnectionEndpoint,
            VehicleIdentificationSnapshot
        ) -> Void = { _, _ in },
        unregisteredConnectionVehicleDidRegister: @escaping @MainActor (VehicleProfile) -> Void = { _ in },
        registeredVehicleDidUpdate: @escaping @MainActor (VehicleProfile) -> Void = { _ in },
        vehicleDidRegister: @escaping @MainActor (VehicleProfile, String) throws -> Void = { _, _ in },
        connectionIdentificationWillBegin: @escaping @MainActor () -> Void = {},
        connectionIdentificationDidEnd: @escaping @MainActor () -> Void = {}
    ) -> VehicleManagementModel {
        let identifyForConnection = IdentifyVehicleForConnectionUseCase(
            identification: DemoAwareVehicleIdentificationAdapter(
                live: SerialELMVehicleIdentificationAdapter { endpoint in
                    try makeOBDCommandTransport(for: endpoint)
                },
                demo: DemoVehicleIdentificationAdapter()
            )
        )
        let pidCapabilityRepository = makeVehiclePIDCapabilityRepository(database: database)
        let pidDefinitionRepository = makeOBDPIDDefinitionRepository(database: database)
        return VehicleManagementModelComposition.makeModel(
            database: database,
            vehicleRepository: vehicleRepository,
            connectionSessionRepository: connectionSessionRepository,
            identifyForConnection: identifyForConnection,
            pidCapabilityRepository: pidCapabilityRepository,
            pidDefinitionRepository: pidDefinitionRepository,
            pidMetricPreferenceRepository: VehiclePIDPreferenceComposition.makeMetricPreferenceRepository(database: database),
            pidReprobePort: VehiclePIDPreferenceComposition.makeMacOSReprobePort(
                database: database,
                pidCapabilityRepository: pidCapabilityRepository,
                pidDefinitionRepository: pidDefinitionRepository,
                isConnectionActive: isReprobeConnectionActive
            ),
            publicPIDMasterRemotePort: CloudKitPublicPIDMasterStore(),
            publicPIDMasterSyncStateRepository: ProductDatabaseRepositoryFactory()
                .makePublicPIDMasterSyncStateRepository(database: database),
            localeProvider: localeProvider,
            performSynchronizedHistoryOperation: performSynchronizedHistoryOperation,
            vehicleSessionsDidDelete: vehicleSessionsDidDelete,
            vehicleMaintenanceDidDelete: vehicleMaintenanceDidDelete,
            connectionVehicleDidResolve: connectionVehicleDidResolve,
            unregisteredConnectionDidStart: unregisteredConnectionDidStart,
            unregisteredConnectionVehicleDidRegister: unregisteredConnectionVehicleDidRegister,
            registeredVehicleDidUpdate: registeredVehicleDidUpdate,
            vehicleDidRegister: vehicleDidRegister,
            connectionIdentificationWillBegin: connectionIdentificationWillBegin,
            connectionIdentificationDidEnd: connectionIdentificationDidEnd
        )
    }

    /// GRDB・CloudKit・macOS OBD 境界を注入した `PIDExplorerModel` を生成します。
    ///
    /// 責務: macOS の探索・Hex抽出・独自PID管理・コミュニティ同期を `PIDExplorerComposition` 経由で組み立てます。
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
        PIDExplorerComposition.makeModel(
            database: database, sessionStorage: sessionStorage,
            definitionRepository: definitionRepository, vehicleRepository: vehicleRepository,
            makeTransport: { endpoint in try makeOBDCommandTransport(for: endpoint) },
            localeProvider: localeProvider, canStartDiscovery: canStartDiscovery,
            requestAdapterOccupancy: requestAdapterOccupancy, releaseAdapterOccupancy: releaseAdapterOccupancy,
            outboxDrainController: outboxDrainController
        )
    }

    /// GRDBとCloudKitを注入したmacOS向け整備モデルを生成します。
    ///
    /// 責務: Macの車両別整備保存、写真取込、端末間同期をMaintenanceへ結び付けます。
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
    /// 責務: compile条件と外部run識別子をmacOS取得性能event境界へ変換します。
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

    /// 現在のMacを新規セッションの取得元表示へ変換します。
    ///
    /// 責務: 現在のMacホスト名を1件のmacOS取得元端末スナップショットとして生成します。
    /// - Returns: macOS種別と現在Macのユーザー向けホスト名。
    static func makeConnectionSessionAcquisitionDevice() -> ConnectionSessionAcquisitionDevice {
        let localizedName = Host.current().localizedName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hostName = ProcessInfo.processInfo.hostName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = localizedName.flatMap { $0.isEmpty ? nil : $0 } ?? hostName
        return ConnectionSessionAcquisitionDevice(
            platform: .macOS,
            name: name.isEmpty ? "Mac" : name
        )
    }

    /// Mac向けセッション同期ユースケースを生成します。
    ///
    /// 責務: Macのローカルセッション概要とRaw保管をCloudKit双方向同期へ結び付けます。
    /// - Parameter storage: 接続履歴とRawログを保持する共通ローカル保存先。
    /// - Returns: Macで概要を送受信しRawをCloudKitへ保管する同期ユースケース。
    static func makeConnectionSessionSynchronization(
        storage: any ConnectionSessionRepository & ConnectionSessionRawLogRepository & ConnectionSessionErasureRepository
    ) -> SynchronizeConnectionSessionsUseCase {
        return SynchronizeConnectionSessionsUseCase(
            sessionRepository: storage,
            rawLogRepository: storage,
            sessionErasureRepository: storage,
            transferRepository: CloudKitConnectionSessionTransferRepository(),
            role: .macOS,
            accountDeletionCheck: AccountDeletionMarkerComposition.check
        )
    }

    /// Mac向けの手動アップロード時位置軌跡送信と未送信セッションID照会を返します（macOSでは未使用のため常に `nil`）。
    ///
    /// 責務: macOSでは走行ルート軌跡の送信を行わないため、双方 `nil` の組を返します。
    /// - Parameters:
    ///   - database: プロセス内で共有する製品DB接続。
    ///   - sessionErasureRepository: 他端末削除済み検出時にローカル整合を行う削除境界。
    /// - Returns: `(upload: nil, loadPendingSessionIDs: nil)`。
    static func makeConnectionHistoryLocationTrackSync(
        database: ApplicationDatabaseConnection,
        sessionErasureRepository: any ConnectionSessionErasureRepository
    ) -> (
        upload: (@MainActor (ConnectionSessionID, String) async throws -> Void)?,
        loadPendingSessionIDs: (@MainActor (String) throws -> Set<ConnectionSessionID>)?
    ) {
        (upload: nil, loadPendingSessionIDs: nil)
    }

    /// iCloud同期とローカル保持を注入したアカウント設定モデルを生成します。
    ///
    /// 責務: macOSの軽量設定保存実装をSettingsユースケースとアカウント設定状態へ結び付けます。
    /// - Returns: Connectionを除く設定をアカウント単位で保持するモデル。
    static func makeAccountSettingsModel() -> AccountSettingsModel {
        AccountSettingsModel(
            settings: AccountSettings(),
            useCase: AccountSettingsUseCase(
                store: UbiquitousKeyValueStoreAccountSettingsStore()
            )
        )
    }

    /// 位置を扱わない代替を入れた走行ルート記録の部品を生成します。
    ///
    /// 責務: macOSでは位置を記録しないため、常に未対応を返す許可と、すぐ終わる取得元を部品へ入れます。
    /// - Returns: 常に前面とみなす走行ルート記録の部品一式。
    static func makeSessionLocationPlatformComponents() -> SessionLocationPlatformComponents {
        SessionLocationPlatformComponents(
            authorization: UnavailableLocationAuthorization(),
            source: UnavailableLocationUpdateSource(),
            preference: UserDefaultsRouteRecordingPreferenceStore(),
            isForeground: { true }
        )
    }

    /// 実Apple認証とKeychain保存を注入した認証セッションモデルを生成します。
    ///
    /// 責務: macOS表示ウインドウ、Apple認証、Keychain保存をAuthenticationユースケースへ結び付けます。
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
            NSApplication.shared.keyWindow
                ?? NSApplication.shared.windows.first(where: \.isVisible)
        }
        let sessionStore = KeychainAuthenticationSessionStore()
        let accountSettingsStore = UbiquitousKeyValueStoreAccountSettingsStore()
        let defaultAdapterStore = UserDefaultsDefaultAdapterPreferenceStore()
        let sessionRevocation = UbiquitousKeyValueStoreAccountSessionRevocationStore()
        let vehicleDataEraser = VehicleCascadeDeletionAdapters.makeAccountVehicleDataEraser(
            localRepository: vehicleRepository,
            remoteStore: CloudKitVehicleRemoteStore(),
            legacyStore: UserDefaultsLegacyVehicleCatalogStore()
        )
        let vehiclePIDCapabilityEraser = makeVehiclePIDCapabilityRepository(database: database)
        let dataEraser = ProjectZD8AccountDataEraser(
            accountSettingsStore: accountSettingsStore,
            defaultAdapterStore: defaultAdapterStore,
            connectionSessionStorage: connectionSessionStorage,
            vehicleDataEraser: vehicleDataEraser,
            vehiclePIDCapabilityEraser: vehiclePIDCapabilityEraser,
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
            state: initialAuthenticationState,
            authorization: authorization,
            sessionStore: sessionStore,
            sessionRevocation: sessionRevocation,
            vehicleDataEraser: vehicleDataEraser,
            dataEraser: dataEraser,
            eraseDeviceLocalPreferencesOnDrainFailure: {
                dataEraser.eraseDeviceLocalPreferences()
            }
        )
    }

    /// 実デバイス探索とConnection設定保存を注入した設定プレゼンテーションモデルを生成します。
    ///
    /// 責務: macOSの探索・保存実装をDeviceConnectionユースケースと設定表示境界へ結び付けます。
    /// - Returns: 実際のシステム探索とデフォルト設定保存を使用するmacOS設定プレゼンテーションモデル。
    static func makeSettingsPresentationModel() -> MacOSSettingsPresentationModel {
        let discovery = DemoIncludedAdapterDiscovery(
            wrapping: MacOSAdapterDiscovery(
                systemDiscovery: MacOSSystemAdapterDiscovery(),
                lowEnergyDiscovery: AppleCoreBluetoothAdapterDiscovery()
            ),
            demoCandidates: DemoOBDAdapter.usbCandidates
        )
        let discoverAdapters = DiscoverAdaptersUseCase(discoveryPort: discovery)
        let latestDiscovery = LatestAdapterDiscoveryUseCase(discoverAdapters: discoverAdapters)
        let preferenceStore = UserDefaultsDefaultAdapterPreferenceStore()
        return MacOSSettingsPresentationModel(
            state: MacOSSettingsState(),
            latestDiscovery: latestDiscovery,
            defaultAdapterPreference: DefaultAdapterPreferenceUseCase(
                preferencePort: preferenceStore
            )
        )
    }

    /// 選択済み終端に対応するmacOSのOBDバイトストリームを生成します。
    ///
    /// 責務: 1件の接続終端をUSBシリアル、Bluetooth Classic、または共通BLE Transportへ振り分けます。
    /// - Parameter endpoint: 探索時に物理方式を確定したOBD接続終端。
    /// - Returns: ELM/STNコマンドを送受信できるmacOS Transport。
    /// - Throws: BLE終端の識別子が不正な場合は `VehicleIdentificationError.transportUnsupported`。
    static func makeOBDCommandTransport(
        for endpoint: OBDConnectionEndpoint
    ) throws -> any OBDCommandTransport {
        switch endpoint.transport {
        case .serial:
            return MacOS115200BaudOBDSerialTransport(devicePath: endpoint.systemIdentifier)
        case .bluetoothClassic:
            return MacOSBluetoothRFCOMMOBDTransport(deviceAddress: endpoint.systemIdentifier)
        case .bluetoothLowEnergy:
            return try AppleCoreBluetoothOBDTransport(endpoint: endpoint)
        }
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
