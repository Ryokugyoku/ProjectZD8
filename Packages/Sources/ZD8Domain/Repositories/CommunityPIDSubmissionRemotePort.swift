import Foundation

/// CloudKit Public DB へのコミュニティ投稿・信頼性報告送受信時の通信・制限エラーです。
nonisolated public enum CommunityPIDSubmissionRemoteError: Error, Equatable, Sendable {
    /// レート制限または一時利用不可（`CKRetryAfter` 秒数付き）により再試行を控える必要があります。
    case rateLimited(retryAfterSeconds: TimeInterval?, errorCode: String)
    /// ページング上限超過により取得を中断しました。
    case paginationLimitExceeded
    /// 受信レコードが必須フィールド・形式契約に違反しています。
    case invalidRemoteRecord
}

/// CloudKit Public DB へ送信・受信する単一のPID信頼性報告ペイロードです。
nonisolated public struct CommunityPIDReliabilityReport: Identifiable, Equatable, Codable, Sendable {
    /// CloudKit Public DB 信頼性報告レコード名の接頭辞です。
    public static let recordNamePrefix = "prep-"

    /// 報告の一意識別子です。
    public let id: UUID
    /// CloudKit Public DB 上のレコード名（`prep-<UUID>`）です。
    public let recordName: String
    /// 報告対象PID定義の8列正規化 `definitionKey` です。
    public let definitionKey: String
    /// 報告対象の正規化済み車両型式コードです。
    public let vehicleModelCode: String
    /// スコア算出に用いる匿名報告シグナル本体です。
    public let signal: PIDReliabilitySignal

    /// コミュニティ信頼性報告ペイロードを生成します。
    ///
    /// 責務: 追記専用レコード名・対象定義識別子・信頼性報告シグナルを不変値として保持します。
    /// - Parameters:
    ///   - id: 報告UUID。
    ///   - recordName: CloudKitレコード名（未指定時は `prep-<UUID>` を生成）。
    ///   - definitionKey: 対象PID定義の `definitionKey`。
    ///   - vehicleModelCode: 対象車両型式コード。
    ///   - signal: 信頼性報告シグナル本体。
    public init(
        id: UUID = UUID(),
        recordName: String? = nil,
        definitionKey: String,
        vehicleModelCode: String,
        signal: PIDReliabilitySignal
    ) {
        self.id = id
        self.recordName = recordName ?? Self.makeRecordName(for: id)
        self.definitionKey = definitionKey
        self.vehicleModelCode = vehicleModelCode
        self.signal = signal
    }

    /// 報告UUIDから追記専用CloudKitレコード名（`prep-<UUID>`）を生成します。
    ///
    /// 責務: 再報告を追記許容しつつ再試行時の冪等性を保つためUUIDベースのレコード名を生成します。
    /// - Parameter id: 報告UUID。
    /// - Returns: `prep-` 接頭辞付き小文字UUID文字列。
    public static func makeRecordName(for id: UUID) -> String {
        "\(recordNamePrefix)\(id.uuidString.lowercased())"
    }
}

/// CloudKit Public DB へコミュニティPID投稿・信頼性報告を追記送信し、候補・報告一覧を取得する契約です。
public protocol CommunityPIDSubmissionRemotePort: Sendable {
    /// 車種専用コミュニティPID投稿を Create-only（`csub-<UUID>`）で公開DBへ登録します。
    ///
    /// 責務: 投稿レコードを送信し、再試行時の `serverRecordChanged` は既存確認により冪等成功（NS-1）として扱います。
    /// - Parameter submission: 検証済みのコミュニティPID投稿候補。
    /// - Returns: 登録または確認された投稿レコード。
    /// - Throws: `CommunityPIDSubmissionRemoteError` または通信エラー。
    func submitDefinition(_ submission: CommunityPIDSubmission) async throws -> CommunityPIDSubmission

    /// 指定レコード名のコミュニティPID投稿を取得します。
    ///
    /// 責務: Create-only 再試行時の存在確認（NS-1）および単一投稿の審査状態照会を提供します。
    /// - Parameter recordName: `csub-<UUID>` 形式のレコード名。
    /// - Returns: 存在する場合は `CommunityPIDSubmission`、未存在時は `nil`。
    /// - Throws: `CommunityPIDSubmissionRemoteError` または通信エラー。
    func fetchSubmission(recordName: String) async throws -> CommunityPIDSubmission?

    /// 指定車両型式に紐づくコミュニティPID投稿一覧を取得します。
    ///
    /// 責務: 公開DBから同型式の投稿候補一覧をページ上限付きで読み取ります。
    /// - Parameter vehicleModelCode: 正規化済みの車両型式コード。
    /// - Returns: 検証を通過したコミュニティ投稿一覧。
    /// - Throws: `CommunityPIDSubmissionRemoteError` または通信エラー。
    func fetchSubmissions(vehicleModelCode: String) async throws -> [CommunityPIDSubmission]

    /// 信頼性報告を追記専用（`prep-<UUID>`）で公開DBへ登録します。
    ///
    /// 責務: 実車検証の成否・参照器裏取り自己申告を送信し、`serverRecordChanged` 時は既存確認で冪等成功化します。
    /// - Parameter report: 送信する信頼性報告ペイロード。
    /// - Throws: `CommunityPIDSubmissionRemoteError` または通信エラー。
    func submitReliabilityReport(_ report: CommunityPIDReliabilityReport) async throws

    /// 指定レコード名の信頼性報告を取得します。
    ///
    /// 責務: Create-only 再試行時の冪等存在確認（NS-1）を提供します。
    /// - Parameter recordName: `prep-<UUID>` 形式のレコード名。
    /// - Returns: 存在する場合は `CommunityPIDReliabilityReport`、未存在時は `nil`。
    /// - Throws: `CommunityPIDSubmissionRemoteError` または通信エラー。
    func fetchReliabilityReport(recordName: String) async throws -> CommunityPIDReliabilityReport?

    /// 指定定義・数式ダイジェストに対する有効期間内の信頼性報告一覧を取得します。
    ///
    /// 責務: 365日遡及〜未来+24時間上限ウィンドウ（C-5）の報告を `reportedAt` 降順で取得します。
    /// - Parameters:
    ///   - definitionKey: 対象PID定義の `definitionKey`。
    ///   - reportedFormulaDigest: 対象数式の正規化ダイジェスト。
    ///   - earliestDate: 取得下限日時（既定は基準時刻の365日前）。
    ///   - latestDate: 取得上限日時（C-5: 基準時刻+24時間）。
    ///   - limit: 最大取得件数（クライアント既定 200 件）。
    /// - Returns: 有効ウィンドウ内の信頼性報告一覧。
    /// - Throws: `CommunityPIDSubmissionRemoteError` または通信エラー。
    func fetchReliabilityReports(
        definitionKey: String,
        reportedFormulaDigest: String,
        since earliestDate: Date,
        until latestDate: Date,
        limit: Int
    ) async throws -> [CommunityPIDReliabilityReport]
}
