import Foundation
import GRDB
import OSLog
import ZD8Domain

/// GRDBへsession取得manifestとappend-only Raw境界を原子的に保存します。
final class GRDBConnectionSessionAcquisitionRepository:
    ConnectionSessionAcquisitionRepository,
    ConnectionSessionAcquisitionBatchRepository,
    ConnectionSessionAcquisitionTerminationRepository {
    /// SQLiteの直列化された読書き境界です。
    let databaseQueue: DatabaseQueue
    /// 匿名取得性能eventの通知先です。
    let performanceEvents: any AcquisitionPerformanceEventPort
    /// GRDB詳細を内向き診断へ保持するloggerです。
    let logger = Logger(
        subsystem: DiagnosticsLogSubsystem.identifier,
        category: "AcquisitionEvidencePersistence"
    )

    /// 指定DB Queueへ全forward-only migrationを適用して生成します。
    ///
    /// 責務: SQLite接続を取得証拠schema利用可能状態へ移行してrepositoryを生成します。
    /// - Parameters:
    ///   - databaseQueue: 取得証拠を保存するDB Queue。
    ///   - performanceEvents: Queue待機とtransaction区間を通知する匿名計測境界。
    /// - Throws: migration失敗を `ConnectionSessionAcquisitionRepositoryError.unavailable` として返します。
    init(
        databaseQueue: DatabaseQueue,
        performanceEvents: any AcquisitionPerformanceEventPort = NoOpAcquisitionPerformanceEventPort()
    ) throws {
        self.databaseQueue = databaseQueue
        self.performanceEvents = performanceEvents
        do {
            try ProjectZD8DatabaseMigrator.migrator.migrate(databaseQueue)
        } catch {
            logger.error("取得証拠migration失敗: \(String(describing: error), privacy: .private)")
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
    }

    /// 1回のGRDB writeをQueue通過点付きperformance区間として実行します。
    ///
    /// 責務: 匿名取得位置をSQLite Queue待機とtransactionを含む単一の計測済みwriteへ変換します。
    /// - Parameters:
    ///   - operation: writeが所有する取得性能操作。
    ///   - context: 個人・端末・車両識別子を含まない取得位置。
    ///   - updates: Queue内で実行する既存の原子更新。
    /// - Returns: 既存write closureが返した値。
    /// - Throws: 既存write closureまたはGRDBが返した同じエラー。
    func measuredWrite<Value>(
        operation: AcquisitionPerformanceOperation,
        context: AcquisitionPerformanceContext = AcquisitionPerformanceContext(),
        _ updates: (Database) throws -> Value
    ) throws -> Value {
        let interval = performanceEvents.begin(operation, context: context)
        do {
            let value = try databaseQueue.write { database in
                performanceEvents.queueDidEnter(interval)
                return try updates(database)
            }
            performanceEvents.end(interval, outcome: .succeeded)
            return value
        } catch {
            performanceEvents.end(interval, outcome: .failed)
            throw error
        }
    }

    /// DateをUnix epoch基準の整数microsecondへ変換します。
    ///
    /// 責務: 有限かつInt64範囲内の時刻を最近傍microsecondへcanonical化します。
    /// - Parameter date: canonical化する日時。
    /// - Returns: Unix epochからの符号付きmicrosecond。
    /// - Throws: 非有限または表現範囲外の場合は `.unavailable`。
    func canonicalMicroseconds(for date: Date) throws -> Int64 {
        let scaled = date.timeIntervalSince1970 * 1_000_000
        guard scaled.isFinite,
              scaled >= -9_223_372_036_854_775_808.0,
              scaled < 9_223_372_036_854_775_808.0 else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
        return Int64(scaled.rounded(.toNearestOrAwayFromZero))
    }

    /// UInt64値をSQLiteの非負Int64へ変換します。
    ///
    /// 責務: 単調経過時間を表現範囲検証済みSQLite整数へ変換します。
    /// - Parameter value: 変換する非負値。
    /// - Returns: 同じ値を持つInt64。
    /// - Throws: Int64範囲外の場合は `.unavailable`。
    func exactInt64(_ value: UInt64) throws -> Int64 {
        guard let converted = Int64(exactly: value) else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
        return converted
    }

    /// Domain session IDをDB keyへ変換します。
    ///
    /// 責務: UUID形式のsession IDを小文字の安定SQLite keyへ変換します。
    /// - Parameter sessionID: 変換するDomain session ID。
    /// - Returns: 小文字UUID文字列。
    func databaseKey(for sessionID: ConnectionSessionID) -> String {
        sessionID.rawValue.uuidString.lowercased()
    }
}
