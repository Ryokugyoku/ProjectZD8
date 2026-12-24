/// 車種専用・拡張PID要求に対する通信境界の構造化観測結果です。
nonisolated public enum OBDPIDSpecificTransportOutcome: Equatable, Sendable {
    /// 要求と一致する正応答payloadを受信しました。
    case responded([UInt8])
    /// ECUから否定応答（NRC）を受信しました。
    case negativeResponse(OBDPIDNegativeResponseCode)
    /// `NO DATA` を受信しました。
    case noData
    /// アダプターがコマンドを拒否しました。
    case rejected
    /// 要求送信後に応答期限が切れました。
    case timedOut
    /// 要求送信後に呼出元の取消を確認しました。
    case cancelled
    /// 要求送信後に通信接続を失いました。
    case transportFailure
    /// 応答形式が不正で解析できませんでした。
    case malformed
}

/// 1件の車種専用・拡張PID要求と通信境界の構造化観測結果を対応付けます。
nonisolated public struct OBDPIDSpecificTransportObservation: Equatable, Sendable {
    /// 観測対象のService/PID/ヘッダー要求です。
    public let request: OBDPIDRequest
    /// 通信境界で直接確認した構造化結果です。
    public let outcome: OBDPIDSpecificTransportOutcome

    /// PID要求と確認済み拡張Transport結果を固定します。
    ///
    /// 責務: 1件の拡張PID要求を推測を含まない通信境界観測結果へ対応付けます。
    /// - Parameters:
    ///   - request: 観測対象のOBD要求。
    ///   - outcome: 通信境界で直接確認した結果。
    public init(request: OBDPIDRequest, outcome: OBDPIDSpecificTransportOutcome) {
        self.request = request
        self.outcome = outcome
    }
}
