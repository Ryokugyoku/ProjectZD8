import Foundation
import GRDB
import ZD8Domain

extension GRDBConnectionSessionRepository {
    /// 指定アカウントの接続履歴が参照している登録車両IDを重複なく返します。
    ///
    /// 責務: `connection_sessions` テーブルから対象アカウントの非NULLな `vehicleID` を一意取得し、
    /// 不正なUUID文字列があっても消去処理を止めずに有効な `VehicleID` だけを返します。
    /// - Parameter accountIdentifier: 収集対象のAppleアカウント識別子。
    /// - Returns: 重複を除いた登録車両IDの一覧。
    /// - Throws: SQLite読込に失敗した場合のGRDBエラー。
    func vehicleIDs(for accountIdentifier: String) throws -> [VehicleID] {
        try databaseQueue.read { database in
            let rawIdentifiers = try ConnectionSessionRecord
                .select(Column("vehicleID"), as: String.self)
                .distinct()
                .filter(Column("accountIdentifier") == accountIdentifier)
                .filter(Column("vehicleID") != nil)
                .fetchAll(database)
            return rawIdentifiers.compactMap { UUID(uuidString: $0).map(VehicleID.init(rawValue:)) }
        }
    }
}
