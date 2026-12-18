import Foundation

/// iOSとmacOSで共通の、ルートのモデル一式とモデル間の配線を組み立てる手順です。
///
/// OS固有の生成は `ApplicationPlatformComposing` に任せ、生成順序・共有インスタンス・通知クロージャの捕捉先を
/// この1か所で決めます。各モデルと保存先は1回だけ生成し、同じインスタンスを必要な相手へ渡します。
/// iOSは同じ土台(`makeFoundation`)を使い、常駐リンクと記録の調停役を通す配線だけを `IOSApplicationRoot` で行います。
@MainActor
enum ApplicationRootAssembly {
    /// ルートのモデル一式を組み立てます。
    ///
    /// 責務: 共有する土台を1回だけ生成し、それを共有する各モデルを決まった順序で生成します。
    /// - Parameter platform: OS固有の生成手順。
    /// - Returns: ルートが保持するモデル一式。
    static func makeModels<Platform: ApplicationPlatformComposing>(_ platform: Platform.Type) -> ApplicationRootModels {
        let accountSettings = Platform.makeAccountSettingsModel()
        let foundation = makeFoundation(
            platform,
            narrativeLocaleProvider: { [weak accountSettings] in
                accountSettings?.currentLocale ?? .autoupdatingCurrent
            }
        )
        let repository = foundation.storage.sessions
        let maintenance = Platform.makeMaintenanceModel(database: foundation.database)
        let liveTelemetry = makeLiveTelemetryModel(
            platform,
            database: foundation.database,
            storage: foundation.storage,
            performanceEvents: foundation.performanceEvents,
            lifecycle: foundation.lifecycle
        )
        let vehicleManagement = makeVehicleManagementModel(
            platform,
            database: foundation.database,
            vehicleRepository: foundation.vehicleRepository,
            repository: repository,
            history: foundation.history,
            maintenance: maintenance,
            lifecycle: foundation.lifecycle,
            liveTelemetry: liveTelemetry,
            synchronizationCoordinator: foundation.logHistorySynchronizationCoordinator
        )
        liveTelemetry.sessionWillRestartForVehicleUpdate = { [lifecycle = foundation.lifecycle, weak vehicleManagement] vehicleContext, endedAt in
            VehicleConnectionStartWiring.handleSessionRestartForVehicleUpdate(
                vehicleContext,
                endedAt: endedAt,
                lifecycle: lifecycle,
                vehicleManagement: { vehicleManagement }
            )
        }
        ConnectionSessionActivityRelay.start(lifecycle: foundation.lifecycle, vehicleManagement: vehicleManagement)
        let authentication = Platform.makeAuthenticationSessionModel(
            database: foundation.database,
            vehicleRepository: foundation.vehicleRepository,
            connectionSessionStorage: repository
        )
        return ApplicationRootModels(
            authentication: authentication,
            accountSettings: accountSettings,
            vehicleManagement: vehicleManagement,
            maintenance: maintenance,
            liveTelemetry: liveTelemetry,
            connectionSessionLifecycle: foundation.lifecycle,
            connectionHistory: foundation.history,
            sessionLogAnalysis: foundation.analysis,
            vehicleConditionSummary: foundation.vehicleConditionSummary,
            drivingRouteDetail: foundation.drivingRouteDetail,
            routeAnalysis: foundation.routeAnalysis,
            sessionLocationRecording: foundation.sessionLocationRecording,
            roadRegulationSettings: foundation.roadRegulationSettings,
            sessionRoadRegulationReview: foundation.sessionRoadRegulationReview,
            logHistorySynchronizationCoordinator: foundation.logHistorySynchronizationCoordinator,
            cancelDrivingEnvironmentWork: { await foundation.sessionEnvironmentWeather.cancelAllWork() }
        )
    }

    /// 「エンジン停止とみなす時間」の設定モデルを組み立てます。
    ///
    /// 責務: 端末ローカル(`UserDefaults`)の保存先をユースケースとモデルへ結び付けます。iOSとmacOSで共通です。
    /// - Returns: 設定画面へ渡す設定モデル。
    static func makeVehicleOffDetectionDelayModel() -> VehicleOffDetectionDelayModel {
        VehicleOffDetectionDelayModel(
            preference: VehicleOffDetectionDelayPreferenceUseCase(
                preferencePort: UserDefaultsVehicleOffDetectionDelayStore()
            )
        )
    }

