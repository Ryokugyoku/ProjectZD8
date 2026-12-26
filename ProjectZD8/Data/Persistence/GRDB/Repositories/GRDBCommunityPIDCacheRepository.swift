import Foundation
import GRDB
import ZD8Domain

/// 公開コミュニティPID投稿・信頼性報告のTTLキャッシュと送信アウトボックスをGRDB/SQLiteへ保存します。
final class GRDBCommunityPIDCacheRepository: PIDReliabilityCacheRepository, @unchecked Sendable {
    /// SQLiteの直列化された読書き境界です。
    private let databaseQueue: DatabaseQueue

    /// 指定DB Queueへ製品版および拡張Migrationを適用して生成します。
    ///
    /// 責務: 1件のSQLite接続をコミュニティキャッシュ・アウトボックス利用可能状態へ移行してRepositoryを生成します。
    /// - Parameter databaseQueue: キャッシュおよびアウトボックスを保存するDB Queue。
    /// - Throws: Migrationを完了できない場合のGRDBエラー。
    init(databaseQueue: DatabaseQueue) throws {
        self.databaseQueue = databaseQueue
        try ProjectZD8DatabaseMigrator.migrator.migrate(databaseQueue)
    }

    /// 有効期限内のキャッシュ済みコミュニティ投稿一覧を取得します。
    ///
    /// 責務: 型式コード単位のTTLキャッシュを参照し、期限切れ行の掃除と有効データの復元を行います。
    /// - Parameters:
    ///   - modelCode: 正規化対象または正規化済みの車両型式コード。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - referenceNow: 有効期限判定に用いる現在時刻。
    /// - Returns: 有効期限内のキャッシュ済み投稿一覧。期限切れまたは未存在時は `nil`。
    /// - Throws: SQLite読込・掃除書込・またはJSON復号に失敗した場合のエラー。
    func cachedSubmissions(
        forVehicleModelCode modelCode: String,
        accountIdentifier: String,
        referenceNow: Date
    ) throws -> [CommunityPIDSubmission]? {
        let normalizedModelCode = normalizedVehicleModelCode(modelCode)
        guard !accountIdentifier.isEmpty, !normalizedModelCode.isEmpty else { return nil }
        let records = try databaseQueue.read { database in
            try PIDReliabilityCacheRecord
                .filter(Column("accountIdentifier") == accountIdentifier)
                .filter(Column("recordKind") == CommunityPIDOutboxKind.submission.rawValue)
                .filter(Column("vehicleModelCode") == normalizedModelCode)
                .order(Column("fetchedAt").desc, Column("recordName").asc)
                .fetchAll(database)
        }
        guard !records.isEmpty else { return nil }
        let validRecords = try filterValidCacheRecords(
            records,
            accountIdentifier: accountIdentifier,
            referenceNow: referenceNow
        )
        guard !validRecords.isEmpty else { return nil }
        return try decodeSubmissions(validRecords).sorted { lhs, rhs in
            if lhs.submittedAt != rhs.submittedAt {
                return lhs.submittedAt > rhs.submittedAt
            }
            return lhs.recordName < rhs.recordName
        }
    }

    /// 取得済みコミュニティ投稿一覧をTTL付きでキャッシュ保存します。
    ///
    /// 責務: 型式別の既存投稿キャッシュ置換・期限切れ行掃除・新規キャッシュ保存を単一トランザクションで実行します。
    /// - Parameters:
    ///   - submissions: 保存する投稿一覧。
    ///   - modelCode: 正規化対象または正規化済みの車両型式コード。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - fetchedAt: 取得日時。
    ///   - expiresAt: 有効期限日時。
    /// - Throws: 必須項目不正、JSON符号化、またはSQLite書込に失敗した場合のエラー。
    func saveCachedSubmissions(
        _ submissions: [CommunityPIDSubmission],
        forVehicleModelCode modelCode: String,
        accountIdentifier: String,
        fetchedAt: Date,
        expiresAt: Date
    ) throws {
        guard !accountIdentifier.isEmpty else {
            throw DatabaseError(message: "Account identifier must not be empty")
        }
        let normalizedModelCode = normalizedVehicleModelCode(modelCode)
        guard !normalizedModelCode.isEmpty else {
            throw DatabaseError(message: "Vehicle model code must not be empty")
        }
        let records = try submissions.map { submission in
            try PIDReliabilityCacheRecord(
                submission: submission,
                accountIdentifier: accountIdentifier,
                fetchedAt: fetchedAt,
                expiresAt: expiresAt
            )
        }
        try databaseQueue.write { database in
            try PIDReliabilityCacheRecord
                .filter(Column("accountIdentifier") == accountIdentifier)
                .filter(Column("recordKind") == CommunityPIDOutboxKind.submission.rawValue)
                .filter(Column("vehicleModelCode") == normalizedModelCode)
                .deleteAll(database)
            try purgeExpiredCache(for: accountIdentifier, referenceNow: fetchedAt, in: database)
            for record in records {
                try record.save(database)
            }
        }
    }

