import Foundation
import GRDB
import ZD8Domain

/// `vehicles` テーブルの行と Domain 車両プロフィールを相互変換します。
nonisolated struct VehicleRecord: Codable, FetchableRecord, PersistableRecord {
    /// 永続化先テーブル名です。
    static let databaseTableName = "vehicles"
    /// 車両ID文字列（小文字UUID）です。
    let id: String
    /// Appleアカウント識別子です。
    let accountIdentifier: String
    /// 車両識別番号（VIN）です。
    let vin: String
    /// 非VINのOBD由来識別子です。
    let obdIdentifier: String?
    /// 最終更新日時です。
    let updatedAt: Date
    /// 削除墓石日時です。未削除なら `nil` です。
    let deletedAt: Date?
    /// 写真データを含む完全な車両プロフィールJSONです。
    let payload: Data

    /// Domain 車両プロフィールを検索列付き SQLite 行へ変換します。
    ///
    /// 責務: 1件の車両プロフィールを索引列と復元可能な JSON へ符号化します。
    /// - Parameters:
    ///   - vehicle: 永続化する Domain 車両プロフィール。
    ///   - accountIdentifier: 所有する Apple アカウント識別子。
    /// - Throws: JSON 符号化に失敗した場合のエラー。
    init(vehicle: VehicleProfile, accountIdentifier: String) throws {
        id = vehicle.id.rawValue.uuidString.lowercased()
        self.accountIdentifier = accountIdentifier
        vin = vehicle.vin
        obdIdentifier = vehicle.obdIdentifier
        updatedAt = vehicle.updatedAt
        deletedAt = vehicle.deletedAt
        payload = try JSONEncoder().encode(vehicle)
    }

    /// SQLite 行から完全な Domain 車両プロフィールを復元します。
    ///
    /// 責務: 1件の永続化 JSON を Domain 車両プロフィールへ復号します。
    /// - Returns: 復元した車両プロフィール。
    /// - Throws: JSON が不正な場合の復号エラー。
    func makeDomainVehicle() throws -> VehicleProfile {
        try JSONDecoder().decode(VehicleProfile.self, from: payload)
    }
}
