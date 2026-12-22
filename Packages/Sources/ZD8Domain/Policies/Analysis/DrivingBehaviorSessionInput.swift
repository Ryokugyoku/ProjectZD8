import Foundation

/// 走行・ドライビング解析ポリシーへ投入する単一セッションの統合入力です。
nonisolated public struct DrivingBehaviorSessionInput: Equatable, Sendable {
    /// 接続セッションの安定識別子です。
    public let sessionID: ConnectionSessionID?
    /// セッション開始日時です。
    public let startedAt: Date
    /// セッション終了日時です。未確定時は `nil`。
    public let endedAt: Date?
    /// セッションの確定走行距離（km）です。未計測時は `nil`（位置または車速積分距離で補完します）。
    public let distanceKilometers: Double?
    /// OBD-II テレメトリサンプル配列です。
    public let telemetrySamples: [SessionTelemetrySampleInput]
    /// 勾配・標高・GPS 速度解析用の位置サンプル配列です。
    public let elevationSpeedSamples: [SessionElevationSpeedSample]
    /// WeatherKit 全 8 項目の単一セッション環境要約です。未取得時は `nil`。
    public let environmentSummary: AnalysisEnvironmentSessionSummary?

    /// 走行・ドライビング解析用のセッション入力を生成します。
    ///
    /// 責務: テレメトリ・GPS 標高・気象要約・距離情報を 1 セッションの入力値へまとめます。
    public init(
        sessionID: ConnectionSessionID? = nil,
        startedAt: Date,
        endedAt: Date? = nil,
        distanceKilometers: Double? = nil,
        telemetrySamples: [SessionTelemetrySampleInput],
        elevationSpeedSamples: [SessionElevationSpeedSample] = [],
        environmentSummary: AnalysisEnvironmentSessionSummary? = nil
    ) {
        self.sessionID = sessionID
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.distanceKilometers = distanceKilometers
        self.telemetrySamples = telemetrySamples
        self.elevationSpeedSamples = elevationSpeedSamples
        self.environmentSummary = environmentSummary
    }
}
