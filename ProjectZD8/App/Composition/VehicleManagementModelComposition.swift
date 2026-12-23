import Foundation
import ZD8Domain

/// iOS と macOS で共有する `VehicleManagementModel` および PR2 補完アダプター群の組み立て手順です。
@MainActor
enum VehicleManagementModelComposition {
    /// 車両管理モデルとローカル同期・カスケード削除・PR2 諸元補完ポートを組み立てます。
    ///
    /// 責務: iOS / macOS 共通でオフライン辞書・Vision OCR・Foundation Models 抽出と `localeProvider` を漏れなく注入します。
    static func makeModel(
        database: ApplicationDatabaseConnection,
        vehicleRepository: any VehicleRepository,
        connectionSessionRepository: any ConnectionSessionRepository & ConnectionSessionErasureRepository,
        identifyForConnection: IdentifyVehicleForConnectionUseCase,
        pidCapabilityRepository: any VehiclePIDCapabilityRepository & AccountVehiclePIDCapabilityErasureRepository,
        pidDefinitionRepository: any OBDPIDDefinitionRepository,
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
        let factory = ProductDatabaseRepositoryFactory()
        let synchronizeVehicles = SynchronizeVehiclesUseCase(
            localRepository: vehicleRepository,
            remoteStore: CloudKitVehicleRemoteStore(accountDeletionCheck: AccountDeletionMarkerComposition.check),
            legacyMigration: UserDefaultsLegacyVehicleCatalogStore(),
            accountDeletionCheck: AccountDeletionMarkerComposition.check
        )
        let maintenanceCascadeDeletion = VehicleCascadeDeletionAdapters.makeMaintenanceDeletion(
            localRepository: factory.makeMaintenanceRecordRepository(database: database),
            remoteStore: CloudKitMaintenanceRemoteStore(accountDeletionCheck: AccountDeletionMarkerComposition.check),
            photoStore: CloudKitMaintenancePhotoRemoteStore(recordStore: CKDatabasePrivateRecordStore()),
            accountDeletionCheck: AccountDeletionMarkerComposition.check
        )
        let deleteVehicleWithSessions = DeleteVehicleWithSessionsUseCase(
            sessionRepository: connectionSessionRepository,
            localSessionErasureRepository: connectionSessionRepository,
            sessionTransferRepository: ConnectionSessionLocationTrackSyncComposition.makeErasingTransferRepository(),
            vehicleRepository: vehicleRepository,
            maintenanceCascadeDeletion: maintenanceCascadeDeletion,
            pidCapabilityDeletion: VehicleCascadeDeletionAdapters.makePIDCapabilityDeletion(
                repository: pidCapabilityRepository
            ),
            synchronizeVehicles: synchronizeVehicles,
            performSynchronized: performSynchronizedHistoryOperation
        )
        return VehicleManagementModel(
            state: VehicleManagementState(),
            repository: vehicleRepository,
            identifyForConnection: identifyForConnection,
            photoImporter: VehiclePhotoFileImporter(),
            specificationLookupPort: OfflineVehicleSpecificationCatalog(),
            documentOCRPort: VisionVehicleDocumentOCRAdapter(),
            specificationExtractionPort: makeSpecificationExtractionPort(),
            localeProvider: localeProvider,
            pidCapabilityRepository: pidCapabilityRepository,
            pidDefinitionRepository: pidDefinitionRepository,
            loadVehicleActivitySummaries: LoadVehicleActivitySummariesUseCase(
                repository: connectionSessionRepository
            ),
            deleteVehicleWithSessions: deleteVehicleWithSessions,
            synchronizeVehicles: synchronizeVehicles,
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
