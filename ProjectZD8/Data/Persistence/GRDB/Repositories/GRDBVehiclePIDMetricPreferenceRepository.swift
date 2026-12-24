import Foundation
import GRDB
import ZD8Domain

/// 車両単位の共通指標手動採用元選択をGRDBへ保存します。
final class GRDBVehiclePIDMetricPreferenceRepository: VehiclePIDMetricPreferenceRepository, @unchecked Sendable {
    /// SQLiteの直列化された読書き境界です。
    private let databaseQueue: DatabaseQueue

    /// 指定DB Queueへ製品版Migrationを適用して生成します。
    ///
    /// 責務: 1件のSQLite接続を現行スキーマ利用可能状態へ移行して採用元設定Repositoryを生成します。
    /// - Parameter databaseQueue: 手動採用元選択を保存するDB Queue。
    /// - Throws: Migrationに失敗した場合のGRDBエラー。
    init(databaseQueue: DatabaseQueue) throws {
        self.databaseQueue = databaseQueue
        try ProjectZD8DatabaseMigrator.migrator.migrate(databaseQueue)
    }

    /// 指定車両に登録されている共通指標別の手動採用元選択を取得します。
    ///
    /// 責務: 1件の車両IDに属する手動採用元選択を `canonicalMetricKey` 昇順で復元します。
    /// - Parameter vehicleID: 照会するアプリ内車両識別子。
    /// - Returns: 保存済みの手動採用元選択一覧。
    /// - Throws: SQLite読込または不正レコードの場合のエラー。
    func preferences(for vehicleID: VehicleID) throws -> [CanonicalMetricPreference] {
        let key = vehicleID.rawValue.uuidString.lowercased()
        return try databaseQueue.read { database in
            let records = try VehiclePIDMetricPreferenceRecord
                .filter(Column("vehicleID") == key)
                .order(Column("canonicalMetricKey"))
                .fetchAll(database)
            return try records.map { record in
                guard let preference = record.makeDomainPreference() else {
                    throw DatabaseError(message: "Vehicle PID metric preference contains an invalid identifier")
                }
                return preference
            }
        }
    }

    /// 指定車両の共通指標に対する手動採用元選択を保存または更新します。
    ///
    /// 責務: `(vehicleID, canonicalMetricKey)` を主キーとして優先採用PIDと更新日時を原子的に保存します。
    /// - Parameter preference: 保存する手動採用元選択。
    /// - Throws: 空キーまたはSQLite書込失敗の場合のエラー。
    func savePreference(_ preference: CanonicalMetricPreference) throws {
        guard !preference.canonicalMetricKey.isEmpty else {
            throw DatabaseError(message: "Canonical metric key must not be empty")
        }
        try databaseQueue.write { database in
            try VehiclePIDMetricPreferenceRecord(preference: preference).save(database)
        }
    }

    /// 指定車両の特定共通指標に対する手動採用元選択を削除します。
    ///
    /// 責務: 1件の共通指標の優先設定を削除して既定解決へ戻せるようにします。
    /// - Parameters:
    ///   - canonicalMetricKey: 削除対象の共通指標キー。
    ///   - vehicleID: 削除対象のアプリ内車両識別子。
    /// - Throws: SQLite削除失敗の場合のエラー。
    func deletePreference(for canonicalMetricKey: String, vehicleID: VehicleID) throws {
        let trimmedKey = canonicalMetricKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { return }
        let vehicleKey = vehicleID.rawValue.uuidString.lowercased()
        _ = try databaseQueue.write { database in
            try VehiclePIDMetricPreferenceRecord
                .filter(Column("vehicleID") == vehicleKey)
                .filter(Column("canonicalMetricKey") == trimmedKey)
                .deleteAll(database)
        }
    }

    /// 指定車両に紐づく手動採用元選択をすべて削除します。
    ///
    /// 責務: 車両削除またはアカウント削除時に残留選択を一括消去します。
    /// - Parameter vehicleID: 削除対象のアプリ内車両識別子。
    /// - Throws: SQLite削除失敗の場合のエラー。
    func deletePreferences(for vehicleID: VehicleID) throws {
        let vehicleKey = vehicleID.rawValue.uuidString.lowercased()
        _ = try databaseQueue.write { database in
            try VehiclePIDMetricPreferenceRecord
                .filter(Column("vehicleID") == vehicleKey)
                .deleteAll(database)
        }
    }
}
