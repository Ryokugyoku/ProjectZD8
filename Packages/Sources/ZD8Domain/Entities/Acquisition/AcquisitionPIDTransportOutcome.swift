/// 1件のPID要求について通信境界で直接確認できた結果です。
nonisolated public enum AcquisitionPIDTransportOutcome: Equatable, Sendable {
    /// 要求と一致する正応答payloadを受信しました。
    case responded([UInt8])
    /// protocol上の明示証拠により要求PID非対応を確認しました。
    case unsupported
    /// 要求送信後に応答期限が切れました。
    case timedOut
    /// 要求送信後に呼出元の取消を確認しました。
    case cancelled
    /// 要求送信後に通信接続を失いました。
    case transportFailure
    /// 応答文字列は得ましたが非対応または形式不正を安全に分類できません。
    case unclassifiedResponse
}
