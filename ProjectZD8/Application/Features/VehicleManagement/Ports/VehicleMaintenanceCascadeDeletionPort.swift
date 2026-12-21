import Foundation
import ZD8Domain

/// 車両削除時に該当車両へ紐づく整備記録および整備写真をカスケード削除する境界です。
@MainActor
protocol VehicleMaintenanceCascadeDeletionPort {
    /// 指定車両に属する整備記録を墓石化して遠隔・ローカルへ確定反映し、孤立写真を削除します。
    ///
    /// 責務: 車両削除の一環として対象車両の整備記録と写真を安全な順序で削除済みへ移行します。
    /// - Parameters:
    ///   - vehicleID: 削除対象車両の安定識別子。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - deletedAt: 削除墓石へ記録する日時。
    /// - Throws: 遠隔カタログ保存、写真削除、またはローカル反映に失敗した場合のエラー。
    func deleteMaintenanceRecords(
        forVehicleID vehicleID: VehicleID,
        accountIdentifier: String,
        deletedAt: Date
    ) async throws
}
