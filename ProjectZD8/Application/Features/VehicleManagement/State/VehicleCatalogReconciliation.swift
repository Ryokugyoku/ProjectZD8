import Foundation
import ZD8Domain

/// 画面保持中の車両一覧と読込結果を更新日時で突合した同期方針です。
struct VehicleCatalogReconciliation: Equatable {
    /// 画面へ反映する、更新日時の新しい順の車両一覧です。
    let merged: [VehicleProfile]
    /// 読込結果より新しいか読込結果にないため、保存先へ反映し直す車両です。
    let uploadTargets: [VehicleProfile]

    /// ローカル一覧と読込結果から同期方針を作成します。
    ///
    /// 責務: 同じIDの車両は更新日時の新しい方を採用し、ローカル側を採用したものと読込結果にないものをアップロード対象にします。
    /// - Parameters:
    ///   - local: 画面保持中の車両一覧。
    ///   - remote: リポジトリ読込時点の車両一覧。
    init(local: [VehicleProfile], remote: [VehicleProfile]) {
        let remoteByID = Dictionary(uniqueKeysWithValues: remote.map { ($0.id, $0) })
        var merged: [VehicleProfile] = []
        var uploadTargets: [VehicleProfile] = []
        var syncedIDs: Set<VehicleID> = []

        for localVehicle in local {
            guard let remoteVehicle = remoteByID[localVehicle.id] else {
                merged.append(localVehicle)
                uploadTargets.append(localVehicle)
                continue
            }
            syncedIDs.insert(localVehicle.id)
            if localVehicle.updatedAt > remoteVehicle.updatedAt {
                merged.append(localVehicle)
                uploadTargets.append(localVehicle)
            } else {
                merged.append(remoteVehicle)
            }
        }

        for remoteVehicle in remote where !syncedIDs.contains(remoteVehicle.id) {
            merged.append(remoteVehicle)
        }

        self.merged = merged.sorted { $0.updatedAt > $1.updatedAt }
        self.uploadTargets = uploadTargets
    }

    /// 端末内車両と遠隔車両を、削除墓石を優先しつつ更新日時基準で決定論的に統合します。
    ///
    /// 責務: 2つの車両集合（墓石を含む）を車両IDごとに統合し、同刻時は削除墓石を優先、墓石時は写真データを除去した一覧を返します。
    /// - Parameters:
    ///   - local: 端末内の車両集合（墓石を含む）。
    ///   - remote: 遠隔または移行元の車両集合（墓石を含む）。
    /// - Returns: 墓石を含む統合済み車両一覧（更新日時降順、同刻時はUUID昇順）。
    static func merge(local: [VehicleProfile], remote: [VehicleProfile]) -> [VehicleProfile] {
        var byID: [VehicleID: VehicleProfile] = [:]
        for vehicle in remote {
            byID[vehicle.id] = mergeCandidate(current: byID[vehicle.id], incoming: vehicle)
        }
        for vehicle in local {
            byID[vehicle.id] = mergeCandidate(current: byID[vehicle.id], incoming: vehicle)
        }
        return byID.values
            .map(clearingTombstonePayloadsIfDeleted)
            .sorted { lhs, rhs in
                if lhs.updatedAt == rhs.updatedAt {
                    return lhs.id.rawValue.uuidString < rhs.id.rawValue.uuidString
                }
                return lhs.updatedAt > rhs.updatedAt
            }
    }

    /// 同一車両IDの候補2件から決定論的に採用側を選びます。
    ///
    /// 責務: 更新日時が新しい方を採用し、同刻の場合は削除墓石を優先します。
    private static func mergeCandidate(current: VehicleProfile?, incoming: VehicleProfile) -> VehicleProfile {
        guard let current else { return incoming }
        if incoming.updatedAt > current.updatedAt {
            return incoming
        }
        if incoming.updatedAt == current.updatedAt,
           incoming.deletedAt != nil,
           current.deletedAt == nil {
            return incoming
        }
        return current
    }

    /// 削除済み墓石から写真データ・解析専用設定・型式コード・検査期限を除去して返します。
    ///
    /// 責務: 削除墓石が不要な画像バイナリや付帯メタデータを保持し続けないようにします。
    private static func clearingTombstonePayloadsIfDeleted(_ vehicle: VehicleProfile) -> VehicleProfile {
        guard vehicle.deletedAt != nil,
              vehicle.photoData != nil
                || vehicle.analysisPreferences != nil
                || vehicle.modelCode != nil
                || vehicle.inspectionDueDate != nil else { return vehicle }
        var copy = vehicle
        copy.photoData = nil
        copy.analysisPreferences = nil
        copy.modelCode = nil
        copy.inspectionDueDate = nil
        return copy
    }
}