    /// 有効期限内のキャッシュ済み信頼性報告一覧を取得します。
    ///
    /// 責務: `definitionKey` 単位のTTLキャッシュを参照し、期限切れ行の掃除と有効報告の復元を行います。
    /// - Parameters:
    ///   - definitionKey: 対象PID定義の `definitionKey`。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - referenceNow: 有効期限判定に用いる現在時刻。
    /// - Returns: 有効期限内のキャッシュ済み報告一覧。期限切れまたは未存在時は `nil`。
    /// - Throws: SQLite読込・掃除書込・またはJSON復号に失敗した場合のエラー。
    func cachedReliabilityReports(
        forDefinitionKey definitionKey: String,
        accountIdentifier: String,
        referenceNow: Date
    ) throws -> [CommunityPIDReliabilityReport]? {
        guard !accountIdentifier.isEmpty, !definitionKey.isEmpty else { return nil }
        let records = try databaseQueue.read { database in
            try PIDReliabilityCacheRecord
                .filter(Column("accountIdentifier") == accountIdentifier)
                .filter(Column("recordKind") == CommunityPIDOutboxKind.report.rawValue)
                .filter(Column("definitionKey") == definitionKey)
                .order(Column("fetchedAt").desc, Column("recordName").asc)
                .fetchAll(database)
        }
        guard !records.isEmpty else { return nil }
        let validRecords = try filterValidCacheRecords(
            records,
            accountIdentifier: accountIdentifier,
            referenceNow: referenceNow
        )
        guard !validRecords.isEmpty else { return nil }
        return try decodeReports(validRecords).sorted { lhs, rhs in
            if lhs.signal.reportedAt != rhs.signal.reportedAt {
                return lhs.signal.reportedAt > rhs.signal.reportedAt
            }
            return lhs.recordName < rhs.recordName
        }
    }

    /// 取得済み信頼性報告一覧をTTL付きでキャッシュ保存します。
    ///
    /// 責務: 定義別の既存報告キャッシュ置換・期限切れ行掃除・新規キャッシュ保存を単一トランザクションで実行します。
    /// - Parameters:
    ///   - reports: 保存する信頼性報告一覧。
    ///   - definitionKey: 対象PID定義の `definitionKey`。
    ///   - vehicleModelCode: 正規化済みの車両型式コード。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - fetchedAt: 取得日時。
    ///   - expiresAt: 有効期限日時。
    /// - Throws: 必須項目不正、JSON符号化、またはSQLite書込に失敗した場合のエラー。
    func saveCachedReliabilityReports(
        _ reports: [CommunityPIDReliabilityReport],
        forDefinitionKey definitionKey: String,
        vehicleModelCode: String,
        accountIdentifier: String,
        fetchedAt: Date,
        expiresAt: Date
    ) throws {
        guard !accountIdentifier.isEmpty else {
            throw DatabaseError(message: "Account identifier must not be empty")
        }
        guard !definitionKey.isEmpty else {
            throw DatabaseError(message: "Definition key must not be empty")
        }
        let records = try reports.map { report in
            try PIDReliabilityCacheRecord(
                report: report,
                accountIdentifier: accountIdentifier,
                fetchedAt: fetchedAt,
                expiresAt: expiresAt
            )
        }
        try databaseQueue.write { database in
            try PIDReliabilityCacheRecord
                .filter(Column("accountIdentifier") == accountIdentifier)
                .filter(Column("recordKind") == CommunityPIDOutboxKind.report.rawValue)
                .filter(Column("definitionKey") == definitionKey)
                .deleteAll(database)
            try purgeExpiredCache(for: accountIdentifier, referenceNow: fetchedAt, in: database)
            for record in records {
                try record.save(database)
            }
        }
    }