    /// 各モデルが共有する保存先と接続セッション系のモデルを組み立てます。
    ///
    /// 責務: 計測境界・DB接続・接続セッション保存先を1回ずつ生成し、それらを共有する履歴・解析・ライフサイクルのモデルと、
    /// ライフサイクルを観測する走行ルート記録を生成します。
    /// - Parameters:
    ///   - platform: OS固有の生成手順。
    ///   - synchronizationCoordinator: 接続履歴と後処理の CloudKit 操作を直列化する共有コーディネータ。
    ///   - narrativeLocaleProvider: オンデバイスAI要約で使用する現在ロケールの提供クロージャ。
    ///   - sessionEndPersisted: 自動アップロード設定に関係なく、終了を保存できたセッションの通知先。既定は何もしません。
    /// - Returns: PID継続取得と車両管理のモデルを結び付ける前の土台。
    static func makeFoundation<Platform: ApplicationPlatformComposing>(
        _ platform: Platform.Type,
        synchronizationCoordinator: LogHistoryCloudSynchronizationCoordinator = LogHistoryCloudSynchronizationCoordinator(),
        narrativeLocaleProvider: @escaping @Sendable () -> Locale = { .autoupdatingCurrent },
        sessionEndPersisted: @escaping @MainActor (ConnectionSession) -> Void = { _ in }
    ) -> ApplicationRootFoundation {
        let performanceEvents = Platform.makeAcquisitionPerformanceEventPort()
        let database = ApplicationDatabaseConnection()
        let vehicleRepository = Platform.makeLocalVehicleRepository(database: database)
        let storage = ConnectionSessionStorageDependencies.makeProduction(
            openDatabaseQueue: database.databaseQueue,
            performanceEvents: performanceEvents
        )
        let history = makeConnectionHistoryModel(
            platform,
            database: database,
            repository: storage.sessions,
            synchronizationCoordinator: synchronizationCoordinator
        )
        let sessionEnvironmentWeather = DrivingEnvironmentComposition.makeSessionWeatherPort(
            database: database,
            synchronizationCoordinator: synchronizationCoordinator
        )
        let analysisModels = makeAnalysisModels(
            platform,
            database: database,
            vehicleRepository: vehicleRepository,
            storage: storage,
            history: history,
            sessionEnvironmentWeather: sessionEnvironmentWeather,
            synchronizationCoordinator: synchronizationCoordinator,
            narrativeLocaleProvider: narrativeLocaleProvider
        )
        let lifecycle = makeLifecycleModel(
            platform,
            storage: storage,
            history: history,
            sessionEndPersisted: sessionEndPersisted
        )
        let sessionLocation = SessionLocationRecordingAssembly.make(
            components: Platform.makeSessionLocationPlatformComponents(),
            lifecycle: lifecycle,
            database: database
        )
        let sessionRoadRegulationReview = SessionRoadRegulationReviewComposition.makeModel(
            database: database,
            rawLogs: storage.sessions
        )
        let roadRegulationSettings = RoadRegulationAssembly.makeSettingsModel(
            database: database,
            datasetsDidChange: { [weak sessionRoadRegulationReview] in
                sessionRoadRegulationReview?.send(.regulationDatasetsChanged)
            }
        )
        return ApplicationRootFoundation(
            performanceEvents: performanceEvents,
            database: database,
            vehicleRepository: vehicleRepository,
            storage: storage,
            history: history,
            logHistorySynchronizationCoordinator: synchronizationCoordinator,
            analysis: analysisModels.analysis,
            vehicleConditionSummary: analysisModels.vehicleConditionSummary,
            drivingRouteDetail: DrivingRouteComposition.makeDetailModel(database: database),
            routeAnalysis: RouteAnalysisComposition.makeModel(
                database: database,
                environmentPort: sessionEnvironmentWeather
            ),
            sessionEnvironmentWeather: sessionEnvironmentWeather,
            lifecycle: lifecycle,
            sessionLocationRecording: sessionLocation.driver,
            routeRecordingSettings: sessionLocation.settings,
            roadRegulationSettings: roadRegulationSettings,
            sessionRoadRegulationReview: sessionRoadRegulationReview
        )
    }

