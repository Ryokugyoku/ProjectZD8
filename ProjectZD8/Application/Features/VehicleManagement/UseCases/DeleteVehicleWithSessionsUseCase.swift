import Foundation
import ZD8Domain

/// 1台の登録車両とその接続セッション・整備記録・PID設定を全端末から安全な順序で削除します。
@MainActor
struct DeleteVehicleWithSessionsUseCase {
    /// 車両一括削除を安全に開始または完了できない状態です。
    enum Error: Swift.Error, Equatable {
        /// 対象車両に取得中の接続セッションがあります。
        case activeSession
        /// ローカルの関連データ削除と車両墓石保存は完了しましたが、車両カタログの CloudKit 同期だけ失敗しました。
        case vehicleSynchronizationFailed
    }

    /// 削除対象セッションを取得するローカル履歴境界です。
    private let sessionRepository: any ConnectionSessionRepository
    /// 現在端末のセッションを物理削除する境界です。
    private let localSessionErasureRepository: any ConnectionSessionErasureRepository
    /// 全端末へセッション削除を伝播する CloudKit 境界です。
    private let sessionTransferRepository: any ConnectionSessionTransferRepository
    /// 車両プロフィールへ削除墓石を記録する保存先です。
    private let vehicleRepository: any VehicleRepository
    /// 対象車両の整備記録と写真をカスケード削除する境界です。
    private let maintenanceCascadeDeletion: (any VehicleMaintenanceCascadeDeletionPort)?
    /// 対象車両の車両別 PID 設定を削除する境界です。
    private let pidCapabilityDeletion: (any VehiclePIDCapabilityCascadeDeletionPort)?
    /// 対象車両の独自 OBD PID 定義を削除する境界です（`vehicleID == nil` の共通定義は保持）。
    private let customOBDPIDDefinitionRepository: (any CustomOBDPIDDefinitionRepository)?
    /// 対象車両のライブ探索スナップショットを削除する境界です。
    private let pidDiscoverySnapshotRepository: (any PIDDiscoverySnapshotRepository)?
    /// 車両削除墓石を CloudKit へ即時同期するユースケースです。
    private let synchronizeVehicles: SynchronizeVehiclesUseCase?
    /// CloudKit 同期・削除との競合を防ぐため直列化区間を提供する処理です。省略時はそのまま実行します。
    private let performSynchronized: (@MainActor (@escaping @MainActor () async throws -> Void) async throws -> Void)?
    /// 削除墓石へ記録する現在日時生成処理です。
    private let now: @Sendable () -> Date

    /// 車両削除に必要な履歴・整備・PID設定・車両同期の各境界を固定します。
    ///
    /// 責務: 1件の車両一括削除処理をセッション・整備・PID設定・車両墓石・車両同期の安全順序へ結び付けます。
    /// - Parameters:
    ///   - sessionRepository: 削除対象セッションを取得するローカル履歴境界。
    ///   - localSessionErasureRepository: 現在端末のセッション物理削除境界。
    ///   - sessionTransferRepository: 全端末へセッション削除を伝播する CloudKit 境界。
    ///   - vehicleRepository: 車両プロフィールへ削除墓石を記録する境界。
    ///   - maintenanceCascadeDeletion: 整備記録・写真を安全順序で削除する境界。省略時は実行しません。
    ///   - pidCapabilityDeletion: 車両別 PID 設定を削除する境界。省略時は実行しません。
    ///   - customOBDPIDDefinitionRepository: 車両固有の独自 PID 定義を削除する境界。省略時は実行しません。
    ///   - pidDiscoverySnapshotRepository: 車両固有の探索スナップショットを削除する境界。省略時は実行しません。
    ///   - synchronizeVehicles: 車両墓石を CloudKit へ同期するユースケース。省略時は実行しません。
    ///   - performSynchronized: CloudKit 履歴同期と直列化して削除処理を実行するラッパー。省略時は直列化しません。
    ///   - now: 削除日時生成処理。既定は `Date.init`。
    init(
        sessionRepository: any ConnectionSessionRepository,
        localSessionErasureRepository: any ConnectionSessionErasureRepository,
        sessionTransferRepository: any ConnectionSessionTransferRepository,
        vehicleRepository: any VehicleRepository,
        maintenanceCascadeDeletion: (any VehicleMaintenanceCascadeDeletionPort)? = nil,
        pidCapabilityDeletion: (any VehiclePIDCapabilityCascadeDeletionPort)? = nil,
        customOBDPIDDefinitionRepository: (any CustomOBDPIDDefinitionRepository)? = nil,
        pidDiscoverySnapshotRepository: (any PIDDiscoverySnapshotRepository)? = nil,
        synchronizeVehicles: SynchronizeVehiclesUseCase? = nil,
        performSynchronized: (@MainActor (@escaping @MainActor () async throws -> Void) async throws -> Void)? = nil,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.sessionRepository = sessionRepository
        self.localSessionErasureRepository = localSessionErasureRepository
        self.sessionTransferRepository = sessionTransferRepository
        self.vehicleRepository = vehicleRepository
        self.maintenanceCascadeDeletion = maintenanceCascadeDeletion
        self.pidCapabilityDeletion = pidCapabilityDeletion
        self.customOBDPIDDefinitionRepository = customOBDPIDDefinitionRepository
        self.pidDiscoverySnapshotRepository = pidDiscoverySnapshotRepository
        self.synchronizeVehicles = synchronizeVehicles
        self.performSynchronized = performSynchronized
        self.now = now
    }