    /// 新規の投稿または報告エントリをアウトボックスへ登録します。
    ///
    /// 責務: 必須識別子および投稿時 `customPIDID` 契約を検証した上でアウトボックス行を永続化します。
    /// - Parameter entry: 登録するアウトボックスエントリ。
    /// - Throws: 制約違反またはSQLite書込に失敗した場合のエラー。
    func enqueueOutboxEntry(_ entry: CommunityPIDOutboxEntry) throws {
        guard !entry.accountIdentifier.isEmpty,
              !entry.submissionDigest.isEmpty,
              !entry.recordName.isEmpty else {
            throw DatabaseError(message: "Community PID outbox entry contains an empty identifier")
        }
        guard entry.kind != .submission || entry.customPIDID != nil else {
            throw DatabaseError(message: "Submission outbox entry requires customPIDID")
        }
        let record = CommunityPIDOutboxRecord(entry: entry)
        try databaseQueue.write { database in
            try record.insert(database)
        }
    }

    /// 送信待ち・再試行対象のアウトボックスエントリ一覧を取得します。
    ///
    /// 責務: ステータスが `.queued` または `.failed` のエントリを作成日時順で返します。
    /// - Parameter accountIdentifier: 所有するAppleアカウント識別子。
    /// - Returns: 送信対象アウトボックスエントリ一覧。
    /// - Throws: SQLite読込または不正レコード復号時のエラー。
    func pendingOutboxEntries(for accountIdentifier: String) throws -> [CommunityPIDOutboxEntry] {
        guard !accountIdentifier.isEmpty else { return [] }
        return try databaseQueue.read { database in
            let pendingStatuses = [
                CommunityPIDOutboxStatus.queued.rawValue,
                CommunityPIDOutboxStatus.failed.rawValue
            ]
            let records = try CommunityPIDOutboxRecord
                .filter(Column("accountIdentifier") == accountIdentifier)
                .filter(pendingStatuses.contains(Column("status")))
                .order(Column("createdAt").asc, Column("id").asc)
                .fetchAll(database)
            return try decodeOutboxRecords(records)
        }
    }

    /// 指定期間・種別のアウトボックスエントリ一覧を取得します。
    ///
    /// 責務: 日次クォータ確認に必要な履歴集計対象を作成日時順で返します。
    /// - Parameters:
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - kind: 絞り込む送信種別（全種別時は `nil`）。
    ///   - since: 取得下限作成日時（全期間時は `nil`）。
    /// - Returns: 条件に一致するアウトボックスエントリ一覧。
    /// - Throws: SQLite読込または不正レコード復号時のエラー。
    func outboxEntries(
        for accountIdentifier: String,
        kind: CommunityPIDOutboxKind?,
        since: Date?
    ) throws -> [CommunityPIDOutboxEntry] {
        guard !accountIdentifier.isEmpty else { return [] }
        return try databaseQueue.read { database in
            var request = CommunityPIDOutboxRecord
                .filter(Column("accountIdentifier") == accountIdentifier)
            if let kind {
                request = request.filter(Column("kind") == kind.rawValue)
            }
            if let since {
                request = request.filter(Column("createdAt") >= since)
            }
            let records = try request
                .order(Column("createdAt").asc, Column("id").asc)
                .fetchAll(database)
            return try decodeOutboxRecords(records)
        }
    }

