import Foundation

/// CloudKit Public DB へ投稿されるコミュニティPID定義候補および審査状態です。
nonisolated public struct CommunityPIDSubmission: Identifiable, Equatable, Codable, Sendable {
    /// CloudKit Public DB 投稿レコード名の接頭辞です。
    public static let recordNamePrefix = "csub-"
    /// 現行の投稿ライセンス同意表明バージョンです。
    public static let currentLicenseAttestationVersion = "v1"

    /// 投稿の一意識別子です。
    public let id: UUID
    /// CloudKit Public DB 上のレコード名（`csub-<UUID>`）です。
    public let recordName: String
    /// 重複検出用の正規化ダイジェスト（8列キー＋受信ヘッダー＋数式＋単位）です。
    public let submissionDigest: String
    /// ドメイン分離済み匿名投稿者識別子です。
    public let reporterFingerprint: String
    /// 投稿対象の車種専用OBD PID定義です。
    public let definition: OBDPIDDefinition
    /// 投稿者が設定した表示名です。
    public let displayName: String
    /// 確認条件や検証根拠の補足メモです。
    public let notes: String
    /// 投稿時に添付した代表生応答バイト列です。
    public let sampleHexPayload: [UInt8]
    /// 外部DB転載禁止・匿名公開同意の表明バージョンです。
    public let licenseAttestationVersion: String
    /// ユーザーが投稿同意を完了した日時です。
    public let licenseAttestedAt: Date?
    /// 管理者審査の進行・判定状態です。
    public let reviewStatus: CommunitySubmissionStatus
    /// 昇格時に公式マスタへ払い出された改訂番号です。未昇格時は `nil` です。
    public let promotedRevision: Int?
    /// 承認時に固定された数式ダイジェストです。未承認時は `nil` です。
    public let approvedFormulaDigest: String?
    /// 投稿日時です。
    public let submittedAt: Date

    /// 文字列形式の投稿ID（小文字UUID）です。
    public var submissionID: String {
        id.uuidString.lowercased()
    }

    /// コミュニティPID投稿候補を生成します。
    ///
    /// 責務: 投稿定義・匿名指紋・ライセンス同意証跡・審査状態を不変値として固定します。
    /// - Parameters:
    ///   - id: 投稿UUID。
    ///   - recordName: CloudKitレコード名（未指定時は `csub-<UUID>` を生成）。
    ///   - submissionDigest: 重複検出用ダイジェスト。
    ///   - reporterFingerprint: ドメイン分離済み匿名投稿者識別子。
    ///   - definition: 投稿対象のOBD PID定義。
    ///   - displayName: 表示名。
    ///   - notes: 補足メモ。
    ///   - sampleHexPayload: 代表生応答バイト列。
    ///   - licenseAttestationVersion: ライセンス同意バージョン。
    ///   - licenseAttestedAt: ライセンス同意日時。
    ///   - reviewStatus: 管理者審査状態（既定は `.pending`）。
    ///   - promotedRevision: 昇格先公式マスタ改訂番号。
    ///   - approvedFormulaDigest: 承認固定された数式ダイジェスト。
    ///   - submittedAt: 投稿日時。
    public init(
        id: UUID = UUID(),
        recordName: String? = nil,
        submissionDigest: String,
        reporterFingerprint: String,
        definition: OBDPIDDefinition,
        displayName: String,
        notes: String = "",
        sampleHexPayload: [UInt8] = [],
        licenseAttestationVersion: String = Self.currentLicenseAttestationVersion,
        licenseAttestedAt: Date? = nil,
        reviewStatus: CommunitySubmissionStatus = .pending,
        promotedRevision: Int? = nil,
        approvedFormulaDigest: String? = nil,
        submittedAt: Date = Date()
    ) {
        self.id = id
        self.recordName = recordName ?? Self.makeRecordName(for: id)
        self.submissionDigest = submissionDigest
        self.reporterFingerprint = reporterFingerprint
        self.definition = definition
        self.displayName = displayName
        self.notes = notes
        self.sampleHexPayload = sampleHexPayload
        self.licenseAttestationVersion = licenseAttestationVersion
        self.licenseAttestedAt = licenseAttestedAt
        self.reviewStatus = reviewStatus
        self.promotedRevision = promotedRevision
        self.approvedFormulaDigest = approvedFormulaDigest
        self.submittedAt = submittedAt
    }

    /// 現行ライセンス同意要件を満たしているかどうかです。
    public var hasValidLicenseAttestation: Bool {
        licenseAttestationVersion == Self.currentLicenseAttestationVersion && licenseAttestedAt != nil
    }

    /// 管理者により承認・昇格済みかどうかです。
    public var isApproved: Bool {
        reviewStatus == .approved
    }

    /// 投稿UUIDから予測不能なCloudKitレコード名（`csub-<UUID>`）を生成します。
    ///
    /// 責務: スクワッティング防止のためUUIDベースの不透明レコード名を一貫生成します。
    /// - Parameter id: 投稿UUID。
    /// - Returns: `csub-` 接頭辞付き小文字UUID文字列。
    public static func makeRecordName(for id: UUID) -> String {
        "\(recordNamePrefix)\(id.uuidString.lowercased())"
    }
}
