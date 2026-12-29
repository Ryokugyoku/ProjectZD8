/// ECU から読み取った 1 件の OBD-II 故障コード（DTC）を表す値型です。
nonisolated public struct DiagnosticTroubleCode: Equatable, Hashable, Codable, Sendable {
    /// SAE J2012 準拠の 5 文字故障コード（例: `P0301`）です。
    public let code: String
    /// 取得元サービスによる故障コード種別（確定・保留・永続）です。
    public let kind: DiagnosticTroubleCodeKind
    /// 故障コード先頭文字に対応する系統区分（P/C/B/U）です。
    public let system: DiagnosticTroubleCodeSystem
    /// SAE J2012 標準汎用領域に属するコードかどうかです。
    public let isStandardSAEJ2012: Bool
    /// 受信した元の 2 バイト表現です。
    public let rawBytes: [UInt8]
    /// `ATH1` 有効時に識別された送信元 ECU の CAN ID です。非 CAN やヘッダー無効時は `nil` です。
    public let ecuCanID: UInt32?

    /// 故障コードの各属性を値型として固定します。
    ///
    /// 責務: デコード済み故障コードと種別・系統・標準判定・生バイト・送信元 ECU ID を一貫して保持します。
    /// - Parameters:
    ///   - code: SAE J2012 の 5 文字コード。
    ///   - kind: 取得サービス種別。
    ///   - system: 系統区分。
    ///   - isStandardSAEJ2012: 標準汎用領域かどうか。
    ///   - rawBytes: デコード前の 2 バイト列。
    ///   - ecuCanID: 送信元 ECU CAN ID（不明または非該当時は `nil`）。
    public init(
        code: String,
        kind: DiagnosticTroubleCodeKind,
        system: DiagnosticTroubleCodeSystem,
        isStandardSAEJ2012: Bool,
        rawBytes: [UInt8],
        ecuCanID: UInt32? = nil
    ) {
        self.code = code
        self.kind = kind
        self.system = system
        self.isStandardSAEJ2012 = isStandardSAEJ2012
        self.rawBytes = rawBytes
        self.ecuCanID = ecuCanID
    }
}
