import Foundation
import ZD8Domain

/// 信頼性キャッシュ・送信アウトボックスDBの準備失敗を読取・更新時まで保持します。
struct UnavailableCommunityPIDCacheRepository: PIDReliabilityCacheRepository {
    /// 信頼性キャッシュ・送信アウトボックスDBを利用できないことを表す内部エラーです。
    private struct UnavailableError: Error {}

    /// 利用不能な信頼性キャッシュリポジトリを生成します。
    ///
    /// 責務: 起動時のDB準備失敗を表すリポジトリ境界を生成します。
    init() {}

    /// 信頼性キャッシュDBを利用できないため失敗します。
    ///
    /// 責務: キャッシュ済み投稿一覧読込の利用不能を永続読込エラーとして通知します。
    /// - Parameters:
    ///   - modelCode: 照会できない車両型式コード。
    ///   - accountIdentifier: 照会できないアカウント識別子。
    ///   - referenceNow: 有効期限判定基準時刻。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に信頼性キャッシュDB利用不能エラー。
    func cachedSubmissions(
        forVehicleModelCode modelCode: String,
        accountIdentifier: String,
        referenceNow: Date
    ) throws -> [CommunityPIDSubmission]? {
        throw UnavailableError()
    }

    /// 信頼性キャッシュDBを利用できないため失敗します。
    ///
    /// 責務: キャッシュ済み投稿保存の利用不能を永続書込エラーとして通知します。
    /// - Parameters:
    ///   - submissions: 保存できない投稿一覧。
    ///   - modelCode: 保存できない車両型式コード。
    ///   - accountIdentifier: 所有アカウント識別子。
    ///   - fetchedAt: 取得日時。
    ///   - expiresAt: 有効期限日時。
    /// - Throws: 常に信頼性キャッシュDB利用不能エラー。
    func saveCachedSubmissions(
        _ submissions: [CommunityPIDSubmission],
        forVehicleModelCode modelCode: String,
        accountIdentifier: String,
        fetchedAt: Date,
        expiresAt: Date
    ) throws {
        throw UnavailableError()
    }

    /// 信頼性キャッシュDBを利用できないため失敗します。
    ///
    /// 責務: キャッシュ済み信頼性報告一覧読込の利用不能を永続読込エラーとして通知します。
    /// - Parameters:
    ///   - definitionKey: 照会できないPID定義キー。
    ///   - accountIdentifier: 照会できないアカウント識別子。
    ///   - referenceNow: 有効期限判定基準時刻。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に信頼性キャッシュDB利用不能エラー。
    func cachedReliabilityReports(
        forDefinitionKey definitionKey: String,
        accountIdentifier: String,
        referenceNow: Date
    ) throws -> [CommunityPIDReliabilityReport]? {
        throw UnavailableError()
    }

    /// 信頼性キャッシュDBを利用できないため失敗します。
    ///
    /// 責務: キャッシュ済み信頼性報告保存の利用不能を永続書込エラーとして通知します。
    /// - Parameters:
    ///   - reports: 保存できない信頼性報告一覧。
    ///   - definitionKey: 対象PID定義キー。
    ///   - vehicleModelCode: 対象車両型式コード。
    ///   - accountIdentifier: 所有アカウント識別子。
    ///   - fetchedAt: 取得日時。
    ///   - expiresAt: 有効期限日時。
    /// - Throws: 常に信頼性キャッシュDB利用不能エラー。
    func saveCachedReliabilityReports(
        _ reports: [CommunityPIDReliabilityReport],
        forDefinitionKey definitionKey: String,
        vehicleModelCode: String,
        accountIdentifier: String,
        fetchedAt: Date,
        expiresAt: Date
    ) throws {
        throw UnavailableError()
    }

    /// 送信アウトボックスDBを利用できないため失敗します。
    ///
    /// 責務: アウトボックス登録の利用不能を永続書込エラーとして通知します。
    /// - Parameter entry: 登録できないアウトボックスエントリ。
    /// - Throws: 常に信頼性キャッシュDB利用不能エラー。
    func enqueueOutboxEntry(_ entry: CommunityPIDOutboxEntry) throws {
        throw UnavailableError()
    }

    /// 送信アウトボックスDBを利用できないため失敗します。
    ///
    /// 責務: 送信待ちアウトボックス取得の利用不能を永続読込エラーとして通知します。
    /// - Parameter accountIdentifier: 照会できないアカウント識別子。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に信頼性キャッシュDB利用不能エラー。
    func pendingOutboxEntries(for accountIdentifier: String) throws -> [CommunityPIDOutboxEntry] {
        throw UnavailableError()
    }

    /// 送信アウトボックスDBを利用できないため失敗します。
    ///
    /// 責務: 期間・種別別アウトボックス取得の利用不能を永続読込エラーとして通知します。
    /// - Parameters:
    ///   - accountIdentifier: 照会できないアカウント識別子。
    ///   - kind: 絞り込み送信種別。
    ///   - since: 取得下限日時。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に信頼性キャッシュDB利用不能エラー。
    func outboxEntries(
        for accountIdentifier: String,
        kind: CommunityPIDOutboxKind?,
        since: Date?
    ) throws -> [CommunityPIDOutboxEntry] {
        throw UnavailableError()
    }

    /// 送信アウトボックスDBを利用できないため失敗します。
    ///
    /// 責務: アウトボックス状態更新の利用不能を永続書込エラーとして通知します。
    /// - Parameters:
    ///   - id: 更新できないエントリUUID。
    ///   - accountIdentifier: 所有アカウント識別子。
    ///   - status: 更新予定ステータス。
    ///   - retryCount: 更新予定再試行回数。
    ///   - lastError: 直近エラー文字列。
    ///   - updatedAt: 更新日時。
    /// - Throws: 常に信頼性キャッシュDB利用不能エラー。
    func updateOutboxStatus(
        id: UUID,
        for accountIdentifier: String,
        status: CommunityPIDOutboxStatus,
        retryCount: Int,
        lastError: String?,
        updatedAt: Date
    ) throws {
        throw UnavailableError()
    }

    /// 送信アウトボックスDBを利用できないため失敗します。
    ///
    /// 責務: 待機中アウトボックス取消の利用不能を永続削除エラーとして通知します。
    /// - Parameters:
    ///   - id: キャンセルできないエントリUUID。
    ///   - accountIdentifier: 所有アカウント識別子。
    /// - Throws: 常に信頼性キャッシュDB利用不能エラー。
    func cancelQueuedOutboxEntry(id: UUID, for accountIdentifier: String) throws {
        throw UnavailableError()
    }

    /// 送信アウトボックスDBを利用できないため失敗します。
    ///
    /// 責務: 送信中スタック復旧の利用不能を永続更新エラーとして通知します。
    /// - Parameters:
    ///   - accountIdentifier: 所有アカウント識別子。
    ///   - updatedAt: 復旧日時。
    /// - Throws: 常に信頼性キャッシュDB利用不能エラー。
    func recoverStuckUploadingEntries(for accountIdentifier: String, updatedAt: Date) throws {
        throw UnavailableError()
    }

    /// 信頼性キャッシュ・送信アウトボックスDBを利用できないため失敗します。
    ///
    /// 責務: アカウント別全消去の利用不能を永続削除エラーとして通知します。
    /// - Parameter accountIdentifier: 消去できないアカウント識別子。
    /// - Throws: 常に信頼性キャッシュDB利用不能エラー。
    func deleteAll(for accountIdentifier: String) throws {
        throw UnavailableError()
    }
}
