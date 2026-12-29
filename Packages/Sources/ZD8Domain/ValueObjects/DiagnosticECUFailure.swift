/// 複数 ECU 応答内で特定 ECU が故障コード読取に失敗した理由を表します。
nonisolated public enum DiagnosticECUErrorReason: Equatable, Hashable, Codable, Sendable {
    /// ECU から UDS 否定応答（`0x7F`）を受信しました。
    case negativeResponse(OBDPIDNegativeResponseCode)
    /// フレーム長や件数整合が不正で解析できませんでした。
    case malformed
    /// アダプターまたは通信層からコマンドが拒否されました。
    case rejected
}

/// 複数 ECU 混在応答において一部 ECU のみ読取失敗となった記録です。
nonisolated public struct DiagnosticECUFailure: Equatable, Hashable, Codable, Sendable {
    /// 失敗を返した ECU の CAN ID です。ヘッダー不明時は `nil` です。
    public let canID: UInt32?
    /// 該当 ECU で観測された失敗理由です。
    public let reason: DiagnosticECUErrorReason

    /// 部分失敗した ECU の識別子と理由を固定します。
    ///
    /// 責務: 正常応答した他 ECU のコードを破棄せず、失敗した ECU の事実のみを併記用に保持します。
    /// - Parameters:
    ///   - canID: 失敗を返した ECU CAN ID（特定不能時は `nil`）。
    ///   - reason: 観測された失敗理由。
    public init(canID: UInt32?, reason: DiagnosticECUErrorReason) {
        self.canID = canID
        self.reason = reason
    }
}
