import Foundation

/// Raw Payloadを含めず端末間で常時共有する接続セッション概要です。
public struct ConnectionSessionCloudMetadata: Codable, Equatable, Sendable {
    /// 端末固有の保管状態を除いた接続セッションです。
    public let session: ConnectionSession
    /// CloudKit上のRaw Payloadを識別するSHA-256です。
    public let manifestDigest: String

    /// 符号化キーです。合成Codableと同じキー名を明示し、既存の符号化形式を維持します。
    private enum CodingKeys: String, CodingKey {
        /// 接続セッション概要のキーです。
        case session
        /// Raw Manifest SHA-256のキーです。
        case manifestDigest
    }

    /// 同期対象セッションとRaw Manifestを固定して生成します。
    ///
    /// 責務: 1件の接続セッションからローカル専用フィールドを除外し、Raw Payload非依存の同期概要へ変換します。
    /// - Parameters:
    ///   - session: 一覧表示へ共有する接続セッション。
    ///   - manifestDigest: CloudKit上のRaw Payloadを識別するSHA-256。
    public init(session: ConnectionSession, manifestDigest: String) {
        self.session = Self.sanitized(session)
        self.manifestDigest = manifestDigest
    }

    /// 符号化済み同期概要を復号し、ローカル専用フィールドを除外した正規形へ変換します。
    ///
    /// 責務: 外部由来Payloadにローカル専用フィールドが含まれていても `nil` に正規化して復号します。
    /// - Parameter decoder: 復号元のdecoder。
    /// - Throws: 必須キー欠落または値の型不一致の場合の `DecodingError`。
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedSession = try container.decode(ConnectionSession.self, forKey: .session)
        session = Self.sanitized(decodedSession)
        manifestDigest = try container.decode(String.self, forKey: .manifestDigest)
    }

    /// 同期概要を符号化し、ローカル専用フィールドの漏出を防ぎます。
    ///
    /// 責務: ローカル専用の取得負荷要約を除外した状態で接続セッション概要を符号化します。
    /// - Parameter encoder: 符号化先のencoder。
    /// - Throws: 符号化に失敗した場合の `EncodingError`。
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.sanitized(session), forKey: .session)
        try container.encode(manifestDigest, forKey: .manifestDigest)
    }

    /// クラウド同期概要に含めないローカル専用フィールドを除去します。
    ///
    /// 責務: `ConnectionSession` からローカル専用の `acquisitionLoadSummary` を `nil` へ正規化します。
    /// - Parameter session: 正規化対象の接続セッション。
    /// - Returns: ローカル専用フィールドを除外した接続セッション。
    private static func sanitized(_ session: ConnectionSession) -> ConnectionSession {
        var sanitized = session
        sanitized.acquisitionLoadSummary = nil
        return sanitized
    }
}