    /// HOME接続要求を車両識別へ展開するユースケースを組み立てます。
    ///
    /// 責務: 接続要求を指定の車両管理モデルの識別要求へ結び付けます。
    /// - Parameter vehicleManagement: 識別要求を受ける車両管理モデル。
    /// - Returns: HOME接続要求のユースケース。
    static func makeStartVehicleConnection(vehicleManagement: VehicleManagementModel) -> StartVehicleConnectionUseCase {
        StartVehicleConnectionUseCase(identifyVehicle: { vehicleManagement.send(.identifyRequested($0)) })
    }

    /// 接続履歴のモデルを組み立てます。
    ///
    /// 責務: OSの同期と、同じ接続セッション保存先を使う履歴操作のユースケース・軌跡送信境界を履歴モデルへ注入します。
    /// - Parameters:
    ///   - platform: OS固有の生成手順。
    ///   - database: プロセス内で共有する製品DB接続。
    ///   - repository: 接続セッションの保存先。
    ///   - synchronizationCoordinator: CloudKit 同期・アップロード・削除を直列化する共有コーディネータ。
    /// - Returns: 接続履歴のモデル。
    private static func makeConnectionHistoryModel<Platform: ApplicationPlatformComposing>(
        _ platform: Platform.Type,
        database: ApplicationDatabaseConnection,
        repository: ConnectionSessionStorageDependencies.SessionStorage,
        synchronizationCoordinator: LogHistoryCloudSynchronizationCoordinator
    ) -> ConnectionHistoryModel {
        let synchronization = Platform.makeConnectionSessionSynchronization(storage: repository)
        let locationTrackSync = Platform.makeConnectionHistoryLocationTrackSync(
            database: database,
            sessionErasureRepository: repository
        )
        return ConnectionHistoryModel(
            repository: repository,
            synchronizeSessions: synchronization,
            releaseRawCache: ReleaseConnectionSessionRawCacheUseCase(repository: repository),
            deleteSessionEverywhere: DeleteConnectionSessionEverywhereUseCase(
                localRepository: repository,
                transferRepository: ConnectionSessionLocationTrackSyncComposition.makeErasingTransferRepository()
            ),
            reviewInterruptedSession: ReviewInterruptedConnectionSessionUseCase(repository: repository),
            evictStaleRawLogs: EvictStaleConnectionSessionRawLogsUseCase(
                sessionRepository: repository,
                rawLogRepository: repository
            ),
            synchronizationCoordinator: synchronizationCoordinator,
            uploadLocationTrack: locationTrackSync.upload,
            loadPendingLocationTrackSessionIDs: locationTrackSync.loadPendingSessionIDs
        )
    }

    /// 単一セッション解析モデルと車両コンディション総括モデルを組み立てます。
    ///
    /// 責務: PID定義・AI要約ポート・環境ポートを共有しながら解析系2モデルを一括生成します。
    private static func makeAnalysisModels<Platform: ApplicationPlatformComposing>(
        _ platform: Platform.Type,
        database: ApplicationDatabaseConnection,
        vehicleRepository: any VehicleRepository,
        storage: ConnectionSessionStorageDependencies,
        history: ConnectionHistoryModel,
        sessionEnvironmentWeather: any SessionEnvironmentWeatherPort,
        synchronizationCoordinator: LogHistoryCloudSynchronizationCoordinator,
        narrativeLocaleProvider: @escaping @Sendable () -> Locale
    ) -> (analysis: SessionLogAnalysisModel, vehicleConditionSummary: VehicleConditionSummaryModel) {
        let definitionRepository = Platform.makeOBDPIDDefinitionRepository(database: database)
        let narrativeGenerator = FoundationModelsSessionNarrativeGenerator(localeProvider: narrativeLocaleProvider)
        let analysis = makeSessionLogAnalysisModel(
            definitionRepository: definitionRepository,
            repository: storage.sessions,
            vehicleRepository: vehicleRepository,
            environmentPort: sessionEnvironmentWeather,
            narrativePort: narrativeGenerator,
            rawLogRestored: { [weak history] in
                history?.send(.localDataChanged)
            }
        )
        let vehicleConditionSummary = VehicleConditionSummaryComposition.makeModel(
            database: database,
            vehicleRepository: vehicleRepository,
            storage: storage.sessions,
            definitionRepository: definitionRepository,
            narrativePort: narrativeGenerator,
            synchronizationCoordinator: synchronizationCoordinator
        )
        return (analysis, vehicleConditionSummary)
    }

