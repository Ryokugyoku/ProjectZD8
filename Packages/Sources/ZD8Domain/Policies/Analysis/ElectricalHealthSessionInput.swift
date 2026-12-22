import Foundation

/// 電装・ヘルス解析へ投入する 1 セッション分の入力データです。
nonisolated public struct ElectricalHealthSessionInput: Equatable, Sendable {
    /// セッション識別子です。
    public let sessionID: ConnectionSessionID
    /// セッション開始日時です。
    public let startedAt: Date
    /// セッション終了日時です（未終了時は `nil`）。
    public let endedAt: Date?
    /// セッション走行距離（km）です。未取得時は `nil`。
    public let distanceKilometers: Double?
    /// セッションの走行環境要約（WeatherKit / OBD 外気温統合値）です。
    public let environmentSummary: AnalysisEnvironmentSessionSummary?
    /// セッション内の時系列サンプル一覧です。
    public let samples: [ElectricalHealthSample]
    /// MIL 点灯後走行距離（`01/21`, km）のセッション代表値または最新値です。未取得時は `nil`。
    public let milOnDistanceKilometers: Double?
    /// DTC 消去後走行距離（`01/31`, km）のセッション代表値または最新値です。未取得時は `nil`。
    public let distanceSinceCodesClearedKilometers: Double?

    /// 1 セッション分の電装・ヘルス解析入力を生成します。
    ///
    /// 責務: セッション時系列サンプル・外気環境要約・走行距離・MIL/消去後距離をまとめて保持します。
    /// - Parameters:
    ///   - sessionID: セッション識別子。
    ///   - startedAt: セッション開始日時。
    ///   - endedAt: セッション終了日時。
    ///   - distanceKilometers: セッション走行距離（km）。
    ///   - environmentSummary: 走行環境要約。
    ///   - samples: 時系列観測サンプル配列。
    ///   - milOnDistanceKilometers: MIL 点灯走行距離（`01/21`, km）。
    ///   - distanceSinceCodesClearedKilometers: DTC 消去後走行距離（`01/31`, km）。
    public init(
        sessionID: ConnectionSessionID,
        startedAt: Date,
        endedAt: Date? = nil,
        distanceKilometers: Double? = nil,
        environmentSummary: AnalysisEnvironmentSessionSummary? = nil,
        samples: [ElectricalHealthSample] = [],
        milOnDistanceKilometers: Double? = nil,
        distanceSinceCodesClearedKilometers: Double? = nil
    ) {
        self.sessionID = sessionID
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.distanceKilometers = distanceKilometers
        self.environmentSummary = environmentSummary
        self.samples = samples
        self.milOnDistanceKilometers = milOnDistanceKilometers
        self.distanceSinceCodesClearedKilometers = distanceSinceCodesClearedKilometers
    }
}
