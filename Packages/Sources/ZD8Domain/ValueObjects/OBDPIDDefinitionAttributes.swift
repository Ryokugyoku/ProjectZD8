/// 車種専用PIDの適用対象トランスミッション区分です。
nonisolated public enum OBDPIDTransmissionFilter: String, Equatable, Hashable, Codable, Sendable, CaseIterable {
    /// トランスミッション種別を問わず対象とします。
    case any = "ANY"
    /// AT車を対象とします。
    case at = "AT"
    /// MT車を対象とします。
    case mt = "MT"
    /// CVT車を対象とします。
    case cvt = "CVT"
}

/// 応答駆動ポーリングにおけるPIDの更新頻度階層です。
nonisolated public enum OBDPIDPollingTier: String, Equatable, Hashable, Codable, Sendable, CaseIterable {
    /// 毎周回で取得する高優先階層です。
    case high
    /// 8周回ごとに取得する通常階層です。
    case normal
    /// 32周回ごとに取得する低頻度階層です。
    case low
}

/// PID定義の校正・検証状態です。
nonisolated public enum OBDPIDVerificationStatus: String, Equatable, Hashable, Codable, Sendable, CaseIterable {
    /// 実車で正応答と変換式の双方を一次検証済みです。
    case verified
    /// 実車正応答は確認済みだが変換式や意味が未校正の候補です。
    case experimental
}

/// PID定義の配信元区分です。
nonisolated public enum OBDPIDMasterSource: String, Equatable, Hashable, Codable, Sendable, CaseIterable {
    /// アプリ出荷時のバンドルスナップショット由来です。
    case bundled
    /// CloudKit Public DB 共通マスタ由来です。
    case cloudkitPublic
}
