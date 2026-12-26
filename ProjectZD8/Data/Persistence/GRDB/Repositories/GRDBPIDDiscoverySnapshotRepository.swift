import Foundation
import GRDB
import ZD8Domain

/// ライブ探索で収集した直近の変化統計および選択サンプリング対象スナップショットをGRDB/SQLiteへ保存します。
final class GRDBPIDDiscoverySnapshotRepository: PIDDiscoverySnapshotRepository, @unchecked Sendable {
    /// SQLiteの直列化された読書き境界です。
    private let databaseQueue: DatabaseQueue

    /// 指定DB Queueへ製品版および拡張Migrationを適用して生成します。
    ///
    /// 責務: 1件のSQLite接続を探索スナップショットテーブル利用可能状態へ移行してRepositoryを生成します。
    /// - Parameter databaseQueue: スナップショットを保存するDB Queue。
    /// - Throws: Migrationを完了できない場合のGRDBエラー。
    init(databaseQueue: DatabaseQueue) throws {
        self.databaseQueue = databaseQueue
        try ProjectZD8DatabaseMigrator.migrator.migrate(databaseQueue)
    }

    /// 指定アカウント・車両の保存済み探索スナップショット一覧を取得します。
    ///
    /// 責務: 前回探索時の変化統計・最新生応答バイト列・選択状態を変化回数・ユニーク数降順で復元します。
    /// - Parameters:
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - vehicleID: 対象の車両識別子。
    /// - Returns: 保存済みの探索候補一覧。
    /// - Throws: SQLite読込または不正レコード復号時のエラー。
    func candidates(
        for accountIdentifier: String,
        vehicleID: VehicleID
    ) throws -> [PIDDiscoveryCandidate] {
        guard !accountIdentifier.isEmpty else { return [] }
        let vehicleIDString = vehicleID.rawValue.uuidString.lowercased()
        return try databaseQueue.read { database in
            let records = try PIDDiscoverySnapshotRecord
                .filter(Column("accountIdentifier") == accountIdentifier)
                .filter(Column("vehicleID") == vehicleIDString)
                .order(
                    Column("changeCount").desc,
                    Column("distinctValueCount").desc,
                    Column("sampleCount").desc,
                    Column("headerKey").asc,
                    Column("responseHeaderKey").asc,
                    Column("service").asc,
                    Column("pid").asc
                )
                .fetchAll(database)
            return try decodeRecords(records)
        }
    }

    /// 指定アカウント・車両の探索スナップショットを登録または更新（upsert）します。
    ///
    /// 責務: 探索停止時またはサンプリング選択変更時に候補群を単一トランザクションで主キー単位保存します。
    /// - Parameters:
    ///   - candidates: 保存する探索候補一覧。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - vehicleID: 対象の車両識別子。
    /// - Throws: スキーマ制約または永続書込に失敗した場合のエラー。
    func saveSnapshot(
        _ candidates: [PIDDiscoveryCandidate],
        for accountIdentifier: String,
        vehicleID: VehicleID
    ) throws {
        guard !accountIdentifier.isEmpty else {
            throw DatabaseError(message: "Account identifier must not be empty")
        }
        guard !candidates.isEmpty else { return }
        try databaseQueue.write { database in
            for candidate in candidates {
                let record = PIDDiscoverySnapshotRecord(
                    candidate: candidate,
                    accountIdentifier: accountIdentifier,
                    vehicleID: vehicleID
                )
                try record.save(database)
            }
        }
    }

    /// 指定アカウント・車両の探索スナップショット全体を新しい候補一覧で原子的に置き換えます。
    ///
    /// 責務: 単一トランザクション内で当該車両の古いスナップショットを破棄し、最新候補群へ差し替えます。
    /// - Parameters:
    ///   - candidates: 新しい探索候補一覧。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - vehicleID: 対象の車両識別子。
    /// - Throws: スキーマ制約または永続書込に失敗した場合のエラー。
    func replaceSnapshot(
        _ candidates: [PIDDiscoveryCandidate],
        for accountIdentifier: String,
        vehicleID: VehicleID
    ) throws {
        guard !accountIdentifier.isEmpty else {
            throw DatabaseError(message: "Account identifier must not be empty")
        }
        let vehicleIDString = vehicleID.rawValue.uuidString.lowercased()
        try databaseQueue.write { database in
            try PIDDiscoverySnapshotRecord
                .filter(Column("accountIdentifier") == accountIdentifier)
                .filter(Column("vehicleID") == vehicleIDString)
                .deleteAll(database)
            for candidate in candidates {
                let record = PIDDiscoverySnapshotRecord(
                    candidate: candidate,
                    accountIdentifier: accountIdentifier,
                    vehicleID: vehicleID
                )
                try record.insert(database)
            }
        }
    }

    /// 指定車両に紐づく探索スナップショットをすべて削除します。
    ///
    /// 責務: 車両削除カスケード時に当該車両の探索履歴を物理消去します。
    /// - Parameters:
    ///   - vehicleID: 削除対象の車両識別子。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    /// - Throws: 永続削除に失敗した場合のエラー。
    func deleteAll(forVehicleID vehicleID: VehicleID, accountIdentifier: String) throws {
        guard !accountIdentifier.isEmpty else { return }
        let vehicleIDString = vehicleID.rawValue.uuidString.lowercased()
        _ = try databaseQueue.write { database in
            try PIDDiscoverySnapshotRecord
                .filter(Column("accountIdentifier") == accountIdentifier)
                .filter(Column("vehicleID") == vehicleIDString)
                .deleteAll(database)
        }
    }

    /// 指定アカウントに属する探索スナップショットをすべて物理消去します。
    ///
    /// 責務: アカウント削除・遠隔失効時に端末内の全探索スナップショットを消去します。
    /// - Parameter accountIdentifier: 所有するAppleアカウント識別子。
    /// - Throws: 永続削除に失敗した場合のエラー。
    func deleteAll(for accountIdentifier: String) throws {
        guard !accountIdentifier.isEmpty else { return }
        _ = try databaseQueue.write { database in
            try PIDDiscoverySnapshotRecord
                .filter(Column("accountIdentifier") == accountIdentifier)
                .deleteAll(database)
        }
    }

    /// 読み込んだスナップショットレコード配列をDomain探索候補配列へ変換します。
    ///
    /// 責務: 1件でも不正識別子・統計カウントを含む場合に全体をエラーとして報告します。
    /// - Parameter records: 変換対象のレコード配列。
    /// - Returns: 復元済みDomain探索候補配列。
    /// - Throws: 不正フィールドを含む場合の `DatabaseError`。
    private func decodeRecords(_ records: [PIDDiscoverySnapshotRecord]) throws -> [PIDDiscoveryCandidate] {
        try records.map { record in
            guard let candidate = record.makeDomainCandidate() else {
                throw DatabaseError(message: "PID discovery snapshot contains an invalid record")
            }
            return candidate
        }
    }
}
