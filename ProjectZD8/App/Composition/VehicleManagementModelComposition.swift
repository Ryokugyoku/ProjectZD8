import Foundation
import ZD8Domain

/// iOS と macOS で共有する `VehicleManagementModel` および PR2/PR3 補完アダプター群の組み立て手順です。
@MainActor
enum VehicleManagementModelComposition {
    /// 車両管理モデルとローカル同期・カスケード削除・諸元補完ポート（RAG/NHTSA/Web 取得含む）を組み立てます。
    ///
    /// 責務: iOS / macOS 共通で統合諸元検索・Vision OCR・Foundation Models 抽出・安全 Web 取得と `localeProvider` を漏れなく注入します。
    static func makeModel(
        database: ApplicationDatabaseConnection,
        vehicleRepository: any VehicleRepository,
        connectionSessionRepository: any ConnectionSessionRepository & ConnectionSessionErasureRepository,
        identifyForConnection: IdentifyVehicleForConnectionUseCase,
        pidCapabilityRepository: any VehiclePIDCapabilityRepository & AccountVehiclePIDCapabilityErasureRepository,
        pidDefinitionRepository: any OBDPIDDefinitionRepository,
        pidMetricPreferenceRepository: (any VehiclePIDMetricPreferenceRepository)? = nil,
        pidReprobePort: (any VehiclePIDReprobePort)? = nil,
        publicPIDMasterRemotePort: (any PublicPIDMasterRemotePort)? = nil,
        publicPIDMasterSyncStateRepository: (any PublicPIDMasterSyncStateRepository)? = nil,
        localeProvider: @escaping @Sendable () -> Locale,
        performSynchronizedHistoryOperation: @escaping @MainActor (
            @escaping @MainActor () async throws -> Void
        ) async throws -> Void,
        vehicleSessionsDidDelete: @escaping @MainActor () -> Void,
        vehicleMaintenanceDidDelete: @escaping @MainActor () -> Void,
        connectionVehicleDidResolve: @escaping @MainActor (
            VehicleProfile,
            OBDConnectionEndpoint,
            VehicleIdentificationSnapshot
        ) -> Void,
        unregisteredConnectionDidStart: @escaping @MainActor (
            OBDConnectionEndpoint,
            VehicleIdentificationSnapshot
        ) -> Void,
        unregisteredConnectionVehicleDidRegister: @escaping @MainActor (VehicleProfile) -> Void,
        registeredVehicleDidUpdate: @escaping @MainActor (VehicleProfile) -> Void,
        vehicleDidRegister: @escaping @MainActor (VehicleProfile, String) throws -> Void,
        connectionIdentificationWillBegin: @escaping @MainActor () -> Void,
        connectionIdentificationDidEnd: @escaping @MainActor () -> Void
    ) -> VehicleManagementModel {
        let synchronizeVehicles = makeSynchronizeVehiclesUseCase(vehicleRepository: vehicleRepository)
        let metricPreferenceRepository = pidMetricPreferenceRepository
            ?? VehiclePIDPreferenceComposition.makeMetricPreferenceRepository(database: database)
        let deleteVehicleWithSessions = makeDeleteVehicleWithSessionsUseCase(
            database: database,
            vehicleRepository: vehicleRepository,
            connectionSessionRepository: connectionSessionRepository,
            pidCapabilityRepository: pidCapabilityRepository,
            synchronizeVehicles: synchronizeVehicles,
            performSynchronizedHistoryOperation: performSynchronizedHistoryOperation
        )
        let synchronizePublicPIDMaster = makeSynchronizePublicPIDMasterUseCase(
            database: database,
            pidDefinitionRepository: pidDefinitionRepository,
            publicPIDMasterRemotePort: publicPIDMasterRemotePort,
            publicPIDMasterSyncStateRepository: publicPIDMasterSyncStateRepository
        )
        return VehicleManagementModel(
            state: VehicleManagementState(),
            repository: vehicleRepository,
            identifyForConnection: identifyForConnection,
            photoImporter: VehiclePhotoFileImporter(),
            specificationLookupPort: CompositeVehicleSpecificationLookupAdapter(),
            documentOCRPort: VisionVehicleDocumentOCRAdapter(),
            specificationExtractionPort: makeSpecificationExtractionPort(),
            webPageTextFetchPort: SafeHTTPWebPageTextFetcher(),
            localeProvider: localeProvider,
            pidCapabilityRepository: pidCapabilityRepository,
            pidDefinitionRepository: pidDefinitionRepository,
            pidMetricPreferenceRepository: metricPreferenceRepository,
            pidReprobePort: pidReprobePort,
            loadVehicleActivitySummaries: LoadVehicleActivitySummariesUseCase(
                repository: connectionSessionRepository
            ),
            deleteVehicleWithSessions: deleteVehicleWithSessions,
            synchronizeVehicles: synchronizeVehicles,
            synchronizePublicPIDMaster: synchronizePublicPIDMaster,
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

    /// 車両同期ユースケースを生成します。
    ///
    /// 責務: `makeModel` の関数長を抑えつつローカル車両保存先と CloudKit 同期・旧キャッシュ移行を組み立てます。
    private static func makeSynchronizeVehiclesUseCase(
        vehicleRepository: any VehicleRepository
    ) -> SynchronizeVehiclesUseCase {
        SynchronizeVehiclesUseCase(
            localRepository: vehicleRepository,
            remoteStore: CloudKitVehicleRemoteStore(accountDeletionCheck: AccountDeletionMarkerComposition.check),
            legacyMigration: UserDefaultsLegacyVehicleCatalogStore(),
            accountDeletionCheck: AccountDeletionMarkerComposition.check
        )
    }

    /// 車両削除と関連セッション・整備記録・PID 能力カスケード削除ユースケースを生成します。
    ///
    /// 責務: `makeModel` の関数長を抑えつつ同期付きカスケード削除境界を組み立てます。
    private static func makeDeleteVehicleWithSessionsUseCase(
        database: ApplicationDatabaseConnection,
        vehicleRepository: any VehicleRepository,
        connectionSessionRepository: any ConnectionSessionRepository & ConnectionSessionErasureRepository,
        pidCapabilityRepository: any VehiclePIDCapabilityRepository & AccountVehiclePIDCapabilityErasureRepository,
        synchronizeVehicles: SynchronizeVehiclesUseCase,
        performSynchronizedHistoryOperation: @escaping @MainActor (
            @escaping @MainActor () async throws -> Void
        ) async throws -> Void
    ) -> DeleteVehicleWithSessionsUseCase {
        let factory = ProductDatabaseRepositoryFactory()
        let maintenanceCascadeDeletion = VehicleCascadeDeletionAdapters.makeMaintenanceDeletion(
            localRepository: factory.makeMaintenanceRecordRepository(database: database),
            remoteStore: CloudKitMaintenanceRemoteStore(accountDeletionCheck: AccountDeletionMarkerComposition.check),
            photoStore: CloudKitMaintenancePhotoRemoteStore(recordStore: CKDatabasePrivateRecordStore()),
            accountDeletionCheck: AccountDeletionMarkerComposition.check
        )
        return DeleteVehicleWithSessionsUseCase(
            sessionRepository: connectionSessionRepository,
            localSessionErasureRepository: connectionSessionRepository,
            sessionTransferRepository: ConnectionSessionLocationTrackSyncComposition.makeErasingTransferRepository(),
            vehicleRepository: vehicleRepository,
            maintenanceCascadeDeletion: maintenanceCascadeDeletion,
            pidCapabilityDeletion: VehicleCascadeDeletionAdapters.makePIDCapabilityDeletion(
                repository: pidCapabilityRepository
            ),
            customOBDPIDDefinitionRepository: VehicleCascadeDeletionAdapters.makeCustomOBDPIDDeletion(
                database: database
            ),
            pidDiscoverySnapshotRepository: VehicleCascadeDeletionAdapters.makePIDDiscoverySnapshotDeletion(
                database: database
            ),
            synchronizeVehicles: synchronizeVehicles,
            performSynchronized: performSynchronizedHistoryOperation
        )
    }

    /// Public PID マスタ同期ユースケースを生成します。
    ///
    /// 責務: `makeModel` の関数長を抑えつつ Public DB 読取・同期状態永続化・診断出力ポートを組み立てます。
    private static func makeSynchronizePublicPIDMasterUseCase(
        database: ApplicationDatabaseConnection,
        pidDefinitionRepository: any OBDPIDDefinitionRepository,
        publicPIDMasterRemotePort: (any PublicPIDMasterRemotePort)?,
        publicPIDMasterSyncStateRepository: (any PublicPIDMasterSyncStateRepository)?
    ) -> SynchronizePublicPIDMasterUseCase {
        let syncStateRepository = publicPIDMasterSyncStateRepository
            ?? ProductDatabaseRepositoryFactory().makePublicPIDMasterSyncStateRepository(database: database)
        return SynchronizePublicPIDMasterUseCase(
            remotePort: publicPIDMasterRemotePort ?? CloudKitPublicPIDMasterStore(),
            syncStateRepository: syncStateRepository,
            definitionRepository: pidDefinitionRepository,
            diagnostics: OSLogPublicPIDMasterSyncDiagnosticsAdapter()
        )
    }

    /// 環境に応じたオンデバイス車両諸元抽出ポートを生成します。
    ///
    /// 責務: `FoundationModels` 利用可能環境では `LiveFoundationModelsVehicleSpecClient` を接続します。
    private static func makeSpecificationExtractionPort() -> any VehicleSpecificationExtractionPort {
        #if canImport(FoundationModels)
        FoundationModelsVehicleSpecExtractor(client: LiveFoundationModelsVehicleSpecClient())
        #else
        FoundationModelsVehicleSpecExtractor(client: nil)
        #endif
    }
}
