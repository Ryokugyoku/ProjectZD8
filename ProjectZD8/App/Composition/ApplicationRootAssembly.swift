import Foundation
import ZD8Domain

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
        let localeProvider: @Sendable () -> Locale = { [weak accountSettings] in accountSettings?.currentLocale ?? .autoupdatingCurrent }
        weak var weakAnalysisWorkspace: AnalysisWorkspaceModel?
        weak var weakPIDExplorer: PIDExplorerModel?
        let foundation = makeFoundation(
            platform, narrativeLocaleProvider: localeProvider,
            analysisDataDidChange: { weakAnalysisWorkspace?.send(.dataChanged(nil)) }
        )
        let repository = foundation.storage.sessions
        let authentication = Platform.makeAuthenticationSessionModel(
            database: foundation.database, vehicleRepository: foundation.vehicleRepository, connectionSessionStorage: repository
        )
        let maintenance = Platform.makeMaintenanceModel(database: foundation.database)
        let liveTelemetry = makeLiveTelemetryModel(
            platform, database: foundation.database, storage: foundation.storage,
            vehicleRepository: foundation.vehicleRepository, performanceEvents: foundation.performanceEvents,
            lifecycle: foundation.lifecycle, authentication: authentication
        )
        let vehicleManagement = makeVehicleManagementModel(
            platform, database: foundation.database, vehicleRepository: foundation.vehicleRepository,
            repository: repository, history: foundation.history, maintenance: maintenance,
            lifecycle: foundation.lifecycle, liveTelemetry: liveTelemetry, localeProvider: localeProvider,
            synchronizationCoordinator: foundation.logHistorySynchronizationCoordinator,
            analysisDataDidChange: { weakAnalysisWorkspace?.send(.dataChanged(nil)) }, pidExplorer: { weakPIDExplorer }
        )
        let analysisWorkspace = AnalysisWorkspaceComposition.makeModel(
            database: foundation.database, vehicleRepository: foundation.vehicleRepository, sessionStorage: repository,
            definitionRepository: foundation.definitionRepository, vehicleManagement: vehicleManagement,
            history: foundation.history, synchronizationCoordinator: foundation.logHistorySynchronizationCoordinator
        )
        weakAnalysisWorkspace = analysisWorkspace
        liveTelemetry.sessionWillRestartForVehicleUpdate = { [lifecycle = foundation.lifecycle, weak vehicleManagement] vehicleContext, endedAt in
            VehicleConnectionStartWiring.handleSessionRestartForVehicleUpdate(
                vehicleContext, endedAt: endedAt, lifecycle: lifecycle, vehicleManagement: { vehicleManagement }
            )
        }
        ConnectionSessionActivityRelay.start(lifecycle: foundation.lifecycle, vehicleManagement: vehicleManagement)
        let explorerWiring = PIDExplorerComposition.makeRootExplorer(
            liveTelemetry: liveTelemetry,
            vehicleManagement: vehicleManagement,
            database: foundation.database,
            sessionStorage: repository,
            definitionRepository: foundation.definitionRepository,
            vehicleRepository: foundation.vehicleRepository,
            localeProvider: localeProvider
        )
        weakPIDExplorer = explorerWiring.model
        let models = ApplicationRootModels(
            authentication: authentication,
            accountSettings: accountSettings,
            vehicleManagement: vehicleManagement,
            maintenance: maintenance,
            liveTelemetry: liveTelemetry,
            connectionSessionLifecycle: foundation.lifecycle,
            connectionHistory: foundation.history,
            sessionLogAnalysis: foundation.analysis,
            vehicleConditionSummary: foundation.vehicleConditionSummary,
            analysisWorkspace: analysisWorkspace,
            drivingRouteDetail: foundation.drivingRouteDetail,
            connectionSessionDrivingKPI: foundation.connectionSessionDrivingKPI,
            connectionSessionAcquisitionLoad: ConnectionSessionAcquisitionLoadComposition.makeModel(
                storage: foundation.storage, definitionRepository: foundation.definitionRepository,
                vehicleRepository: foundation.vehicleRepository, history: foundation.history
            ),
            routeAnalysis: foundation.routeAnalysis,
            sessionLocationRecording: foundation.sessionLocationRecording,
            roadRegulationSettings: foundation.roadRegulationSettings,
            sessionRoadRegulationReview: foundation.sessionRoadRegulationReview,
            logHistorySynchronizationCoordinator: foundation.logHistorySynchronizationCoordinator,
            cancelDrivingEnvironmentWork: { await foundation.sessionEnvironmentWeather.cancelAllWork() },
            pidExplorer: explorerWiring.model
        )
        explorerWiring.connectAccountDeletionDrain(models)
        return models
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

    /// OBD ポーリングプリセットの設定モデルを組み立てます。
    ///
    /// 責務: 端末ローカル(`UserDefaults`)の保存先をユースケースとモデルへ結び付けます。iOSとmacOSで共通です。
    /// - Returns: 設定画面へ渡すポーリングプリセット設定モデル。
    static func makeOBDPollingPresetModel() -> OBDPollingPresetModel {
        OBDPollingPresetModel(preference: OBDPollingPresetPreferenceUseCase(preferencePort: UserDefaultsOBDPollingPresetStore()))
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
        sessionEndPersisted: @escaping @MainActor (ConnectionSession) -> Void = { _ in },
        analysisDataDidChange: @escaping @MainActor () -> Void = {}
    ) -> ApplicationRootFoundation {
        let performanceEvents = Platform.makeAcquisitionPerformanceEventPort()
        let database = ApplicationDatabaseConnection()
        let vehicleRepository = Platform.makeLocalVehicleRepository(database: database)
        let storage = ConnectionSessionStorageDependencies.makeProduction(
            openDatabaseQueue: database.databaseQueue,
            performanceEvents: performanceEvents
        )
        let definitionRepository = Platform.makeOBDPIDDefinitionRepository(database: database)
        let narrativeGenerator = FoundationModelsSessionNarrativeGenerator(localeProvider: narrativeLocaleProvider)
        let vehicleConditionSummary = VehicleConditionSummaryComposition.makeModel(
            database: database,
            vehicleRepository: vehicleRepository,
            storage: storage.sessions,
            definitionRepository: definitionRepository,
            narrativePort: narrativeGenerator,
            synchronizationCoordinator: synchronizationCoordinator
        )
        let sessionEnvironmentWeather = DrivingEnvironmentComposition.makeSessionWeatherPort(
            database: database,
            synchronizationCoordinator: synchronizationCoordinator
        )
        let history = makeConnectionHistoryModel(
            platform,
            database: database,
            repository: storage.sessions,
            synchronizationCoordinator: synchronizationCoordinator,
            sessionEnvironmentWeather: sessionEnvironmentWeather,
            drivingEnvironmentDidSync: analysisDataDidChange
        )
        let repositoryFactory = ProductDatabaseRepositoryFactory()
        let analysis = makeSessionLogAnalysisModel(
            definitionRepository: definitionRepository, repository: storage.sessions, vehicleRepository: vehicleRepository,
            metricPreferenceRepository: repositoryFactory.makeVehiclePIDMetricPreferenceRepository(database: database),
            environmentPort: sessionEnvironmentWeather, narrativePort: narrativeGenerator,
            sessionCachePort: repositoryFactory.makeAnalysisSessionCacheRepository(database: database),
            rawLogRestored: { [weak history] in history?.send(.localDataChanged) },
            performSynchronized: { try await synchronizationCoordinator.perform($0) }
        )
        let drivingKPI = makeConnectionSessionDrivingKPI(repository: storage.sessions, definitionRepository: definitionRepository, history: history)
        let loadSummaryFlow = ConnectionSessionLoadSummaryComposition.makeFlow(
            storage: storage, definitionRepository: definitionRepository, history: history
        )
        let lifecycle = makeLifecycleModel(
            platform, storage: storage, history: history, computeDrivingKPI: drivingKPI.useCase,
            loadSummaryFlow: loadSummaryFlow, sessionEndPersisted: sessionEndPersisted
        )
        let sessionLocation = SessionLocationRecordingAssembly.make(
            components: Platform.makeSessionLocationPlatformComponents(), lifecycle: lifecycle, database: database
        )
        let roadRegulation = makeRoadRegulationModels(database: database, rawLogs: storage.sessions, datasetsDidChange: analysisDataDidChange)
        return ApplicationRootFoundation(
            performanceEvents: performanceEvents, database: database, vehicleRepository: vehicleRepository,
            definitionRepository: definitionRepository, storage: storage, history: history,
            logHistorySynchronizationCoordinator: synchronizationCoordinator, analysis: analysis,
            vehicleConditionSummary: vehicleConditionSummary,
            drivingRouteDetail: DrivingRouteComposition.makeDetailModel(database: database),
            connectionSessionDrivingKPI: drivingKPI.model,
            routeAnalysis: RouteAnalysisComposition.makeModel(database: database, environmentPort: sessionEnvironmentWeather),
            sessionEnvironmentWeather: sessionEnvironmentWeather, lifecycle: lifecycle,
            sessionLocationRecording: sessionLocation.driver, routeRecordingSettings: sessionLocation.settings,
            roadRegulationSettings: roadRegulation.settings, sessionRoadRegulationReview: roadRegulation.review
        )
    }

    /// 交通規制の設定モデルと解析照合モデルを生成し、データ変更通知で接続します。
    ///
    /// 責務: 交通規制データセット変更時に解析照合モデルへ再読込を通知する配線を組み立てます。
    private static func makeRoadRegulationModels(
        database: ApplicationDatabaseConnection,
        rawLogs: any ConnectionSessionRawLogRepository,
        datasetsDidChange: @escaping @MainActor () -> Void = {}
    ) -> (settings: RoadRegulationSettingsModel, review: SessionRoadRegulationReviewModel) {
        let review = SessionRoadRegulationReviewComposition.makeModel(database: database, rawLogs: rawLogs)
        let settings = RoadRegulationAssembly.makeSettingsModel(
            database: database,
            datasetsDidChange: { [weak review] in
                review?.send(.regulationDatasetsChanged)
                datasetsDidChange()
            }
        )
        return (settings, review)
    }

    /// セッション詳細の走行KPIモデルと終了後算出ユースケースを組み立てます。
    ///
    /// 責務: 4 PID抽出のKPI算出ユースケースを生成し、遅延算出結果を履歴一覧へ非破壊反映する詳細KPIモデルと結び付けます。
    /// - Parameters:
    ///   - repository: 接続セッションとRawログの保存先。
    ///   - definitionRepository: OBD PID定義の取得先。
    ///   - history: 集計済みKPIを一覧へ部分反映する履歴モデル。
    /// - Returns: 算出ユースケースと詳細画面KPIモデルの組。
    private static func makeConnectionSessionDrivingKPI(
        repository: ConnectionSessionStorageDependencies.SessionStorage,
        definitionRepository: any OBDPIDDefinitionRepository,
        history: ConnectionHistoryModel
    ) -> (useCase: ComputeConnectionSessionDrivingKPIUseCase, model: ConnectionSessionDrivingKPIModel) {
        let useCase = ComputeConnectionSessionDrivingKPIUseCase(
            sessionRepository: repository,
            rawLogRepository: repository,
            definitionRepository: definitionRepository
        )
        let model = ConnectionSessionDrivingKPIModel(
            computeKPI: { try await useCase.execute(for: $0) },
            onKPIComputed: { [weak history] in history?.send(.sessionDrivingKPIUpdated($0)) }
        )
        return (useCase, model)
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
    ///   - sessionEnvironmentWeather: 履歴同期後に走行環境データを同期するポート。
    ///   - drivingEnvironmentDidSync: 走行環境データのダウンロード完了時に車両総括へ通知する処理。
    /// - Returns: 接続履歴のモデル。
    private static func makeConnectionHistoryModel<Platform: ApplicationPlatformComposing>(
        _ platform: Platform.Type,
        database: ApplicationDatabaseConnection,
        repository: ConnectionSessionStorageDependencies.SessionStorage,
        synchronizationCoordinator: LogHistoryCloudSynchronizationCoordinator,
        sessionEnvironmentWeather: any SessionEnvironmentWeatherPort,
        drivingEnvironmentDidSync: @escaping @MainActor () -> Void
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
            loadPendingLocationTrackSessionIDs: locationTrackSync.loadPendingSessionIDs,
            synchronizeDrivingEnvironment: { try await sessionEnvironmentWeather.synchronizeCloudSnapshots(for: $0) },
            drivingEnvironmentDidSync: drivingEnvironmentDidSync
        )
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
    ///   - sessionCachePort: 単一セッション解析の端末ローカル永続キャッシュ境界（未注入時は `nil`）。
    ///   - rawLogRestored: CloudKit から Raw ログを復元した直後に発火する通知クロージャ。
    ///   - performSynchronized: 履歴同期・削除処理と直列化してオンデマンド取得を実行するクロージャ。
    /// - Returns: 保存済みPIDログ解析のモデル。
    private static func makeSessionLogAnalysisModel(
        definitionRepository: any OBDPIDDefinitionRepository,
        repository: ConnectionSessionStorageDependencies.SessionStorage,
        vehicleRepository: any VehicleRepository,
        metricPreferenceRepository: (any VehiclePIDMetricPreferenceRepository)? = nil,
        environmentPort: any SessionEnvironmentWeatherPort,
        narrativePort: any SessionAnalysisNarrativePort,
        sessionCachePort: (any AnalysisSessionCachePort)? = nil,
        rawLogRestored: @escaping @MainActor () -> Void = {},
        performSynchronized: @escaping PrepareConnectionSessionRawLogUseCase.PerformSynchronized = { try await $0() }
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
                transferRepository: CloudKitConnectionSessionTransferRepository(),
                performSynchronized: performSynchronized
            ),
            rawLogRestored: rawLogRestored,
            narrativePort: narrativePort,
            vehicleRepository: vehicleRepository,
            metricPreferenceRepository: metricPreferenceRepository,
            environmentPort: environmentPort,
            sessionCachePort: sessionCachePort
        )
    }

    /// 接続セッションのライフサイクルのモデルを組み立てます。
    ///
    /// 責務: 接続セッション保存先・取得終了・プロセス復帰の処理と、履歴モデルへの通知および終了後KPI集計を結び付けます。
    /// - Parameters:
    ///   - platform: OS固有の生成手順。
    ///   - storage: 接続セッション保存先一式。
    ///   - history: 保存後の再読込とアップロード・KPI更新を通知する履歴モデル。
    ///   - computeDrivingKPI: 終了確定後に走行KPIをバックグラウンド集計するユースケース。
    ///   - sessionEndPersisted: 自動アップロード設定に関係なく、終了を保存できたセッションの通知先。
    /// - Returns: 接続セッションのライフサイクルのモデル。
    private static func makeLifecycleModel<Platform: ApplicationPlatformComposing>(
        _ platform: Platform.Type,
        storage: ConnectionSessionStorageDependencies,
        history: ConnectionHistoryModel,
        computeDrivingKPI: ComputeConnectionSessionDrivingKPIUseCase,
        loadSummaryFlow: ConnectionSessionLoadSummaryFlow,
        sessionEndPersisted: @escaping @MainActor (ConnectionSession) -> Void
    ) -> ConnectionSessionLifecycleModel {
        ConnectionSessionLifecycleModel(
            repository: storage.sessions,
            rawLogRepository: storage.sessions,
            acquisitionTerminationRepository: storage.acquisition,
            acquisitionDevice: Platform.makeConnectionSessionAcquisitionDevice(),
            historyDidChange: { history.send(.localDataChanged) },
            endedSessionUploadRequested: { history.send(.sessionUploadRequested($0.id)) },
            sessionEndPersisted: sessionEndPersisted,
            recoverRelaunchedSession: storage.makeRelaunchRecovery(),
            computeDrivingKPI: { try? await computeDrivingKPI.execute(for: $0) },
            drivingKPIComputed: { history.send(.sessionDrivingKPIUpdated($0)) },
            loadSummaryFlow: loadSummaryFlow
        )
    }

    /// PID継続取得のモデルを組み立てます。
    ///
    /// 責務: 現在セッションの識別子・終了・累積距離をライフサイクルのモデルへ結び付けます。
    /// - Parameters:
    ///   - platform: OS固有の生成手順。
    ///   - database: 製品DB接続。
    ///   - storage: 接続セッション保存先一式。
    ///   - vehicleRepository: 車両ごとの実験的PID収集設定を解決する車両リポジトリ。
    ///   - performanceEvents: 取得区間を通知する匿名計測境界。
    ///   - lifecycle: 終了と累積距離を受けるライフサイクルのモデル。
    ///   - authentication: 実験的 PID 収集設定のアカウント識別子フォールバックを参照する認証セッションモデル。
    /// - Returns: PID継続取得のモデル。
    private static func makeLiveTelemetryModel<Platform: ApplicationPlatformComposing>(
        _ platform: Platform.Type,
        database: ApplicationDatabaseConnection,
        storage: ConnectionSessionStorageDependencies,
        vehicleRepository: any VehicleRepository,
        performanceEvents: any AcquisitionPerformanceEventPort,
        lifecycle: ConnectionSessionLifecycleModel,
        authentication: AuthenticationSessionModel
    ) -> LiveTelemetryModel {
        Platform.makeLiveTelemetryModel(
            database: database,
            connectionSessionStorage: storage,
            activeSessionID: { await lifecycle.activeSession?.id },
            performanceEvents: performanceEvents,
            sessionDidEnd: { reason, endedAt in lifecycle.send(.endRequested(reason, endedAt: endedAt)) },
            distanceDidChange: { lifecycle.send(.distanceObserved($0)) },
            collectsExperimentalPIDs: { vehicleID in
                let accountIdentifier = lifecycle.activeSession?.accountIdentifier
                    ?? authentication.state.session?.userIdentifier
                guard let accountIdentifier, !accountIdentifier.isEmpty else {
                    return false
                }
                let vehicles = try await vehicleRepository.loadVehicles(for: accountIdentifier)
                return vehicles.first(where: { $0.id == vehicleID })?.collectsExperimentalPIDs ?? false
            }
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
        localeProvider: @escaping @Sendable () -> Locale,
        synchronizationCoordinator: LogHistoryCloudSynchronizationCoordinator,
        analysisDataDidChange: @escaping @MainActor () -> Void = {},
        pidExplorer: @escaping @MainActor () -> PIDExplorerModel?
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
            localeProvider: localeProvider,
            isReprobeConnectionActive: { [weak liveTelemetry] in liveTelemetry?.state.isConnectionActive ?? false },
            performSynchronizedHistoryOperation: { try await synchronizationCoordinator.perform($0) },
            vehicleSessionsDidDelete: {
                history.send(.refreshRequested)
                analysisDataDidChange()
            },
            vehicleMaintenanceDidDelete: {
                maintenance.send(.refreshRequested)
                analysisDataDidChange()
            },
            connectionVehicleDidResolve: { vehicle, endpoint, identification in
                PIDExplorerComposition.performAfterDrainingDiscovery(pidExplorer) {
                    VehicleConnectionStartWiring.startRegistered(
                        vehicle, endpoint: endpoint, identification: identification, lifecycle: lifecycle, liveTelemetry: liveTelemetry
                    )
                }
            },
            unregisteredConnectionDidStart: { endpoint, identification in
                PIDExplorerComposition.performAfterDrainingDiscovery(pidExplorer) {
                    VehicleConnectionStartWiring.startUnregistered(
                        endpoint: endpoint, identification: identification, lifecycle: lifecycle, liveTelemetry: liveTelemetry
                    )
                }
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
            // macOS には常駐リンク調停役が存在しないため通知先は空（排他自体は占有状態と makeRootExplorer で完結）
            connectionIdentificationWillBegin: {},
            connectionIdentificationDidEnd: {}
        )
    }
}
