import Foundation

/// エンジン燃焼・吸気・点火解析ポリシーへ投入する 1 セッション分の入力データです。
nonisolated public struct EngineCombustionSessionInput: Equatable, Sendable {
    /// 接続セッション識別子（任意）です。
    public let sessionID: ConnectionSessionID?
    /// セッション開始日時です。
    public let startedAt: Date
    /// 対象セッションの OBD-II サンプル列です。
    public let samples: [SessionTelemetrySampleInput]
    /// セッションの環境要約（WeatherKit 気温・気圧・湿度・湿り空気密度）です。
    public let environmentSummary: AnalysisEnvironmentSessionSummary?

    /// セッション入力を生成します。
    ///
    /// 責務: 燃焼解析に必要なセッション単位のテレメトリ観測と環境要約を束ねます。
    /// - Parameters:
    ///   - sessionID: 接続セッション識別子。
    ///   - startedAt: セッション開始日時。
    ///   - samples: デコード済み PID サンプル入力配列。
    ///   - environmentSummary: 単一セッションの環境要約（未取得時は `nil`）。
    public init(
        sessionID: ConnectionSessionID? = nil,
        startedAt: Date,
        samples: [SessionTelemetrySampleInput],
        environmentSummary: AnalysisEnvironmentSessionSummary? = nil
    ) {
        self.sessionID = sessionID
        self.startedAt = startedAt
        self.samples = samples
        self.environmentSummary = environmentSummary
    }
}