    /// アウトボックスエントリの送信ステータス・再試行回数・エラー情報を更新します。
    ///
    /// 責務: 送信開始・成功・失敗に伴うステータス遷移と再試行回数を永続化します。
    /// - Parameters:
    ///   - id: 更新対象のエントリUUID。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - status: 新しい送信ステータス。
    ///   - retryCount: 更新後の再試行回数。
    ///   - lastError: 直近エラー文字列（成功時は `nil`）。
    ///   - updatedAt: 更新日時。
    /// - Throws: 対象不在、不正引数、またはSQLite書込に失敗した場合のエラー。
    func updateOutboxStatus(
        id: UUID,
        for accountIdentifier: String,
        status: CommunityPIDOutboxStatus,
        retryCount: Int,
        lastError: String?,
        updatedAt: Date
    ) throws {
        guard !accountIdentifier.isEmpty else {
            throw DatabaseError(message: "Account identifier must not be empty")
        }
        guard retryCount >= 0 else {
            throw DatabaseError(message: "Retry count must not be negative")
        }
        let idString = id.uuidString.lowercased()
        try databaseQueue.write { database in
            try database.execute(
                sql: """
                    UPDATE community_pid_submission_outbox
                    SET status = ?,
                        retryCount = ?,
                        lastError = ?,
                        updatedAt = CASE WHEN updatedAt < ? THEN ? ELSE updatedAt END
                    WHERE id = ? AND accountIdentifier = ?
                    """,
                arguments: [
                    status.rawValue,
                    retryCount,
                    lastError,
                    updatedAt,
                    updatedAt,
                    idString,
                    accountIdentifier
                ]
            )
            guard database.changesCount == 1 else {
                throw DatabaseError(message: "Community PID outbox entry was not found")
            }
        }
    }

    /// 未送信の待機中アウトボックスエントリを取り消します。
    ///
    /// 責務: クライアント送信前の待機段階（`.queued` / `.failed`）にあるエントリのみを安全に除去します。
    /// - Parameters:
    ///   - id: キャンセル対象のエントリUUID。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    /// - Throws: アカウント識別子空文字またはSQLite削除に失敗した場合のエラー。
    func cancelQueuedOutboxEntry(id: UUID, for accountIdentifier: String) throws {
        guard !accountIdentifier.isEmpty else {
            throw DatabaseError(message: "Account identifier must not be empty")
        }
        let idString = id.uuidString.lowercased()
        try databaseQueue.write { database in
            try database.execute(
                sql: """
                    DELETE FROM community_pid_submission_outbox
                    WHERE id = ?
                      AND accountIdentifier = ?
                      AND status IN ('queued', 'failed')
                    """,
                arguments: [idString, accountIdentifier]
            )
        }
    }

    /// 前回クラッシュ等で `.uploading` のまま残留したエントリを `.queued` へ復旧します。
    ///
    /// 責務: 起動時・同期再開時に送信中スタック行を送信待機へ戻して取りこぼしを防止します（MF-7）。
    /// - Parameters:
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - updatedAt: 復旧日時。
    /// - Throws: アカウント識別子空文字またはSQLite更新に失敗した場合のエラー。
    func recoverStuckUploadingEntries(for accountIdentifier: String, updatedAt: Date) throws {
        guard !accountIdentifier.isEmpty else {
            throw DatabaseError(message: "Account identifier must not be empty")
        }
        try databaseQueue.write { database in
            try database.execute(
                sql: """
                    UPDATE community_pid_submission_outbox
                    SET status = ?,
                        updatedAt = CASE WHEN updatedAt < ? THEN ? ELSE updatedAt END
                    WHERE accountIdentifier = ? AND status = ?
                    """,
                arguments: [
                    CommunityPIDOutboxStatus.queued.rawValue,
                    updatedAt,
                    updatedAt,
                    accountIdentifier,
                    CommunityPIDOutboxStatus.uploading.rawValue
                ]
            )
        }
    }

    /// 指定アカウントに紐づく信頼性キャッシュとアウトボックスをすべて物理消去します。
    ///
    /// 責務: アカウント削除・遠隔失効時に端末内の全キャッシュ・送信待ちデータを単一トランザクションで消去します（MF-7）。
    /// - Parameter accountIdentifier: 所有するAppleアカウント識別子。
    /// - Throws: SQLite削除に失敗した場合のエラー。
    func deleteAll(for accountIdentifier: String) throws {
        guard !accountIdentifier.isEmpty else { return }
        try databaseQueue.write { database in
            try CommunityPIDOutboxRecord
                .filter(Column("accountIdentifier") == accountIdentifier)
                .deleteAll(database)
            try PIDReliabilityCacheRecord
                .filter(Column("accountIdentifier") == accountIdentifier)
                .deleteAll(database)
        }
    }

