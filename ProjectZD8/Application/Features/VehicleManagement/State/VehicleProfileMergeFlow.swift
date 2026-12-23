import Foundation
import ZD8Domain

/// 未紐づけ既存車両の抽出と、保留中の OBD 識別子の重複検証付きマージを行う純粋ロジックです。
struct VehicleProfileMergeFlow {
    /// 既存車両への OBD 識別子マージ時に発生し得る拒否理由です。
    enum MergeError: Error, Equatable, Sendable {
        /// マージ対象の車両が見つかりませんでした（削除済みまたは一覧不在）。
        case targetNotFound
        /// 保留中の OBD 識別情報に有効な VIN または OBD 識別子がありません。
        case missingPendingIdentification
        /// 観測した VIN または OBD 識別子が、未削除の別車両へ既に割り当てられています。
        case duplicateIdentifierConflict
    }

    /// 識別子正規化ポリシーです。
    private let matchingPolicy = VehicleConnectionMatchingPolicy()

    /// 登録済み車両一覧から、未削除かつ VIN・OBD 識別子のいずれも未紐づけの候補車両だけを抽出します。
    ///
    /// 責務: `deletedAt == nil` かつ正規化後 `vin` と `obdIdentifier` の双方が `nil` の車両を返します。
    /// - Parameter vehicles: 登録済み車両一覧。
    /// - Returns: OBD 識別子の紐づけ先候補となる車両配列（入力順維持）。
    func unlinkedCandidateVehicles(in vehicles: [VehicleProfile]) -> [VehicleProfile] {
        vehicles.filter { vehicle in
            vehicle.deletedAt == nil
                && matchingPolicy.normalizedIdentifier(vehicle.vin) == nil
                && matchingPolicy.normalizedIdentifier(vehicle.obdIdentifier) == nil
        }
    }

    /// 保留中の識別スナップショットを指定車両へ衝突検査付きで紐づけた新しいプロフィールを返します。
    ///
    /// 責務: 対象車両の存在確認、他車両との識別子重複チェック、`VehicleProfile.linkingIdentifiers` による統合を順に実行します。
    /// - Parameters:
    ///   - snapshot: 確認待ちの OBD 識別スナップショット。
    ///   - targetID: 紐づけ先の既存車両 ID。
    ///   - vehicles: 衝突検証に用いる現在の車両一覧。
    ///   - updatedAt: マージ時の更新日時。
    /// - Returns: `id` とプロフィールを維持し識別子を紐づけた新しい `VehicleProfile`。
    /// - Throws: `MergeError` または `VehicleProfileIdentifierLinkingError`。
    func mergePendingIdentification(
        _ snapshot: VehicleIdentificationSnapshot,
        into targetID: VehicleID,
        in vehicles: [VehicleProfile],
        updatedAt: Date = Date()
    ) throws -> VehicleProfile {
        guard let target = vehicles.first(where: { $0.id == targetID && $0.deletedAt == nil }) else {
            throw MergeError.targetNotFound
        }
        let observedVIN = matchingPolicy.normalizedIdentifier(snapshot.vin)
        let observedOBD = matchingPolicy.normalizedIdentifier(snapshot.obdIdentifier)
        guard observedVIN != nil || observedOBD != nil else {
            throw MergeError.missingPendingIdentification
        }
        if hasDuplicateAssignment(
            observedVIN: observedVIN,
            observedOBD: observedOBD,
            excluding: targetID,
            in: vehicles
        ) {
            throw MergeError.duplicateIdentifierConflict
        }
        return try target.linkingIdentifiers(
            vin: snapshot.vin,
            obdIdentifier: snapshot.obdIdentifier,
            updatedAt: updatedAt
        )
    }

    /// 指定車両以外の未削除車両に観測 VIN または OBD 識別子が既に割り当てられているかを判定します。
    ///
    /// 責務: 同一アカウント内で複数車両へ同じ識別子が重複紐づけされることを防止します。
    private func hasDuplicateAssignment(
        observedVIN: String?,
        observedOBD: String?,
        excluding targetID: VehicleID,
        in vehicles: [VehicleProfile]
    ) -> Bool {
        vehicles.contains { other in
            guard other.id != targetID, other.deletedAt == nil else { return false }
            if let observedVIN, matchingPolicy.normalizedIdentifier(other.vin) == observedVIN {
                return true
            }
            if let observedOBD, matchingPolicy.normalizedIdentifier(other.obdIdentifier) == observedOBD {
                return true
            }
            return false
        }
    }
}
