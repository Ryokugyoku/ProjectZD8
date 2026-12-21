/// iPhoneからセッションRawログを除去する前の判断結果です。
nonisolated public enum ConnectionSessionLocalRemovalDecision: Equatable, Sendable {
    /// CloudKit上のRaw Manifestを確認できるため標準確認で除去できます。
    case safe
    /// CloudKit保管を確認できないためデータ消失警告が必要です。
    case requiresDataLossWarning
    /// 取得中またはRawログが存在しないため除去できません。
    case unavailable
}

/// セッション状態とCloudKit保管証跡からiPhoneローカル除去可否を決定します。
nonisolated public struct ConnectionSessionLocalRemovalPolicy {
    /// セッションの現在状態からローカル除去判断を返します。
    ///
    /// 責務: 1件の接続セッションを安全、警告必須、利用不能のいずれかへ分類します。
    /// - Parameter session: 除去対象として選ばれた接続セッション。
    /// - Returns: 現在の端末内RawログとCloudKit保管証跡に対応する判断。
    public func decision(for session: ConnectionSession) -> ConnectionSessionLocalRemovalDecision {
        guard session.endedAt != nil,
              session.rawLogSummary.localState == .available,
              session.rawLogSummary.recordCount > 0 else {
            return .unavailable
        }
        return session.rawLogSummary.cloudState == .uploaded
            && session.rawLogSummary.manifestDigest?.isEmpty == false
            ? .safe
            : .requiresDataLossWarning
    }

    /// `ConnectionSessionLocalRemovalPolicy` を生成します。
    ///
    /// 責務: 既定状態の `ConnectionSessionLocalRemovalPolicy` インスタンスを生成します。
    public init() {}
}