    /// 車両型式コードを保存・検索用の正規化表記へ変換します。
    ///
    /// 責務: `PIDReliabilityCacheRecord` の格納形式と一致する正規化型式コードを返します。
    /// - Parameter modelCode: 入力された車両型式コード。
    /// - Returns: 正規化済み文字列。空の場合は空文字列。
    private func normalizedVehicleModelCode(_ modelCode: String) -> String {
        VehicleConnectionMatchingPolicy().normalizedModelCode(modelCode) ?? ""
    }

    /// 期限切れ行を掃除しつつ有効期限内のキャッシュレコードだけを抽出します。
    ///
    /// 責務: 1件でもTTL切れのキャッシュが含まれる場合に期限切れ行をDBから削除します。
    /// - Parameters:
    ///   - records: 取得したキャッシュレコード群。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - referenceNow: 有効期限判定に用いる基準時刻。
    /// - Returns: 有効期限内のキャッシュレコード群。
    /// - Throws: 期限切れ行の削除に失敗した場合のSQLiteエラー。
    private func filterValidCacheRecords(
        _ records: [PIDReliabilityCacheRecord],
        accountIdentifier: String,
        referenceNow: Date
    ) throws -> [PIDReliabilityCacheRecord] {
        let validRecords = records.filter { $0.expiresAt > referenceNow }
        if validRecords.count != records.count {
            try databaseQueue.write { database in
                try purgeExpiredCache(for: accountIdentifier, referenceNow: referenceNow, in: database)
            }
        }
        return validRecords
    }

    /// 指定アカウントで有効期限切れとなったキャッシュ行を削除します。
    ///
    /// 責務: `expiresAt <= referenceNow` の失効済みキャッシュ行を掃除して肥大化を防ぎます。
    /// - Parameters:
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - referenceNow: 判定基準時刻。
    ///   - database: 実行中のSQLite接続。
    /// - Throws: SQLite削除に失敗した場合のエラー。
    private func purgeExpiredCache(
        for accountIdentifier: String,
        referenceNow: Date,
        in database: Database
    ) throws {
        try PIDReliabilityCacheRecord
            .filter(Column("accountIdentifier") == accountIdentifier)
            .filter(Column("expiresAt") <= referenceNow)
            .deleteAll(database)
    }

    /// キャッシュレコード配列をコミュニティ投稿配列へ復号します。
    ///
    /// 責務: 1件でもJSONまたは種別契約不正がある場合にエラーを送出して破損データの黙殺を防ぎます。
    /// - Parameter records: 復号対象のキャッシュレコード群。
    /// - Returns: 復元された `CommunityPIDSubmission` 配列。
    /// - Throws: 復号失敗時の `DatabaseError`。
    private func decodeSubmissions(_ records: [PIDReliabilityCacheRecord]) throws -> [CommunityPIDSubmission] {
        try records.map { record in
            guard let submission = record.makeDomainSubmission() else {
                throw DatabaseError(message: "PID reliability cache contains an invalid submission record")
            }
            return submission
        }
    }

    /// キャッシュレコード配列を信頼性報告配列へ復号します。
    ///
    /// 責務: 1件でもJSONまたは種別契約不正がある場合にエラーを送出して破損データの黙殺を防ぎます。
    /// - Parameter records: 復号対象のキャッシュレコード群。
    /// - Returns: 復元された `CommunityPIDReliabilityReport` 配列。
    /// - Throws: 復号失敗時の `DatabaseError`。
    private func decodeReports(_ records: [PIDReliabilityCacheRecord]) throws -> [CommunityPIDReliabilityReport] {
        try records.map { record in
            guard let report = record.makeDomainReport() else {
                throw DatabaseError(message: "PID reliability cache contains an invalid report record")
            }
            return report
        }
    }

    /// アウトボックスレコード配列をDomainエントリ配列へ復号します。
    ///
    /// 責務: 1件でもUUID・列挙値・必須項目不正がある場合にエラーを送出します。
    /// - Parameter records: 復号対象のアウトボックスレコード群。
    /// - Returns: 復元された `CommunityPIDOutboxEntry` 配列。
    /// - Throws: 復号失敗時の `DatabaseError`。
    private func decodeOutboxRecords(_ records: [CommunityPIDOutboxRecord]) throws -> [CommunityPIDOutboxEntry] {
        try records.map { record in
            guard let entry = record.makeDomainEntry() else {
                throw DatabaseError(message: "Community PID outbox contains an invalid record")
            }
            return entry
        }
    }
}
