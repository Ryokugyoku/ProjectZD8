import Foundation

/// 投稿・報告アウトボックスに積む送信種別です。
nonisolated public enum CommunityPIDOutboxKind: String, Equatable, Hashable, Codable, Sendable, CaseIterable {
    /// コミュニティPID候補の公開投稿（`csub-<UUID>`）です。
    case submission
    /// 既存・公開候補PIDに対する実測信頼性報告（`prep-<UUID>`）です。
    case report
}

/// アウトボックス項目の送信処理状態です。
nonisolated public enum CommunityPIDOutboxStatus: String, Equatable, Hashable, Codable, Sendable, CaseIterable {
    /// 送信待機中です。
    case queued
    /// CloudKit Public DB へ送信実行中です。
    case uploading
    /// 送信成功（冪等確認含む）が完了しました。
    case sent
    /// 通信または制約失敗により再試行待機・失敗状態です。
    case failed
}

/// オフライン送信待ちを保証する投稿・報告アウトボックスの1エントリです。
nonisolated public struct CommunityPIDOutboxEntry: Identifiable, Equatable, Codable, Sendable {
    /// アウトボックスエントリの一意識別子です。
    public let id: UUID
    /// 所有するAppleアカウント識別子です。
    public let accountIdentifier: String
    /// 紐づくローカル独自PIDのUUIDです（`kind == .submission` 時は非 `nil` 必須）。
    public let customPIDID: UUID?
    /// 投稿または信頼性報告の種別です。
    public let kind: CommunityPIDOutboxKind
    /// 重複判定・クエリ照合用の正規化ダイジェストです。
    public let submissionDigest: String
    /// 送信時に使用する不透明レコード名（`csub-<UUID>` / `prep-<UUID>`）です。
    public let recordName: String
    /// エンコード済み送信ペイロードです。
    public let payloadData: Data
    /// 現在の送信状態です。
    public let status: CommunityPIDOutboxStatus
    /// これまでの再試行回数です。
    public let retryCount: Int
    /// 直近の失敗メッセージまたはエラーコードです。
    public let lastError: String?
    /// 作成日時です。
    public let createdAt: Date
    /// 最終更新日時です。
    public let updatedAt: Date

    /// アウトボックスエントリを生成します。
    ///
    /// 責務: 送信前に生成したレコード名・ペイロード・再試行状態を不変値として保持します。
    /// - Parameters:
    ///   - id: エントリUUID。
    ///   - accountIdentifier: 所有アカウント識別子。
    ///   - customPIDID: 紐づくローカル独自PID ID（投稿時は必須）。
    ///   - kind: 送信種別。
    ///   - submissionDigest: 正規化ダイジェスト。
    ///   - recordName: 予約済みCloudKitレコード名。
    ///   - payloadData: シリアライズ済み送信ペイロード。
    ///   - status: 送信状態。
    ///   - retryCount: 再試行回数。
    ///   - lastError: 直近のエラー内容。
    ///   - createdAt: 作成日時。
    ///   - updatedAt: 更新日時。
    public init(
        id: UUID = UUID(),
        accountIdentifier: String,
        customPIDID: UUID? = nil,
        kind: CommunityPIDOutboxKind,
        submissionDigest: String,
        recordName: String,
        payloadData: Data,
        status: CommunityPIDOutboxStatus = .queued,
        retryCount: Int = 0,
        lastError: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.accountIdentifier = accountIdentifier
        self.customPIDID = customPIDID
        self.kind = kind
        self.submissionDigest = submissionDigest
        self.recordName = recordName
        self.payloadData = payloadData
        self.status = status
        self.retryCount = max(0, retryCount)
        self.lastError = lastError
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// 取得済みコミュニティ投稿・信頼性報告のオフラインTTLキャッシュおよび送信アウトボックスを管理する契約です。
@MainActor
public protocol PIDReliabilityCacheRepository: Sendable {
    /// 有効期限内のキャッシュ済みコミュニティ投稿一覧を取得します。
    ///
    /// 責務: 型式コード単位のTTLキャッシュを参照し、期限切れまたは未保存時は `nil` を返します。
    /// - Parameters:
    ///   - modelCode: 正規化済みの車両型式コード。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - referenceNow: 有効期限判定に用いる現在時刻。
    /// - Returns: 有効期限内のキャッシュ済み投稿一覧。期限切れ・未存在時は `nil`。
    /// - Throws: 永続読込に失敗した場合のエラー。
    func cachedSubmissions(
        forVehicleModelCode modelCode: String,
        accountIdentifier: String,
        referenceNow: Date
    ) throws -> [CommunityPIDSubmission]?

    /// 取得済みコミュニティ投稿一覧をTTL付きでキャッシュ保存します。
    ///
    /// 責務: アカウントスコープで型式別の公開投稿キャッシュを最新状態へ更新します。
    /// - Parameters:
    ///   - submissions: 保存する投稿一覧。
    ///   - modelCode: 正規化済みの車両型式コード。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - fetchedAt: 取得日時。
    ///   - expiresAt: 有効期限日時。
    /// - Throws: 永続書込に失敗した場合のエラー。
    func saveCachedSubmissions(
        _ submissions: [CommunityPIDSubmission],
        forVehicleModelCode modelCode: String,
        accountIdentifier: String,
        fetchedAt: Date,
        expiresAt: Date
    ) throws

    /// 有効期限内のキャッシュ済み信頼性報告一覧を取得します。
    ///
    /// 責務: `definitionKey` 単位のTTLキャッシュを参照し、期限切れまたは未保存時は `nil` を返します。
    /// - Parameters:
    ///   - definitionKey: 対象PID定義の `definitionKey`。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - referenceNow: 有効期限判定に用いる現在時刻。
    /// - Returns: 有効期限内のキャッシュ済み報告一覧。期限切れ・未存在時は `nil`。
    /// - Throws: 永続読込に失敗した場合のエラー。
    func cachedReliabilityReports(
        forDefinitionKey definitionKey: String,
        accountIdentifier: String,
        referenceNow: Date
    ) throws -> [CommunityPIDReliabilityReport]?

    /// 取得済み信頼性報告一覧をTTL付きでキャッシュ保存します。
    ///
    /// 責務: アカウントスコープで定義別の信頼性報告キャッシュを最新状態へ更新します。
    /// - Parameters:
    ///   - reports: 保存する信頼性報告一覧。
    ///   - definitionKey: 対象PID定義の `definitionKey`。
    ///   - vehicleModelCode: 正規化済みの車両型式コード。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - fetchedAt: 取得日時。
    ///   - expiresAt: 有効期限日時。
    /// - Throws: 永続書込に失敗した場合のエラー。
    func saveCachedReliabilityReports(
        _ reports: [CommunityPIDReliabilityReport],
        forDefinitionKey definitionKey: String,
        vehicleModelCode: String,
        accountIdentifier: String,
        fetchedAt: Date,
        expiresAt: Date
    ) throws

    /// 新規の投稿または報告エントリをアウトボックスへ登録します。
    ///
    /// 責務: オフライン送信・再試行に備えて不透明レコード名付きエントリを永続化します。
    /// - Parameter entry: 登録するアウトボックスエントリ。
    /// - Throws: スキーマ制約または永続書込に失敗した場合のエラー。
    func enqueueOutboxEntry(_ entry: CommunityPIDOutboxEntry) throws

    /// 送信待ち・再試行対象のアウトボックスエントリ一覧を取得します。
    ///
    /// 責務: ステータスが `.queued` または `.failed` のエントリを作成日時順で返します。
    /// - Parameter accountIdentifier: 所有するAppleアカウント識別子。
    /// - Returns: 送信対象アウトボックスエントリ一覧。
    /// - Throws: 永続読込に失敗した場合のエラー。
    func pendingOutboxEntries(for accountIdentifier: String) throws -> [CommunityPIDOutboxEntry]

    /// 指定期間・種別のアウトボックスエントリ一覧を取得します。
    ///
    /// 責務: 日次クォータ確認（投稿上限・報告上限）に必要な履歴集計対象を返します。
    /// - Parameters:
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - kind: 絞り込む送信種別（全種別時は `nil`）。
    ///   - since: 取得下限作成日時（全期間時は `nil`）。
    /// - Returns: 条件に一致するアウトボックスエントリ一覧。
    /// - Throws: 永続読込に失敗した場合のエラー。
    func outboxEntries(
        for accountIdentifier: String,
        kind: CommunityPIDOutboxKind?,
        since: Date?
    ) throws -> [CommunityPIDOutboxEntry]

    /// アウトボックスエントリの送信ステータス・再試行回数・エラー情報を更新します。
    ///
    /// 責務: 送信開始（`.uploading`）・成功（`.sent`）・失敗（`.failed`）遷移を永続化します。
    /// - Parameters:
    ///   - id: 更新対象のエントリUUID。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - status: 新しい送信ステータス。
    ///   - retryCount: 更新後の再試行回数。
    ///   - lastError: 直近エラー文字列（成功時は `nil`）。
    ///   - updatedAt: 更新日時。
    /// - Throws: 永続書込に失敗した場合のエラー。
    func updateOutboxStatus(
        id: UUID,
        for accountIdentifier: String,
        status: CommunityPIDOutboxStatus,
        retryCount: Int,
        lastError: String?,
        updatedAt: Date
    ) throws

    /// 未送信の待機中アウトボックスエントリを取り消します。
    ///
    /// 責務: クライアント送信前のアウトボックス待機段階にあるエントリを安全に除去します。
    /// - Parameters:
    ///   - id: キャンセル対象のエントリUUID。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    /// - Throws: 永続削除に失敗した場合のエラー。
    func cancelQueuedOutboxEntry(id: UUID, for accountIdentifier: String) throws

    /// 前回クラッシュ等で `.uploading` のまま残留したエントリを `.queued` へ復旧します。
    ///
    /// 責務: 起動時・同期再開時のスタック復旧により送信取りこぼしを防止します（MF-7）。
    /// - Parameters:
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - updatedAt: 復旧日時。
    /// - Throws: 永続更新に失敗した場合のエラー。
    func recoverStuckUploadingEntries(for accountIdentifier: String, updatedAt: Date) throws

    /// 指定アカウントに紐づく信頼性キャッシュとアウトボックスをすべて物理消去します。
    ///
    /// 責務: アカウント削除・遠隔失効時に端末内の全キャッシュ・送信待ちデータを消去します（MF-7）。
    /// - Parameter accountIdentifier: 所有するAppleアカウント識別子。
    /// - Throws: 永続削除に失敗した場合のエラー。
    func deleteAll(for accountIdentifier: String) throws
}
