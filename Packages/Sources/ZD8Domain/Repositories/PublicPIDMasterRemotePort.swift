import Foundation

/// CloudKit Public DB 共通PIDマスタ取得時の通信・制限エラーです。
nonisolated public enum PublicPIDMasterRemoteError: Error, Equatable, Sendable {
    /// レート制限または一時利用不可（`CKRetryAfter` 秒数付き）により再試行を控える必要があります。
    case rateLimited(retryAfterSeconds: TimeInterval?, errorCode: String)
    /// ページング上限超過により取得を中断しました。
    case paginationLimitExceeded
}

/// CloudKit Public DB から取得・検証した共通PIDマスタ差分バッチ結果です。
nonisolated public struct PublicPIDMasterFetchResult: Equatable, Sendable {
    /// `PIDDefinitionValidationPolicy` を通過した有効なPID定義一覧です。
    public let validDefinitions: [OBDPIDDefinition]
    /// 破棄された不正レコードの中で最小の `revision` です。全件正常時は `nil` です。
    public let lowestRejectedRevision: Int?
    /// 破棄された不正レコードの件数です。
    public let rejectedCount: Int

    /// 取得・検証結果を不変値として生成します。
    ///
    /// 責務: 正常定義配列と不正レコード境界情報（連続正常 `revision` 計算用）を保持します。
    /// - Parameters:
    ///   - validDefinitions: 検証を通過したPID定義一覧。
    ///   - lowestRejectedRevision: 不正レコードの最小 `revision`（`revision` 不明時を含む）。
    ///   - rejectedCount: 破棄した不正レコード件数。
    public init(
        validDefinitions: [OBDPIDDefinition],
        lowestRejectedRevision: Int? = nil,
        rejectedCount: Int = 0
    ) {
        self.validDefinitions = validDefinitions
        self.lowestRejectedRevision = lowestRejectedRevision
        self.rejectedCount = max(0, rejectedCount)
    }
}

/// CloudKit Public DB 共通PIDマスタを読み取る専用ポートです（iCloud未サインイン時も読取可能）。
public protocol PublicPIDMasterRemotePort: Sendable {
    /// 指定車両型式について `afterRevision` より新しいPID定義マスタを取得します。
    ///
    /// 責務: Public DB から差分レコードを読み取り、検証済み定義と不正レコード境界を返します。
    /// - Parameters:
    ///   - vehicleModelCode: 正規化済みの車両型式コード。
    ///   - afterRevision: 既に同期済みの改訂番号（この値より大きい改訂番号のみ取得）。
    /// - Returns: 検証済み定義と不正レコード情報を含む取得結果。
    /// - Throws: ネットワーク障害・レート制限・CloudKitエラー等。
    func fetchDefinitions(
        vehicleModelCode: String,
        afterRevision: Int
    ) async throws -> PublicPIDMasterFetchResult
}
