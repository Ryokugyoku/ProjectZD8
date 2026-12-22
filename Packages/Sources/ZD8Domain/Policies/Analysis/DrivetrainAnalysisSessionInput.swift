import Foundation

/// 駆動・ミッション解析ポリシーへ投入する単一セッションのテレメトリ入力です。
nonisolated public struct DrivetrainAnalysisSessionInput: Equatable, Sendable {
    /// 接続セッションの安定識別子です。
    public let sessionID: ConnectionSessionID?
    /// セッション開始日時です。
    public let startedAt: Date
    /// セッション終了日時です。未確定時は `nil`。
    public let endedAt: Date?
    /// セッションに含まれる OBD-II サンプル入力配列です。
    public let samples: [SessionTelemetrySampleInput]

    /// 駆動・ミッション解析用のセッション入力を生成します。
    ///
    /// 責務: 1 セッションの時刻メタデータとテレメトリサンプル列を不変な入力値へまとめます。
    /// - Parameters:
    ///   - sessionID: 接続セッション識別子。
    ///   - startedAt: セッション開始日時。
    ///   - endedAt: セッション終了日時。
    ///   - samples: テレメトリサンプル配列。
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