    /// 保存済みPIDログ解析のモデルを組み立てます。
    ///
    /// 責務: 接続セッションのRawログ・PID定義・車両/環境参照・オンデバイスAI要約ポートを解析モデルへ注入し、
    /// Rawログ復元完了を履歴モデルへ通知できるようにします。
    /// - Parameters:
    ///   - definitionRepository: PID定義保存先。
    ///   - repository: 接続セッションの保存先。
    ///   - vehicleRepository: 車両一般分類取得用の車両保存先。
    ///   - environmentPort: 保存済み走行環境データ取得ポート。
    ///   - narrativePort: オンデバイスAIサマリー生成ポート。
    ///   - rawLogRestored: CloudKit から Raw ログを復元した直後に発火する通知クロージャ。
    /// - Returns: 保存済みPIDログ解析のモデル。
    private static func makeSessionLogAnalysisModel(
        definitionRepository: any OBDPIDDefinitionRepository,
        repository: ConnectionSessionStorageDependencies.SessionStorage,
        vehicleRepository: any VehicleRepository,
        environmentPort: any SessionEnvironmentWeatherPort,
        narrativePort: any SessionAnalysisNarrativePort,
        rawLogRestored: @escaping @MainActor () -> Void = {}
    ) -> SessionLogAnalysisModel {
        SessionLogAnalysisModel(
            state: .init(),
            decodeTimeline: DecodeSessionLogTimelineUseCase(
                rawLogRepository: repository,
                definitionRepository: definitionRepository
            ),
            prepareRawLog: PrepareConnectionSessionRawLogUseCase(
                sessionRepository: repository,
                rawLogRepository: repository,
                transferRepository: CloudKitConnectionSessionTransferRepository()
            ),
            rawLogRestored: rawLogRestored,
            narrativePort: narrativePort,
            vehicleRepository: vehicleRepository,
            environmentPort: environmentPort
        )
    }

    /// 接続セッションのライフサイクルのモデルを組み立てます。
    ///
    /// 責務: 接続セッション保存先・取得終了・プロセス復帰の処理と、履歴モデルへの通知を結び付けます。
    /// - Parameters:
    ///   - platform: OS固有の生成手順。
    ///   - storage: 接続セッション保存先一式。
    ///   - history: 保存後の再読込とアップロードを通知する履歴モデル。
    ///   - sessionEndPersisted: 自動アップロード設定に関係なく、終了を保存できたセッションの通知先。
    /// - Returns: 接続セッションのライフサイクルのモデル。
    private static func makeLifecycleModel<Platform: ApplicationPlatformComposing>(
        _ platform: Platform.Type,
        storage: ConnectionSessionStorageDependencies,
        history: ConnectionHistoryModel,
        sessionEndPersisted: @escaping @MainActor (ConnectionSession) -> Void
    ) -> ConnectionSessionLifecycleModel {
        ConnectionSessionLifecycleModel(
            repository: storage.sessions,
            rawLogRepository: storage.sessions,
            acquisitionTerminationRepository: storage.acquisition,
            acquisitionDevice: Platform.makeConnectionSessionAcquisitionDevice(),
            historyDidChange: { history.send(.localDataChanged) },
            endedSessionUploadRequested: { session in
                history.send(.sessionUploadRequested(session.id))
            },
            sessionEndPersisted: sessionEndPersisted,
            recoverRelaunchedSession: storage.makeRelaunchRecovery()
        )
    }

    /// PID継続取得のモデルを組み立てます。
    ///
    /// 責務: 現在セッションの識別子・終了・累積距離をライフサイクルのモデルへ結び付けます。
    /// - Parameters:
    ///   - platform: OS固有の生成手順。
    ///   - database: 製品DB接続。
    ///   - storage: 接続セッション保存先一式。
    ///   - performanceEvents: 取得区間を通知する匿名計測境界。
    ///   - lifecycle: 終了と累積距離を受けるライフサイクルのモデル。
    /// - Returns: PID継続取得のモデル。
    private static func makeLiveTelemetryModel<Platform: ApplicationPlatformComposing>(
        _ platform: Platform.Type,
        database: ApplicationDatabaseConnection,
        storage: ConnectionSessionStorageDependencies,
        performanceEvents: any AcquisitionPerformanceEventPort,
        lifecycle: ConnectionSessionLifecycleModel
    ) -> LiveTelemetryModel {
        Platform.makeLiveTelemetryModel(
            database: database,
            connectionSessionStorage: storage,
            activeSessionID: { await lifecycle.activeSession?.id },
            performanceEvents: performanceEvents,
            sessionDidEnd: { reason, endedAt in lifecycle.send(.endRequested(reason, endedAt: endedAt)) },
            distanceDidChange: { lifecycle.send(.distanceObserved($0)) }
        )
    }

