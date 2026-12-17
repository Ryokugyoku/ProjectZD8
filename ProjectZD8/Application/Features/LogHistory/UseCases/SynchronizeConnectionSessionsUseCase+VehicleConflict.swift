import Foundation

extension SynchronizeConnectionSessionsUseCase {
    /// ローカルの車両変更を既存CloudKit概要へ再公開すべきかを競合解決規則で判定します。
    ///
    /// 責務: 同等車両またはリモート優位のときは不要な再公開を省き、ローカル優位時のみ `true` を返します。
    /// - Parameters:
    ///   - local: ローカルセッション。
    ///   - remote: CloudKit上の既存セッション概要。
    /// - Returns: CloudKitへ再公開すべき場合は `true`。
    func shouldPublishUpdatedVehicle(
        local: ConnectionSession,
        remote: ConnectionSession
    ) -> Bool {
        switch (local.vehicle, remote.vehicle) {
        case (.some, .none):
            return true
        case (.none, .some), (.none, .none):
            return false
        case let (.some(localVehicle), .some(remoteVehicle)):
            guard localVehicle != remoteVehicle else { return false }
            return shouldLocalVehicleWinConflict(
                localVehicle: localVehicle,
                localUpdatedAt: local.vehicleUpdatedAt,
                remoteVehicle: remoteVehicle,
                remoteUpdatedAt: remote.vehicleUpdatedAt
            )
        }
    }

    /// 異なる車両同士の競合でローカル側が勝つかをLWWとUUID辞書順タイブレークで判定します。
    ///
    /// 責務: 車両更新日時の有無・ミリ秒精度差・UUID辞書順から再公開側の一意性を決定します。
    /// - Parameters:
    ///   - localVehicle: ローカル側車両。
    ///   - localUpdatedAt: ローカル側更新日時。
    ///   - remoteVehicle: リモート側車両。
    ///   - remoteUpdatedAt: リモート側更新日時。
    /// - Returns: ローカル側が勝つ場合は `true`。
    private func shouldLocalVehicleWinConflict(
        localVehicle: ConnectionSessionVehicle,
        localUpdatedAt: Date?,
        remoteVehicle: ConnectionSessionVehicle,
        remoteUpdatedAt: Date?
    ) -> Bool {
        switch (localUpdatedAt, remoteUpdatedAt) {
        case (.some, .none):
            return true
        case (.none, .some):
            return false
        case let (.some(lhsDate), .some(rhsDate)):
            if abs(lhsDate.timeIntervalSince(rhsDate)) > 0.001_001 {
                return lhsDate > rhsDate
            }
            return preferredConflictVehicle(localVehicle, remoteVehicle) == localVehicle
        case (.none, .none):
            return preferredConflictVehicle(localVehicle, remoteVehicle) == localVehicle
        }
    }

    /// 同時刻または日時なしの車両衝突で優先する車両を決定します。
    ///
    /// 責務: `vehicle.id` の小文字UUID辞書順で大きい方を決定的勝者として返します。
    /// - Parameters:
    ///   - lhs: 比較対象の車両。
    ///   - rhs: 比較対象の車両。
    /// - Returns: 決定的タイブレークの勝者。
    private func preferredConflictVehicle(
        _ lhs: ConnectionSessionVehicle,
        _ rhs: ConnectionSessionVehicle
    ) -> ConnectionSessionVehicle {
        let lhsKey = lhs.id.rawValue.uuidString.lowercased()
        let rhsKey = rhs.id.rawValue.uuidString.lowercased()
        if lhsKey != rhsKey {
            return lhsKey > rhsKey ? lhs : rhs
        }
        if lhs.name != rhs.name {
            return lhs.name > rhs.name ? lhs : rhs
        }
        return lhs.displayIdentifier >= rhs.displayIdentifier ? lhs : rhs
    }
}
