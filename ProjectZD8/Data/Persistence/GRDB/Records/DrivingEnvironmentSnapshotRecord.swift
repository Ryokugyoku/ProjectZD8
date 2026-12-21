import Foundation
import GRDB
import ZD8Domain

/// GRDB へ保存する走行環境スナップショットの永続化表現です。
nonisolated struct DrivingEnvironmentSnapshotRecord: Codable, FetchableRecord, PersistableRecord {
    /// 走行環境スナップショット表名です。
    static let databaseTableName = "driving_environment_snapshots"

    /// 親接続セッション UUID の小文字文字列表現です。
    let sessionID: String
    /// 所有アカウント識別子です。
    let accountIdentifier: String
    /// 気象データを取得した時刻のマイクロ秒表現です。
    let fetchedAtMicroseconds: Int64
    /// 適用したサンプリング戦略の rawValue です。
    let samplingStrategy: String
    /// 総移動距離（m）です。
    let totalDistanceMeters: Double
    /// CloudKit へのリモートアップロード待ちかどうかを表します。
    let pendingRemoteUpload: Bool

    /// Domain スナップショットから GRDB 保存レコードを生成します。
    ///
    /// 責務: 集約ルートを列指向の永続化表現とアップロード保留状態へ変換します。
    /// - Parameters:
    ///   - snapshot: 永続化する環境スナップショット。
    ///   - isPendingRemoteUpload: リモートアップロード待ちにする場合は `true`。
    /// - Throws: 取得時刻をマイクロ秒列へ変換できない場合は `DrivingEnvironmentError.integrityConflict`。
    init(snapshot: DrivingEnvironmentSnapshot, isPendingRemoteUpload: Bool) throws {
        sessionID = snapshot.sessionID.rawValue.uuidString.lowercased()
        accountIdentifier = snapshot.accountIdentifier
        fetchedAtMicroseconds = try Self.microseconds(for: snapshot.fetchedAt)
        samplingStrategy = snapshot.samplingStrategy.rawValue
        totalDistanceMeters = snapshot.totalDistanceMeters
        pendingRemoteUpload = isPendingRemoteUpload
    }

    /// GRDB 列と配下サンプルから Domain の環境スナップショットを復元します。
    ///
    /// 責務: UUID・サンプリング戦略・距離および集約の不変条件を検証して Domain へ復元します。
    /// - Parameter samples: `sequence` 昇順に復元済みのサンプル一覧。
    /// - Returns: 復元した環境スナップショット。
    /// - Throws: 不正な識別子・未知の戦略・不変条件違反は `DrivingEnvironmentError.integrityConflict`。
    func makeDomainSnapshot(samples: [DrivingEnvironmentSample]) throws -> DrivingEnvironmentSnapshot {
        guard let uuid = UUID(uuidString: sessionID),
              let strategy = DrivingEnvironmentSamplingStrategy(rawValue: samplingStrategy),
              let snapshot = DrivingEnvironmentSnapshot(
                  sessionID: ConnectionSessionID(rawValue: uuid),
                  accountIdentifier: accountIdentifier,
                  fetchedAt: ConnectionSessionMicrosecondTimestamp.date(fromMicroseconds: fetchedAtMicroseconds),
                  samplingStrategy: strategy,
                  totalDistanceMeters: totalDistanceMeters,
                  samples: samples
              )
        else {
            throw DrivingEnvironmentError.integrityConflict
        }
        return snapshot
    }

    /// Date を Unix epoch 基準の整数マイクロ秒へ変換します。
    ///
    /// 責務: マイクロ秒変換の失敗を走行環境の整合性エラーへ統一して送出します。
    /// - Parameter date: 変換対象の日時。
    /// - Returns: Unix epoch からの符号付きマイクロ秒。
    /// - Throws: 範囲外または非有限日時は `DrivingEnvironmentError.integrityConflict`。
    static func microseconds(for date: Date) throws -> Int64 {
        do {
            return try ConnectionSessionMicrosecondTimestamp.microseconds(for: date)
        } catch {
            throw DrivingEnvironmentError.integrityConflict
        }
    }
}
