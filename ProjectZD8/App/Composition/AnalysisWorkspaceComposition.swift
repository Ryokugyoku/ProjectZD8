import Foundation
import ZD8Domain

/// 解析ワークスペース（第 1 層ハブ＋第 2 層 5 詳細画面）のモデルと全横断ポートを iOS / macOS 共通で組み立てます。
@MainActor
enum AnalysisWorkspaceComposition {
    /// 解析ワークスペースモデルおよび必要なアダプター・ユースケース群を一括生成します。
    ///
    /// 責務: `LoadAnalysisWorkspaceDataUseCase`・`BatchDownloadConnectionSessionRawLogsUseCase`・
    /// `UpdateVehicleAnalysisPreferencesUseCase` と各横断ポートを `App/Composition` 境界で組み立てます。
    static func makeModel(
        database: ApplicationDatabaseConnection,
        vehicleRepository: any VehicleRepository,
        sessionStorage: any ConnectionSessionRepository & ConnectionSessionRawLogRepository,
        definitionRepository: any OBDPIDDefinitionRepository,
        vehicleManagement: VehicleManagementModel,
        history: ConnectionHistoryModel,
        synchronizationCoordinator: LogHistoryCloudSynchronizationCoordinator,
        repositoryFactory: ProductDatabaseRepositoryFactory? = nil,
        deletedSessionIDsProvider: (@MainActor (String) async throws -> Set<ConnectionSessionID>)? = nil
    ) -> AnalysisWorkspaceModel {
        let factory = repositoryFactory ?? .init()
        let capabilityRepository = factory.makeVehiclePIDCapabilityRepository(database: database)
        let metricPreferenceRepository = factory.makeVehiclePIDMetricPreferenceRepository(database: database)
        let environmentRepository = factory.makeDrivingEnvironmentSnapshotRepository(database: database)
        let locationRepository = factory.makeConnectionSessionLocationRepository(database: database)
        let maintenanceRepository = factory.makeMaintenanceRecordRepository(database: database)
        let sessionCacheRepository = factory.makeAnalysisSessionCacheRepository(database: database)

        let maintenanceReadPort = AnalysisMaintenanceReadAdapter(repository: maintenanceRepository)
        let roadRegulationPort = makeRoadRegulationSummaryPort(
            database: database,
            locations: locationRepository,
            rawLogs: sessionStorage,
            repositoryFactory: factory
        )
        let resolvedDeletedIDsProvider = makeDeletedSessionIDsProvider(
            synchronizationCoordinator: synchronizationCoordinator,
            override: deletedSessionIDsProvider
        )
        let loadWorkspace = LoadAnalysisWorkspaceDataUseCase(
            vehicleRepository: vehicleRepository,
            sessionRepository: sessionStorage,
            rawLogRepository: sessionStorage,
            definitionRepository: definitionRepository,
            capabilityRepository: capabilityRepository,
            metricPreferenceRepository: metricPreferenceRepository,
            environmentRepository: environmentRepository,
            locationRepository: locationRepository,
            maintenanceReadPort: maintenanceReadPort,
            roadRegulationPort: roadRegulationPort,
            deletedSessionIDsProvider: resolvedDeletedIDsProvider,
            sessionCachePort: sessionCacheRepository
        )
        let batchDownload = BatchDownloadConnectionSessionRawLogsUseCase(
            sessionRepository: sessionStorage,
            rawLogRepository: sessionStorage,
            transferRepository: CloudKitConnectionSessionTransferRepository(),
            deletedSessionIDsProvider: resolvedDeletedIDsProvider,
            performSynchronized: { try await synchronizationCoordinator.perform($0) },
            rawLogRestored: { [weak history] in history?.send(.localDataChanged) }
        )
        let updatePreferences = UpdateVehicleAnalysisPreferencesUseCase(
            preferencesPort: AnalysisVehiclePreferencesAdapter { [weak vehicleManagement] in
                vehicleManagement
            }
        )
        return AnalysisWorkspaceModel(
            loadWorkspace: loadWorkspace,
            batchDownload: batchDownload,
            updatePreferences: updatePreferences
        )
    }

    /// 交通規制の横断集計アダプターを組み立てます。
    ///
    /// 責務: `RoadRegulationAssembly` の判定ユースケースと版リポジトリを `AnalysisRoadRegulationSummaryPort` へ適合させます。
    private static func makeRoadRegulationSummaryPort(
        database: ApplicationDatabaseConnection,
        locations: any ConnectionSessionLocationRepository,
        rawLogs: any ConnectionSessionRawLogRepository,
        repositoryFactory: ProductDatabaseRepositoryFactory
    ) -> any AnalysisRoadRegulationSummaryPort {
        let evaluation = RoadRegulationAssembly.makeEvaluation(
            database: database,
            locations: locations,
            rawLogs: rawLogs,
            repositoryFactory: repositoryFactory
        )
        let datasets = repositoryFactory.makeRoadRegulationDatasetRepository(database: database)
        return AnalysisRoadRegulationSummaryAdapter(
            evaluate: { sessionID in try await evaluation.execute(sessionID: sessionID) },
            listActiveDatasets: { try datasets.activeDatasets() }
        )
    }

    /// CloudKit 削除墓石セッション ID 取得クロージャを組み立てます。
    ///
    /// 責務: 共有同期コーディネータが停止中（削除・サインアウト進行中）は CloudKit 問い合わせを抑止し空集合を返します。
    private static func makeDeletedSessionIDsProvider(
        synchronizationCoordinator: LogHistoryCloudSynchronizationCoordinator,
        override: (@MainActor (String) async throws -> Set<ConnectionSessionID>)?
    ) -> @MainActor (String) async throws -> Set<ConnectionSessionID> {
        override ?? { accountIdentifier in
            let isSuspended = await MainActor.run { synchronizationCoordinator.isSuspended }
            if isSuspended {
                return []
            }
            return try await CloudKitConnectionSessionTransferRepository().deletedSessionIDs(for: accountIdentifier)
        }
    }
}
