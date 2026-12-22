import Foundation

/// 熱マネジメント解析ポリシーへ投入する 1 セッション分の入力データです。
nonisolated public struct ThermalManagementSessionInput: Equatable, Sendable {
    /// 接続セッション識別子（任意）です。
    public let sessionID: ConnectionSessionID?
    /// セッション開始日時です。
    public let startedAt: Date
    /// セッション終了日時（任意）です。
    public let endedAt: Date?
    /// 対象セッションの OBD-II サンプル列です。
    public let samples: [SessionTelemetrySampleInput]

    /// 熱マネジメントセッション入力を生成します。
    ///
    /// 責務: 温度・負荷・車速・回転数を含む単一セッションのテレメトリ観測を束ねます。
    /// - Parameters:
    ///   - sessionID: 接続セッション識別子。
    ///   - startedAt: セッション開始日時。
    ///   - endedAt: セッション終了日時。
    ///   - samples: デコード済み PID サンプル入力配列。
    public init(
        sessionID: ConnectionSessionID? = nil,
        startedAt: Date,
        endedAt: Date? = nil,
        samples: [SessionTelemetrySampleInput]
    ) {
        self.sessionID = sessionID
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.samples = samples
    }
}
