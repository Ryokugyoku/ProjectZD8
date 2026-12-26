import Foundation
import GRDB
import OSLog
import ZD8Domain

/// 同じGRDB Queueへ接続session、Rawログ、端末間転送状態を保存します。
///
/// 取得証拠は同じQueueを共有する `GRDBConnectionSessionAcquisitionRepository` が保存します。
final class GRDBConnectionSessionRepository:
    ConnectionSessionRepository,
    ObservedVINConnectionSessionRepository,
    VehicleUnknownConnectionSessionRepository,
    ConnectionSessionRawLogRepository,
    ConnectionSessionErasureRepository,
    AccountConnectionSessionErasureRepository {
    /// SQLiteの直列化された読書き境界です。
    let databaseQueue: DatabaseQueue
    /// 車両更新日時などに使用する現在時刻生成処理です。
    private let now: @Sendable () -> Date
    /// GRDB詳細を内向き診断へ保持するloggerです。
    private let logger = Logger(subsystem: DiagnosticsLogSubsystem.identifier, category: "ConnectionSessionPersistence")

    /// 指定DB Queueへ製品版Migrationを適用して生成します。
    ///
    /// 責務: 1件のSQLite接続を製品版スキーマ利用可能状態へ移行してセッションRepositoryを生成します。
    /// - Parameters:
    ///   - databaseQueue: 接続セッションを保存するDB Queue。
    ///   - now: 後付け車両紐付け等の更新日時生成処理。既定は `Date.init`。
    /// - Throws: Migration失敗を `ConnectionSessionAcquisitionRepositoryError.unavailable` として返します。
    init(databaseQueue: DatabaseQueue, now: @escaping @Sendable () -> Date = Date.init) throws {
        self.databaseQueue = databaseQueue
        self.now = now
        do {
            try ProjectZD8DatabaseMigrator.migrator.migrate(databaseQueue)
        } catch {
            logger.error("接続セッションmigration失敗: \(String(describing: error), privacy: .private)")
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
    }

    /// セッションの現在内容を安定ID単位で保存します。
    ///
    /// 責務: 1件のDomain接続セッションを既存のRaw状態および再公開待ちフラグを保ったままGRDBへ保存します。
    /// - Parameter session: 保存する接続セッション。
    /// - Throws: SQLite書込みまたは制約確認に失敗した場合のGRDBエラー。
    func save(_ session: ConnectionSession) throws {
        try databaseQueue.write { database in
            var preservingRawState = session
            var pendingPublish = false
            if let existing = try fetchSessionWithRecord(session.id, database: database) {
                preservingRawState.rawLogSummary = existing.session.rawLogSummary
                if preservingRawState.drivingKPI == nil {
                    preservingRawState.drivingKPI = existing.session.drivingKPI
                }
                if preservingRawState.acquisitionLoadSummary == nil {
                    preservingRawState.acquisitionLoadSummary = existing.session.acquisitionLoadSummary
                }
                let hasExtendedRawLogs = existing.session.rawLogSummary.localState != .removed
                    ? try GRDBConnectionSessionRawLogAppender.hasExtendedPIDRawLogs(
                        sessionID: existing.record.id,
                        database: database
                    )
                    : false
                preservingRawState.requiresExtendedPIDFormat = session.requiresExtendedPIDFormat
                    || existing.session.requiresExtendedPIDFormat
                    || hasExtendedRawLogs
                pendingPublish = existing.record.metadataPendingPublish
            }
            try ConnectionSessionRecord(
                session: preservingRawState,
                metadataPendingPublish: pendingPublish
            ).save(database)
        }
    }

    /// ユーザー操作停止の確認結果を最新行へ原子的に保存し、再公開待ちフラグを立てます。
    ///
    /// 責務: 最新レコードの終了状態と要確認条件を再検証した上で `stopReviewDecision = .userInitiated` と
    /// `metadataPendingPublish = true` を同時に設定し、先行する車両紐付け等を上書きしません。
    /// - Parameter session: 確認対象の接続セッション。
    /// - Returns: 確認結果反映後の最新接続セッション。
    /// - Throws: 対象不在、所有者不一致、状態不正は `ConnectionSessionRepositoryError.invalidState`、SQLite失敗時はGRDBエラー。
    func saveUserInitiatedStopReview(_ session: ConnectionSession) throws -> ConnectionSession {
        try databaseQueue.write { database in
            guard let existing = try fetchSessionWithRecord(session.id, database: database),
                  existing.session.accountIdentifier == session.accountIdentifier,
                  existing.session.endedAt != nil,
                  existing.session.needsStopReview else {
                throw ConnectionSessionRepositoryError.invalidState
            }
            var reviewed = existing.session
            if reviewed.rawLogSummary.localState != .removed,
               try GRDBConnectionSessionRawLogAppender.hasExtendedPIDRawLogs(
                   sessionID: existing.record.id,
                   database: database
               ) {
                reviewed.requiresExtendedPIDFormat = true
            }
            reviewed.stopReviewDecision = .userInitiated
            try ConnectionSessionRecord(
                session: reviewed,
                metadataPendingPublish: true
            ).update(database)
            return reviewed
        }
    }

    /// 終了済みセッションの走行KPIをアカウント境界付きで非破壊保存します。
    ///
    /// 責務: 所有者が一致する終了済みかつ未集計のセッション行だけを原子的 `UPDATE` で更新し、
    /// 初回アップロード中の再公開漏れを防ぐため常に `metadataPendingPublish = true` を設定します。
    /// - Parameters:
    ///   - kpi: 保存する走行KPI。
    ///   - sessionID: 更新対象の接続セッションID。
    ///   - accountIdentifier: セッションを所有するAppleアカウント識別子。
    /// - Returns: 更新が適用された最新セッション。対象不在・他アカウント・未終了・既にKPI保存済みの場合は `nil`。
    /// - Throws: SQLite書込みまたは読戻し検証に失敗した場合のエラー。
    func saveDrivingKPI(
        _ kpi: ConnectionSessionDrivingKPI,
        for sessionID: ConnectionSessionID,
        accountIdentifier: String
    ) throws -> ConnectionSession? {
        let key = sessionID.rawValue.uuidString.lowercased()
        let normalized = ConnectionSessionDrivingKPI(
            maxRPM: kpi.maxRPM,
            maxSpeedKilometersPerHour: kpi.maxSpeedKilometersPerHour,
            maxOilTemperatureCelsius: kpi.maxOilTemperatureCelsius,
            maxCoolantTemperatureCelsius: kpi.maxCoolantTemperatureCelsius,
            computedAt: kpi.computedAt
        )
        return try databaseQueue.write { database in
            let updatedCount = try ConnectionSessionRecord
                .filter(Column("id") == key)
                .filter(Column("accountIdentifier") == accountIdentifier)
                .filter(Column("endedAt") != nil)
                .filter(Column("drivingKPIComputedAt") == nil)
                .updateAll(
                    database,
                    Column("maxRPM").set(to: normalized.maxRPM),
                    Column("maxSpeedKilometersPerHour").set(to: normalized.maxSpeedKilometersPerHour),
                    Column("maxOilTemperatureCelsius").set(to: normalized.maxOilTemperatureCelsius),
                    Column("maxCoolantTemperatureCelsius").set(to: normalized.maxCoolantTemperatureCelsius),
                    Column("drivingKPIComputedAt").set(to: normalized.computedAt),
                    Column("metadataPendingPublish").set(to: true)
                )
            guard updatedCount == 1,
                  let updated = try fetchSessionWithRecord(sessionID, database: database) else {
                return nil
            }
            return try sessionWithActualLocalRawSummary(updated.session, database: database)
        }
    }

    /// 終了済みセッションの取得負荷要約をローカル専用列へ原子的に非破壊保存します。
    ///
    /// 責務: 所有者一致かつ終了済み・未集計のセッション行だけを原子的 `UPDATE` で更新し、
    /// ローカル専用指標であるため `metadataPendingPublish` は変更しません。
    /// - Parameters:
    ///   - summary: 保存する取得負荷要約。
    ///   - sessionID: 更新対象の接続セッションID。
    ///   - accountIdentifier: セッションを所有するAppleアカウント識別子。
    /// - Returns: 更新が適用された最新セッション。対象不在・他アカウント・未終了・既に負荷要約保存済みの場合は `nil`。
    /// - Throws: SQLite書込みまたは読戻し検証に失敗した場合のエラー。
    func saveAcquisitionLoadSummary(
        _ summary: ConnectionSessionAcquisitionLoadSummary,
        for sessionID: ConnectionSessionID,
        accountIdentifier: String
    ) throws -> ConnectionSession? {
        let key = sessionID.rawValue.uuidString.lowercased()
        let validElapsed = summary.validElapsedSeconds.isFinite ? max(0.0, summary.validElapsedSeconds) : 0.0
        let avgRound = summary.averageRoundDurationSeconds.flatMap { ($0.isFinite && $0 >= 0) ? $0 : nil }
        let highRate = summary.effectiveStandardHighRateHz.flatMap { ($0.isFinite && $0 >= 0) ? $0 : nil }
        return try databaseQueue.write { database in
            let updatedCount = try ConnectionSessionRecord
                .filter(Column("id") == key)
                .filter(Column("accountIdentifier") == accountIdentifier)
                .filter(Column("endedAt") != nil)
                .filter(Column("acquisitionLoadCompletedBatchCount") == nil)
                .updateAll(
                    database,
                    Column("acquisitionLoadValidElapsedSeconds").set(to: validElapsed),
                    Column("acquisitionLoadCompletedBatchCount").set(to: max(0, summary.completedBatchCount)),
                    Column("acquisitionLoadAverageRoundDurationSeconds").set(to: avgRound),
                    Column("acquisitionLoadEffectiveStandardHighRateHz").set(to: highRate),
                    Column("acquisitionLoadHasExtendedHeaderPID").set(to: summary.hasExtendedHeaderPID),
                    Column("acquisitionLoadActivePIDCount").set(to: max(0, summary.activePIDCount)),
                    Column("acquisitionLoadHighFrequencyPIDCount").set(to: max(0, summary.highFrequencyPIDCount)),
                    Column("acquisitionLoadIsRateDegradedOrHighLoad").set(to: summary.isRateDegradedOrHighLoad),
                    Column("acquisitionLoadIsEstimatedFromRawLogs").set(to: summary.isEstimatedFromRawLogs)
                )
            guard updatedCount == 1,
                  let updated = try fetchSessionWithRecord(sessionID, database: database) else {
                return nil
            }
            return try sessionWithActualLocalRawSummary(updated.session, database: database)
        }
    }

    /// 指定アカウントの接続セッションを新しい順で復元します。
    ///
    /// 責務: 1件のアカウント識別子に一致するGRDBレコードをDomain履歴へ復元します。
    /// - Parameter accountIdentifier: 取得対象のAppleアカウント識別子。
    /// - Returns: 開始日時が新しい順の接続セッション一覧。
    /// - Throws: SQLite読込または不正な保存値の場合のエラー。
    func sessions(for accountIdentifier: String) throws -> [ConnectionSession] {
        try databaseQueue.read { database in
            let records = try ConnectionSessionRecord
                .filter(Column("accountIdentifier") == accountIdentifier)
                .order(Column("startedAt").desc)
                .fetchAll(database)
            let sessions = try records.map { record in
                guard let session = record.makeDomainSession() else {
                    throw DatabaseError(message: "Connection session contains an invalid identifier or end reason")
                }
                return session
            }
            return try sessionsWithActualLocalRawSummaries(sessions, database: database)
        }
    }

    /// 指定アカウントで車両未設定かつ観測VINを持つセッションを新しい順で復元します。
    ///
    /// 責務: 1件のアカウントに属する未紐付けの観測VIN付きGRDBレコードをDomainセッションへ復元します。
    /// - Parameter accountIdentifier: 取得対象のAppleアカウント識別子。
    /// - Returns: 開始日時が新しい順の未紐付け観測VIN付きセッション一覧。
    /// - Throws: SQLite読込失敗、または保存値が不正な場合の `ConnectionSessionRepositoryError.integrityConflict`。
    func unassignedSessionsWithObservedVIN(for accountIdentifier: String) throws -> [ConnectionSession] {
        try databaseQueue.read { database in
            let records = try ConnectionSessionRecord
                .filter(Column("accountIdentifier") == accountIdentifier)
                .filter(Column("vehicleID") == nil)
                .filter(Column("observedVIN") != nil)
                .order(Column("startedAt").desc, Column("id"))
                .fetchAll(database)
            let sessions = try records.map { record in
                guard let session = record.makeDomainSession(),
                      session.vehicle == nil,
                      session.observedVIN != nil else {
                    throw ConnectionSessionRepositoryError.integrityConflict
                }
                return session
            }
            return try sessionsWithActualLocalRawSummaries(sessions, database: database)
        }
    }

    /// 指定VINを観測した未紐付けセッションへ登録車両を設定します。
    ///
    /// 責務: 1件のアカウントで車両未設定かつ観測VINがNOCASE照合で一致する行を更新し、再公開待ちフラグを立てます。
    /// - Parameters:
    ///   - vehicle: セッションへ設定する登録車両の表示情報。
    ///   - observedVIN: 照合する観測VIN。前後の空白は照合前に除きます。
    ///   - accountIdentifier: 更新対象のAppleアカウント識別子。
    /// - Returns: 車両を設定したセッション件数。
    /// - Throws: VINが空白だけの場合は `ConnectionSessionRepositoryError.invalidState`、SQLite更新失敗時はGRDBエラー。
    func assignVehicle(
        _ vehicle: ConnectionSessionVehicle,
        toUnassignedSessionsWithObservedVIN observedVIN: String,
        for accountIdentifier: String
    ) throws -> Int {
        guard let normalizedVIN = ConnectionSession.normalizedObservedVIN(observedVIN) else {
            throw ConnectionSessionRepositoryError.invalidState
        }
        let updatedAt = now()
        return try databaseQueue.write { database in
            try ConnectionSessionRecord
                .filter(Column("accountIdentifier") == accountIdentifier)
                .filter(Column("vehicleID") == nil)
                .filter(Column("observedVIN") == normalizedVIN)
                .updateAll(database, vehicleAssignmentColumns(vehicle: vehicle, updatedAt: updatedAt))
        }
    }

    /// 指定アカウントの車両不明ログ(終了済み・車両未設定・観測VINなし)を新しい順で復元します。
    ///
    /// 責務: 1件のアカウントに属する終了済みで車両も観測VINも持たないGRDBレコードをDomainセッションへ復元します。
    /// - Parameter accountIdentifier: 取得対象のAppleアカウント識別子。
    /// - Returns: 開始日時が新しい順の車両不明ログ。
    /// - Throws: SQLite読込失敗、または保存値が不正な場合の `ConnectionSessionRepositoryError.integrityConflict`。
    func vehicleUnknownSessions(for accountIdentifier: String) throws -> [ConnectionSession] {
        try databaseQueue.read { database in
            let records = try Self.vehicleUnknownRecords(accountIdentifier: accountIdentifier)
                .order(Column("startedAt").desc, Column("id"))
                .fetchAll(database)
            let sessions = try records.map { record in
                guard let session = record.makeDomainSession(),
                      session.vehicle == nil,
                      session.observedVIN == nil,
                      session.endedAt != nil else {
                    throw ConnectionSessionRepositoryError.integrityConflict
                }
                return session
            }
            return try sessionsWithActualLocalRawSummaries(sessions, database: database)
        }
    }

    /// 指定した車両不明ログへ登録車両を設定します。
    ///
    /// 責務: 指定IDのうち条件を満たす行を1回のUPDATEで更新し、更新日時と再公開待ちフラグを設定します。
    /// - Parameters:
    ///   - vehicle: セッションへ設定する登録車両の表示情報。
    ///   - sessionIDs: 紐付けるセッションのID。空なら何も更新しません。
    ///   - accountIdentifier: 更新対象のAppleアカウント識別子。
    /// - Returns: 車両を設定したセッション件数。
    /// - Throws: SQLite更新失敗時はGRDBエラー。
    func assignVehicle(
        _ vehicle: ConnectionSessionVehicle,
        toVehicleUnknownSessions sessionIDs: [ConnectionSessionID],
        for accountIdentifier: String
    ) throws -> Int {
        let identifiers = sessionIDs.map { $0.rawValue.uuidString.lowercased() }
        guard !identifiers.isEmpty else { return 0 }
        let updatedAt = now()
        return try databaseQueue.write { database in
            try Self.vehicleUnknownRecords(accountIdentifier: accountIdentifier)
                .filter(identifiers.contains(Column("id")))
                .updateAll(database, vehicleAssignmentColumns(vehicle: vehicle, updatedAt: updatedAt))
        }
    }

    /// 指定アカウントが所有するセッションと子Rawログを物理削除します。
    ///
    /// 責務: 1件の所有者確認済みセッションを外部キーCascade付きで原子的に物理削除します。
    /// - Parameters:
    ///   - sessionID: 削除対象の接続セッションID。
    ///   - accountIdentifier: 削除対象を所有するAppleアカウント識別子。
    /// - Throws: 所有関係不一致、セッション不在、またはSQLite削除失敗。
    func deleteSession(
        _ sessionID: ConnectionSessionID,
        for accountIdentifier: String
    ) throws {
        try databaseQueue.write { database in
            let deletedCount = try ConnectionSessionRecord
                .filter(Column("id") == sessionID.rawValue.uuidString.lowercased())
                .filter(Column("accountIdentifier") == accountIdentifier)
                .deleteAll(database)
            guard deletedCount == 1 else {
                throw ConnectionSessionRepositoryError.invalidState
            }
        }
    }

    /// 指定アカウントの接続履歴と子Rawログを削除します。
    ///
    /// 責務: 1件のアカウント識別子に属する全セッションを外部キーCascade付きで原子的に削除します。
    /// - Parameter accountIdentifier: 削除対象のAppleアカウント識別子。
    /// - Throws: SQLite削除を完了できない場合のGRDBエラー。
    func deleteSessions(for accountIdentifier: String) throws {
        _ = try databaseQueue.write { database in
            try ConnectionSessionRecord
                .filter(Column("accountIdentifier") == accountIdentifier)
                .deleteAll(database)
        }
    }

    /// 指定セッションを読み込み、変更処理を同一SQLite書込み内で保存します。
    ///
    /// 責務: 1件のセッション状態更新を再公開待ちフラグを維持した原子的境界へ変換します。
    /// - Parameters:
    ///   - sessionID: 更新する接続セッションID。
    ///   - transform: 読み込んだDomainセッションへ適用する変更。
    /// - Throws: セッション不在、変更拒否、またはSQLite更新失敗。
    func updateSession(
        _ sessionID: ConnectionSessionID,
        transform: (inout ConnectionSession) throws -> Void
    ) throws {
        try databaseQueue.write { database in
            guard let existing = try fetchSessionWithRecord(sessionID, database: database) else {
                throw ConnectionSessionRepositoryError.invalidState
            }
            var session = existing.session
            try transform(&session)
            try ConnectionSessionRecord(
                session: session,
                metadataPendingPublish: existing.record.metadataPendingPublish
            ).update(database)
        }
    }

    /// SQLiteから1件の接続セッションとその永続レコードを復元します。
    ///
    /// 責務: セッションIDからDomainモデルと `metadataPendingPublish` 等を含むレコードを同時に取得します。
    /// - Parameters:
    ///   - sessionID: 取得する接続セッションID。
    ///   - database: 現在のSQLiteアクセス境界。
    /// - Returns: 保存済みの場合のDomain接続セッションとGRDBレコードの組。
    /// - Throws: SQLite読込または保存値検証に失敗した場合のエラー。
    func fetchSessionWithRecord(
        _ sessionID: ConnectionSessionID,
        database: Database
    ) throws -> (session: ConnectionSession, record: ConnectionSessionRecord)? {
        let key = sessionID.rawValue.uuidString.lowercased()
        guard let record = try ConnectionSessionRecord.fetchOne(database, key: key) else { return nil }
        guard let session = record.makeDomainSession() else {
            throw ConnectionSessionRepositoryError.integrityConflict
        }
        return (session, record)
    }

    /// 車両不明ログの条件で絞り込んだ照会を返します。
    ///
    /// 責務: アカウント一致・終了済み・車両未設定・観測VINなしの4条件を照会と更新で共有します。
    /// - Parameter accountIdentifier: 対象のAppleアカウント識別子。
    /// - Returns: 絞り込み済みの照会。
    private static func vehicleUnknownRecords(accountIdentifier: String) -> QueryInterfaceRequest<ConnectionSessionRecord> {
        ConnectionSessionRecord
            .filter(Column("accountIdentifier") == accountIdentifier)
            .filter(Column("endedAt") != nil)
            .filter(Column("vehicleID") == nil)
            .filter(Column("observedVIN") == nil)
    }

    /// 後付け車両紐付けのSQLite更新列セットを返します。
    ///
    /// 責務: 車両スナップショット、更新日時、再公開待ちフラグの一括更新定義を共有します。
    /// - Parameters:
    ///   - vehicle: 設定する登録車両の表示情報。
    ///   - updatedAt: 設定する更新日時。
    /// - Returns: GRDB `updateAll` へ渡す列代入配列。
    private func vehicleAssignmentColumns(
        vehicle: ConnectionSessionVehicle,
        updatedAt: Date
    ) -> [ColumnAssignment] {
        [
            Column("vehicleID").set(to: vehicle.id.rawValue.uuidString.lowercased()),
            Column("vehicleName").set(to: vehicle.name),
            Column("vehicleDisplayIdentifier").set(to: vehicle.displayIdentifier),
            Column("vehicleUpdatedAt").set(to: updatedAt),
            Column("metadataPendingPublish").set(to: true)
        ]
    }

    /// ローカルRawを保持するセッションの表示集計を子テーブル実レコードから復元します。
    ///
    /// 責務: 1件のセッション概要を現在のRaw子行件数とPayload合計へ補正します。
    /// - Parameters:
    ///   - session: 補正対象の接続セッション。
    ///   - database: 現在のSQLiteアクセス境界。
    /// - Returns: ローカルRawがある場合に実レコード集計を反映したセッション。
    /// - Throws: SQLite集計読込に失敗した場合のエラー。
    private func sessionWithActualLocalRawSummary(
        _ session: ConnectionSession,
        database: Database
    ) throws -> ConnectionSession {
        guard session.rawLogSummary.localState != .removed else { return session }
        let key = session.id.rawValue.uuidString.lowercased()
        let row = try Row.fetchOne(
            database,
            sql: """
                SELECT COUNT(*) AS recordCount,
                       COALESCE(SUM(length(payload)), 0) AS byteCount,
                       COALESCE(MAX(CASE WHEN pid > 255 OR header IS NOT NULL OR service = 34 THEN 1 ELSE 0 END), 0) AS hasExtendedPID
                FROM connection_session_raw_logs WHERE sessionID = ?
                """,
            arguments: [key]
        )
        var corrected = session
        corrected.rawLogSummary.recordCount = row?["recordCount"] ?? 0
        corrected.rawLogSummary.byteCount = row?["byteCount"] ?? 0
        if corrected.rawLogSummary.recordCount > 0 {
            corrected.rawLogSummary.localState = .available
        }
        let hasExtendedPID: Int64 = row?["hasExtendedPID"] ?? 0
        if hasExtendedPID != 0 {
            corrected.requiresExtendedPIDFormat = true
        }
        return corrected
    }
}
