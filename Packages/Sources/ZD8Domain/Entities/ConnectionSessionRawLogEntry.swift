import Foundation

/// 1件のOBD要求に対応する未デコード応答ログです。
nonisolated public struct ConnectionSessionRawLogEntry: Codable, Equatable, Sendable {
    /// セッション内で単調増加する記録順序です。
    public let sequence: Int64
    /// 応答を観測した実時間です。
    public let observedAt: Date
    /// 要求バッチ開始から応答群を受け取るまでの単調時間です。
    public let batchElapsedNanoseconds: UInt64
    /// OBD Service番号です。
    public let service: UInt8
    /// Service内PID（標準1バイトまたはUDS 2バイトDID）番号です。
    public let pid: UInt16
    /// 送信先ECUを識別する11bit CANヘッダーです。標準PIDや旧v2データでは `nil` です。
    public let header: UInt16?
    /// 数値化や単位変換を適用していない応答データバイトです。
    public let payload: [UInt8]
    /// 応答を観測した時点の単調時計のナノ秒値です。記録していない既存行では `nil` です。
    public let monotonicNanoseconds: UInt64?
    /// 応答が属する連続取得区間の番号です。記録していない既存行では `nil` です。
    public let segmentOrdinal: Int?

    /// 送信ヘッダーを含むOBD要求識別子です。
    public var request: OBDPIDRequest {
        OBDPIDRequest(service: service, pid: pid, header: header)
    }

    /// このRawログが拡張PID転送形式v3（16bit DID・送信ヘッダー・Service 0x22）を必要とするかを返します。
    public var requiresExtendedPIDFormat: Bool {
        pid > 255 || header != nil || service == 0x22
    }

    /// 符号化・復号に使用するJSONキーです。
    private enum CodingKeys: String, CodingKey {
        case sequence
        case observedAt
        case batchElapsedNanoseconds
        case service
        case pid
        case header
        case payload
        case monotonicNanoseconds
        case segmentOrdinal
    }

    /// 未デコード応答をセッション内の記録順序へ固定して生成します。
    ///
    /// 責務: 1件のRaw OBD応答を学習元として再現可能なセッションログへ変換します。
    /// - Parameters:
    ///   - sequence: セッション内で重複しない単調増加番号。
    ///   - observedAt: 応答を観測した実時間。
    ///   - batchElapsedNanoseconds: 要求バッチ開始から応答群受信までの単調時間。
    ///   - service: OBD Service番号。
    ///   - pid: Service内PID番号（`0...65535`）。
    ///   - header: 送信先ECUを識別する11bit CANヘッダー。標準PIDでは `nil`。
    ///   - payload: 未デコード応答データバイト。
    ///   - monotonicNanoseconds: 観測時点の単調時計ナノ秒値。記録しない場合は `nil`。
    ///   - segmentOrdinal: 所属する連続取得区間の番号。記録しない場合は `nil`。
    public init(
        sequence: Int64,
        observedAt: Date,
        batchElapsedNanoseconds: UInt64,
        service: UInt8,
        pid: UInt16,
        header: UInt16? = nil,
        payload: [UInt8],
        monotonicNanoseconds: UInt64? = nil,
        segmentOrdinal: Int? = nil
    ) {
        self.sequence = sequence
        self.observedAt = observedAt
        self.batchElapsedNanoseconds = batchElapsedNanoseconds
        self.service = service
        self.pid = pid
        self.header = header
        self.payload = payload
        self.monotonicNanoseconds = monotonicNanoseconds
        self.segmentOrdinal = segmentOrdinal
    }

    /// 旧v2 JSON（`header` キー欠落）との互換性を保ってRawログを復号します。
    ///
    /// 責務: `header` 欠落時は `nil` として補完し、旧v2およびv3転送ペイロードを同一型へ復号します。
    /// - Parameter decoder: 復号元のデコーダ。
    /// - Throws: 必須キー欠落または型不一致の場合の `DecodingError`。
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sequence = try container.decode(Int64.self, forKey: .sequence)
        observedAt = try container.decode(Date.self, forKey: .observedAt)
        batchElapsedNanoseconds = try container.decode(UInt64.self, forKey: .batchElapsedNanoseconds)
        service = try container.decode(UInt8.self, forKey: .service)
        pid = try container.decode(UInt16.self, forKey: .pid)
        header = try container.decodeIfPresent(UInt16.self, forKey: .header)
        payload = try container.decode([UInt8].self, forKey: .payload)
        monotonicNanoseconds = try container.decodeIfPresent(UInt64.self, forKey: .monotonicNanoseconds)
        segmentOrdinal = try container.decodeIfPresent(Int.self, forKey: .segmentOrdinal)
    }

    /// RawログをJSON等へ符号化します。`header == nil` 時はキーを省略し旧v2形式との互換性を保ちます。
    ///
    /// 責務: 非 `nil` の任意キーのみ書き出して既存v2ペイロード互換を保ちます。
    /// - Parameter encoder: 符号化先のエンコーダ。
    /// - Throws: 符号化に失敗した場合の `EncodingError`。
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(sequence, forKey: .sequence)
        try container.encode(observedAt, forKey: .observedAt)
        try container.encode(batchElapsedNanoseconds, forKey: .batchElapsedNanoseconds)
        try container.encode(service, forKey: .service)
        try container.encode(pid, forKey: .pid)
        try container.encodeIfPresent(header, forKey: .header)
        try container.encode(payload, forKey: .payload)
        try container.encodeIfPresent(monotonicNanoseconds, forKey: .monotonicNanoseconds)
        try container.encodeIfPresent(segmentOrdinal, forKey: .segmentOrdinal)
    }
}

nonisolated extension Sequence where Element == ConnectionSessionRawLogEntry {
    /// Rawログ列のいずれかに拡張PID転送形式v3（16bit DID・送信ヘッダー・Service 0x22）が必要な行が含まれるかを返します。
    public var requiresExtendedPIDFormat: Bool {
        contains(where: \.requiresExtendedPIDFormat)
    }
}
