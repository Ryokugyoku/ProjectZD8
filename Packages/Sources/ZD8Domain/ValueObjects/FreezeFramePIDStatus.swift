/// Service 02（フリーズフレーム）の 1 PID 分に対する数値化後の状態分類です。
nonisolated public enum FreezeFramePIDStatus: Equatable, Hashable, Codable, Sendable {
    /// 数値化に成功し、表示可能な計測値を保持しています。
    case decoded(FreezeFrameReading)
    /// `NO DATA` を受信しました（該当 PID 非応答またはデータなし）。
    case noData
    /// ECU から UDS 否定応答（NRC）を受信しました。
    case negativeResponse(OBDPIDNegativeResponseCode)
    /// 生バイト列は受信したものの、定義不在または計算式適用に失敗しました。
    case decodeFailure
    /// 応答待機中にタイムアウトしました。
    case timedOut
    /// アダプターがコマンドを拒否しました。
    case rejected
    /// 応答形式またはバイト長が不正で解析できませんでした。
    case malformed

    /// 数値化に成功した計測値です（未成功時は `nil`）。
    public var decodedReading: FreezeFrameReading? {
        if case .decoded(let reading) = self {
            return reading
        }
        return nil
    }
}