    /// 対象車両の関連データをすべて安全順序で削除し、車両墓石の保存と同期を実行します。
    ///
    /// 責務: セッション読取と取得中検証を含め、直列化区間内で関連削除と車両墓石同期を実行します。
    /// - Parameters:
    ///   - vehicleID: 削除する登録車両の安定識別子。
    ///   - accountIdentifier: 車両とセッションを所有する Apple アカウント識別子。
    /// - Throws: `Error.activeSession`、`Error.vehicleSynchronizationFailed`、または各削除境界のエラー。
    func execute(vehicleID: VehicleID, accountIdentifier: String) async throws {
        if let performSynchronized {
            try await performSynchronized {
                try await performDeletion(vehicleID: vehicleID, accountIdentifier: accountIdentifier)
            }
        } else {
            try await performDeletion(vehicleID: vehicleID, accountIdentifier: accountIdentifier)
        }
    }

    /// 検証・セッション削除・整備削除・PID設定削除・車両墓石・車両同期を順に実行します。
    ///
    /// 責務: 途中で失敗した場合でも下位データより先に車両が消えて孤立データが生じない順序を厳守します。
    /// - Parameters:
    ///   - vehicleID: 削除する登録車両の安定識別子。
    ///   - accountIdentifier: 車両とセッションを所有する Apple アカウント識別子。
    private func performDeletion(vehicleID: VehicleID, accountIdentifier: String) async throws {
        let sessions = try sessionRepository.sessions(for: accountIdentifier).filter {
            $0.vehicle?.id == vehicleID
        }
        guard sessions.allSatisfy({ $0.endedAt != nil }) else {
            throw Error.activeSession
        }

        for session in sessions {
            try await sessionTransferRepository.deleteSession(
                session.id,
                for: accountIdentifier
            )
            try localSessionErasureRepository.deleteSession(
                session.id,
                for: accountIdentifier
            )
        }
        try await maintenanceCascadeDeletion?.deleteMaintenanceRecords(
            forVehicleID: vehicleID,
            accountIdentifier: accountIdentifier,
            deletedAt: now()
        )
        try pidCapabilityDeletion?.deleteCapabilities(for: vehicleID)
        try customOBDPIDDefinitionRepository?.deleteAll(
            forVehicleID: vehicleID,
            accountIdentifier: accountIdentifier
        )
        try pidDiscoverySnapshotRepository?.deleteAll(
            forVehicleID: vehicleID,
            accountIdentifier: accountIdentifier
        )
        try await vehicleRepository.deleteVehicle(
            id: vehicleID,
            for: accountIdentifier
        )
        if let synchronizeVehicles {
            do {
                _ = try await synchronizeVehicles.execute(accountIdentifier: accountIdentifier)
            } catch {
                throw Error.vehicleSynchronizationFailed
            }
        }
    }
}
