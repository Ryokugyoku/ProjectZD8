import Foundation
import ZD8Domain

/// 車両コンディション・性能総括のモデルを、iOS と macOS で共有して組み立てます。
///
/// 複数の公開リポジトリ（車両・接続履歴・Rawログ・PID定義・走行環境・整備記録）と
/// オンデバイス AI 要約ポートを束ね、`LoadVehicleConditionSummaryUseCase` 経由で `VehicleConditionSummaryModel` を生成します。
@MainActor
enum VehicleConditionSummaryComposition {
    /// 車両コンディション・性能総括のモデルを生成します。
    ///
    /// 責務: 製品 DB 接続・共有保存先・AI 生成ポートから `LoadVehicleConditionSummaryUseCase` と
    /// `VehicleConditionSummaryModel` を組み立てます。
    /// - Parameters:
    ///   - database: プロセス内で共有する製品 DB 接続。
    ///   - vehicleRepository: プロセス内で共有する車両リポジトリ。
    ///   - storage: 接続セッション・Raw ログの共有保存先。
    ///   - definitionRepository: PID 定義リポジトリ。
    ///   - narrativePort: オンデバイス AI サマリー生成ポート。
    ///   - synchronizationCoordinator: 削除停止ゲート状態を共有する同期コーディネータ。省略時は判定しません。
    ///   - repositoryFactory: 保存先ファクトリ。省略時は統合ログ診断付きの既定ファクトリ。
    /// - Returns: `idle` から始まる `VehicleConditionSummaryModel`。
    static func makeModel(
        database: ApplicationDatabaseConnection,
        vehicleRepository: any VehicleRepository,
        storage: any ConnectionSessionRepository & ConnectionSessionRawLogRepository,
        definitionRepository: any OBDPIDDefinitionRepository,
        narrativePort: (any SessionAnalysisNarrativePort)?,
        synchronizationCoordinator: LogHistoryCloudSynchronizationCoordinator? = nil,
        repositoryFactory: ProductDatabaseRepositoryFactory? = nil,
        deletedSessionIDsProvider: (@MainActor (String) async throws -> Set<ConnectionSessionID>)? = nil
    ) -> VehicleConditionSummaryModel {
        let factory = repositoryFactory ?? .init()
        let environmentRepository = factory.makeDrivingEnvironmentSnapshotRepository(database: database)
        let maintenanceRepository = factory.makeMaintenanceRecordRepository(database: database)
        let resolvedDeletedSessionIDsProvider: @MainActor (String) async throws -> Set<ConnectionSessionID> =
            deletedSessionIDsProvider ?? { accountIdentifier in
            if let synchronizationCoordinator {
                let isSuspended = await MainActor.run { synchronizationCoordinator.isSuspended }
                if isSuspended {
                    return []
                }
            }
            return try await CloudKitConnectionSessionTransferRepository().deletedSessionIDs(for: accountIdentifier)
        }
        let loadSummary = LoadVehicleConditionSummaryUseCase(
            vehicleRepository: vehicleRepository,
            sessionRepository: storage,
            rawLogRepository: storage,
            definitionRepository: definitionRepository,
            environmentRepository: environmentRepository,
            maintenanceRepository: maintenanceRepository,
            deletedSessionIDsProvider: resolvedDeletedSessionIDsProvider
        )
        return VehicleConditionSummaryModel(
            loadSummary: loadSummary,
            narrativePort: narrativePort
        )
    }
}
