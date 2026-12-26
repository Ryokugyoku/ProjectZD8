import Foundation
import GRDB
import ZD8Domain

/// `community_pid_submission_outbox` テーブルとDomainアウトボックスエントリを相互変換するレコードです。
nonisolated struct CommunityPIDOutboxRecord: Codable, FetchableRecord, PersistableRecord {
    /// 永続化先テーブル名です。
    static let databaseTableName = "community_pid_submission_outbox"

    /// アウトボックスエントリの一意識別子（小文字UUID文字列）です。
    let id: String
    /// 所有するAppleアカウント識別子です。
    let accountIdentifier: String
    /// 紐づくローカル独自PIDのUUID文字列（投稿時は非 `nil` 必須）です。
    let customPIDID: String?
    /// 投稿または信頼性報告の種別（`'submission'` / `'report'`）です。
    let kind: String
    /// 重複判定・クエリ照合用の正規化ダイジェストです。
    let submissionDigest: String
    /// CloudKit Public DB 上の予約済みレコード名です。
    let recordName: String
    /// シリアライズ済み送信ペイロードです。
    let payloadData: Data
    /// 現在の送信処理状態（`'queued'` / `'uploading'` / `'sent'` / `'failed'`）です。
    let status: String
    /// 再試行回数です。
    let retryCount: Int
    /// 直近の失敗メッセージです。
    let lastError: String?
    /// 作成日時です。
    let createdAt: Date
    /// 最終更新日時です。
    let updatedAt: Date

    /// Domainアウトボックスエントリから永続化レコードを生成します。
    ///
    /// 責務: 1件の `CommunityPIDOutboxEntry` をSQLite制約付きアウトボックス行へ写像します。
    /// - Parameter entry: 永続化するアウトボックスエントリ。
    init(entry: CommunityPIDOutboxEntry) {
        id = entry.id.uuidString.lowercased()
        accountIdentifier = entry.accountIdentifier
        customPIDID = entry.customPIDID?.uuidString.lowercased()
        kind = entry.kind.rawValue
        submissionDigest = entry.submissionDigest
        recordName = entry.recordName
        payloadData = entry.payloadData
        status = entry.status.rawValue
        retryCount = max(0, entry.retryCount)
        lastError = entry.lastError
        createdAt = entry.createdAt
        updatedAt = entry.updatedAt
    }

    /// レコードをDomainアウトボックスエントリへ変換します。
    ///
    /// 責務: UUID、種別/状態列挙値、投稿時 `customPIDID` 必須契約を検証してDomain型へ復元します。
    /// - Returns: 全識別子および列挙値が有効な場合の `CommunityPIDOutboxEntry`。不正時は `nil`。
    func makeDomainEntry() -> CommunityPIDOutboxEntry? {
        guard hasValidRequiredFields,
              let decodedID = UUID(uuidString: id),
              let decodedCustomPIDID = decodeOptionalUUID(customPIDID),
              let decodedKind = CommunityPIDOutboxKind(rawValue: kind),
              let decodedStatus = CommunityPIDOutboxStatus(rawValue: status) else {
            return nil
        }
        guard decodedKind != .submission || decodedCustomPIDID != nil else {
            return nil
        }
        return CommunityPIDOutboxEntry(
            id: decodedID,
            accountIdentifier: accountIdentifier,
            customPIDID: decodedCustomPIDID,
            kind: decodedKind,
            submissionDigest: submissionDigest,
            recordName: recordName,
            payloadData: payloadData,
            status: decodedStatus,
            retryCount: retryCount,
            lastError: lastError,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }

    /// 必須文字列項目と再試行回数の妥当性を判定します。
    ///
    /// 責務: 空文字の識別子・ダイジェスト・レコード名および負の再試行回数を弾きます。
    private var hasValidRequiredFields: Bool {
        !accountIdentifier.isEmpty
            && !submissionDigest.isEmpty
            && !recordName.isEmpty
            && retryCount >= 0
    }

    /// 任意UUID文字列を検証付きで復号します。
    ///
    /// 責務: `nil` は `.some(nil)`、有効UUID文字列は `.some(UUID)`、不正文字列は `nil` とします。
    /// - Parameter rawID: 保存された任意UUID文字列。
    /// - Returns: 復号結果。不正UUID文字列の場合は `nil`。
    private func decodeOptionalUUID(_ rawID: String?) -> UUID?? {
        guard let rawID else { return .some(nil) }
        guard let uuid = UUID(uuidString: rawID) else { return nil }
        return .some(uuid)
    }
}

/// `pid_reliability_cache` テーブルと公開投稿・信頼性報告キャッシュを相互変換するレコードです。
nonisolated struct PIDReliabilityCacheRecord: Codable, FetchableRecord, PersistableRecord {
    /// 永続化先テーブル名です。
    static let databaseTableName = "pid_reliability_cache"

    /// CloudKit Public DB 上のレコード名（主キー）です。
    let recordName: String
    /// 所有するAppleアカウント識別子です。
    let accountIdentifier: String
    /// キャッシュ種別（`'submission'` / `'report'`）です。
    let recordKind: String
    /// 検索索引用の正規化済み車両型式コードです。
    let vehicleModelCode: String
    /// 検索索引用のPID定義キーです。
    let definitionKey: String
    /// JSONエンコード済みのDomainペイロードです。
    let payloadData: Data
    /// 公開DBからの取得日時です。
    let fetchedAt: Date
    /// キャッシュTTLの有効期限日時です。
    let expiresAt: Date

    /// 公開コミュニティ投稿キャッシュから永続化レコードを生成します。
    ///
    /// 責務: 1件の `CommunityPIDSubmission` をアカウント分離されたTTLキャッシュ行へ符号化します。
    /// - Parameters:
    ///   - submission: キャッシュする公開投稿。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - fetchedAt: 取得日時。
    ///   - expiresAt: 有効期限日時。
    /// - Throws: JSON符号化に失敗した場合のエラー。
    init(
        submission: CommunityPIDSubmission,
        accountIdentifier: String,
        fetchedAt: Date,
        expiresAt: Date
    ) throws {
        recordName = submission.recordName
        self.accountIdentifier = accountIdentifier
        recordKind = CommunityPIDOutboxKind.submission.rawValue
        let rawModelCode = submission.definition.vehicleModelCode
        vehicleModelCode = VehicleConnectionMatchingPolicy().normalizedModelCode(rawModelCode)
            ?? rawModelCode
            ?? ""
        definitionKey = submission.definition.definitionKey
        payloadData = try JSONEncoder().encode(submission)
        self.fetchedAt = fetchedAt
        self.expiresAt = expiresAt
    }

    /// 公開信頼性報告キャッシュから永続化レコードを生成します。
    ///
    /// 責務: 1件の `CommunityPIDReliabilityReport` をアカウント分離されたTTLキャッシュ行へ符号化します。
    /// - Parameters:
    ///   - report: キャッシュする信頼性報告。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - fetchedAt: 取得日時。
    ///   - expiresAt: 有効期限日時。
    /// - Throws: JSON符号化に失敗した場合のエラー。
    init(
        report: CommunityPIDReliabilityReport,
        accountIdentifier: String,
        fetchedAt: Date,
        expiresAt: Date
    ) throws {
        recordName = report.recordName
        self.accountIdentifier = accountIdentifier
        recordKind = CommunityPIDOutboxKind.report.rawValue
        vehicleModelCode = VehicleConnectionMatchingPolicy().normalizedModelCode(report.vehicleModelCode)
            ?? report.vehicleModelCode
        definitionKey = report.definitionKey
        payloadData = try JSONEncoder().encode(report)
        self.fetchedAt = fetchedAt
        self.expiresAt = expiresAt
    }

    /// レコードから公開コミュニティ投稿を復元します。
    ///
    /// 責務: `recordKind == 'submission'` を検証し、JSONから `CommunityPIDSubmission` を復号します。
    /// - Returns: 復号できた公開投稿。種別不一致またはJSON不正時は `nil`。
    func makeDomainSubmission() -> CommunityPIDSubmission? {
        guard !recordName.isEmpty,
              !accountIdentifier.isEmpty,
              recordKind == CommunityPIDOutboxKind.submission.rawValue else {
            return nil
        }
        return try? JSONDecoder().decode(CommunityPIDSubmission.self, from: payloadData)
    }

    /// レコードから公開信頼性報告を復元します。
    ///
    /// 責務: `recordKind == 'report'` を検証し、JSONから `CommunityPIDReliabilityReport` を復号します。
    /// - Returns: 復号できた信頼性報告。種別不一致またはJSON不正時は `nil`。
    func makeDomainReport() -> CommunityPIDReliabilityReport? {
        guard !recordName.isEmpty,
              !accountIdentifier.isEmpty,
              recordKind == CommunityPIDOutboxKind.report.rawValue else {
            return nil
        }
        return try? JSONDecoder().decode(CommunityPIDReliabilityReport.self, from: payloadData)
    }
}