    /// 車両管理のモデルを組み立てます。
    ///
    /// 責務: 車両識別の結果を、接続セッションとPID継続取得の開始、途中登録の車両の関連付けへ結び付けます。
    /// - Parameters:
    ///   - platform: OS固有の生成手順。
    ///   - database: 製品DB接続。
    ///   - repository: 接続セッションの保存先。
    ///   - history: 車両関連セッション削除後に再読込する履歴モデル。
    ///   - lifecycle: 接続セッションのライフサイクルのモデル。
    ///   - liveTelemetry: PID継続取得のモデル。
    ///   - synchronizationCoordinator: 車両削除に伴うセッション削除を履歴同期と直列化する共有コーディネータ。
    /// - Returns: 車両管理のモデル。
    private static func makeVehicleManagementModel<Platform: ApplicationPlatformComposing>(
        _ platform: Platform.Type,
        database: ApplicationDatabaseConnection,
        vehicleRepository: any VehicleRepository,
        repository: ConnectionSessionStorageDependencies.SessionStorage,
        history: ConnectionHistoryModel,
        maintenance: MaintenanceModel,
        lifecycle: ConnectionSessionLifecycleModel,
        liveTelemetry: LiveTelemetryModel,
        synchronizationCoordinator: LogHistoryCloudSynchronizationCoordinator
    ) -> VehicleManagementModel {
        let assignSessions = AssignVehicleToObservedVINConnectionSessionsUseCase(
            repository: repository,
            historyDidChange: { [weak history] in history?.send(.localDataChanged) },
            metadataNeedsSync: { [weak history] in history?.send(.refreshRequested) }
        )
        return Platform.makeVehicleManagementModel(
            database: database,
            vehicleRepository: vehicleRepository,
            connectionSessionRepository: repository,
            performSynchronizedHistoryOperation: { try await synchronizationCoordinator.perform($0) },
            vehicleSessionsDidDelete: { history.send(.refreshRequested) },
            vehicleMaintenanceDidDelete: { maintenance.send(.refreshRequested) },
            connectionVehicleDidResolve: { vehicle, endpoint, identification in
                VehicleConnectionStartWiring.startRegistered(
                    vehicle,
                    endpoint: endpoint,
                    identification: identification,
                    lifecycle: lifecycle,
                    liveTelemetry: liveTelemetry
                )
            },
            unregisteredConnectionDidStart: { endpoint, identification in
                VehicleConnectionStartWiring.startUnregistered(
                    endpoint: endpoint,
                    identification: identification,
                    lifecycle: lifecycle,
                    liveTelemetry: liveTelemetry
                )
            },
            unregisteredConnectionVehicleDidRegister: { vehicle in
                VehicleConnectionStartWiring.applyUnregisteredConnectionVehicleRegistration(
                    vehicle,
                    lifecycle: lifecycle,
                    liveTelemetry: liveTelemetry
                )
            },
            registeredVehicleDidUpdate: { vehicle in
                VehicleConnectionStartWiring.applyRegisteredVehicleUpdate(
                    vehicle,
                    lifecycle: lifecycle,
                    liveTelemetry: liveTelemetry
                )
            },
            vehicleDidRegister: { vehicle, accountIdentifier in
                try VehicleConnectionStartWiring.applyObservedVINVehicleRegistration(
                    vehicle,
                    accountIdentifier: accountIdentifier,
                    lifecycle: lifecycle,
                    liveTelemetry: liveTelemetry,
                    assignSessions: assignSessions
                )
            },
            connectionIdentificationWillBegin: {},
            connectionIdentificationDidEnd: {}
        )
    }
}
