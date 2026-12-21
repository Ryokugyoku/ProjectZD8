import Foundation

/// 端末内Rawログの保管状態です。
nonisolated public enum ConnectionSessionLocalRawState: String, Codable, Equatable, Sendable {
    /// Raw応答がまだ記録されていません。
    case empty
    /// Raw応答が現在端末に保存されています。
    case available
    /// セッション概要を残して現在端末のRaw応答だけを除去しました。
    case removed
}

/// セッション転送の現在状態です。
nonisolated public enum ConnectionSessionCloudSyncState: String, Codable, Equatable, Sendable {
    /// 転送対象のRaw応答がまだありません。
    case notUploaded
    /// CloudKitへの転送を待っています。
    case pending
    /// CloudKitへ検証可能なManifestとともに保存しました。
    case uploaded
    /// 直近のCloudKit転送が失敗し再試行を待っています。
    case failed
}

/// Macがセッションを永続的に取り込んだことを示す受領証です。
nonisolated public struct ConnectionSessionMacImportReceipt: Codable, Equatable, Sendable {
    /// 取り込んだMacの安定したインストール識別子です。
    public let deviceID: String
    /// ユーザーが判別できるMac表示名です。
    public let deviceName: String
    /// Macで読み戻し検証まで完了した日時です。
    public let importedAt: Date
    /// Macが検証した転送PayloadのSHA-256です。
    public let manifestDigest: String

    /// 検証済みMac取込結果を受領証として生成します。
    ///
    /// 責務: 1台のMacによる完全取込結果をセッションManifestへ固定します。
    /// - Parameters:
    ///   - deviceID: Macの安定したインストール識別子。
    ///   - deviceName: ユーザー向けMac表示名。
    ///   - importedAt: 読み戻し検証まで完了した日時。
    ///   - manifestDigest: 検証した転送PayloadのSHA-256。
    public init(deviceID: String, deviceName: String, importedAt: Date, manifestDigest: String) {
        self.deviceID = deviceID
        self.deviceName = deviceName
        self.importedAt = importedAt
        self.manifestDigest = manifestDigest
    }
}

/// 接続履歴へ表示するRawログ件数と端末間保管状態です。
nonisolated public struct ConnectionSessionRawLogSummary: Codable, Equatable, Sendable {
    /// セッションへ記録されたRaw応答件数です。
    public var recordCount: Int64
    /// セッションへ記録されたRaw応答Payload合計バイト数です。
    public var byteCount: Int64
    /// 現在端末におけるRawログ保管状態です。
    public var localState: ConnectionSessionLocalRawState
    /// CloudKit転送の現在状態です。
    public var cloudState: ConnectionSessionCloudSyncState
    /// 転送Payloadを識別するSHA-256です。
    public var manifestDigest: String?
    /// Macによる永続取込を確認できた場合の受領証です。
    public var macImportReceipt: ConnectionSessionMacImportReceipt?
    /// 現在端末でRawログを最後に閲覧可能状態へした日時です。
    public var lastAccessedAt: Date?

    /// Raw応答未記録の標準状態です。
    public static let empty = ConnectionSessionRawLogSummary(
        recordCount: 0,
        byteCount: 0,
        localState: .empty,
        cloudState: .notUploaded,
        manifestDigest: nil,
        macImportReceipt: nil,
        lastAccessedAt: nil
    )

    /// セッションのRawログ件数と保管状態を生成します。
    ///
    /// 責務: Rawログの集計値と端末間保管証跡を1件の履歴表示値へまとめます。
    /// - Parameters:
    ///   - recordCount: Raw応答件数。
    ///   - byteCount: Raw応答Payload合計バイト数。
    ///   - localState: 現在端末の保管状態。
    ///   - cloudState: CloudKit転送状態。
    ///   - manifestDigest: 転送PayloadのSHA-256。
    ///   - macImportReceipt: Mac取込済みの場合の受領証。
    ///   - lastAccessedAt: 現在端末でRawログを最後に閲覧可能状態へした日時。
    public init(
        recordCount: Int64,
        byteCount: Int64,
        localState: ConnectionSessionLocalRawState,
        cloudState: ConnectionSessionCloudSyncState,
        manifestDigest: String?,
        macImportReceipt: ConnectionSessionMacImportReceipt?,
        lastAccessedAt: Date? = nil
    ) {
        self.recordCount = recordCount
        self.byteCount = byteCount
        self.localState = localState
        self.cloudState = cloudState
        self.manifestDigest = manifestDigest
        self.macImportReceipt = macImportReceipt
        self.lastAccessedAt = lastAccessedAt
    }

    /// 現在のManifestと一致するMac受領証があるかを返します。
    public var isDurablyImportedByMac: Bool {
        guard let manifestDigest, let receipt = macImportReceipt else { return false }
        return receipt.manifestDigest == manifestDigest
    }
}
