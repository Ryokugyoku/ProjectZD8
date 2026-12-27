import Foundation

/// 全体解析ハブ（#12）の統合指標算出へ投入する系統非依存の入力値です。
nonisolated public struct AnalysisHubDomainInputs: Equatable, Sendable {
    /// 1 系統分の解析サマリー入力です。
    nonisolated public struct SystemInput: Equatable, Sendable {
        /// 対象の解析系統です。
        public let kind: AnalysisHubSystemKind
        /// 当該系統で有効な解析データが存在するかを示します。
        public let hasData: Bool
        /// 当該系統の観察安定スコア（`0...100`）です。データ不在または算出不可時は `nil`。
        public let observationStabilityScore: Double?
        /// 当該系統の算出に用いた実測サンプル数です。
        public let sampleCount: Int
        /// 注目トピックの要約ローカライズキーまたは表示文字列です。
        public let highlightSummaryKey: String?
        /// 要確認目安・注目トピックの件数です。
        public let attentionTopicCount: Int
        /// 明示指定する加重値です。`nil` の場合は `kind.defaultWeight` を使用します。
        public let weight: Double?
        /// 標準 PID が不在で拡張 `verified`（Tier 1 拡張 / Tier 2 動的指標）データのみを保持するかを示します。
        public let hasExtendedDataOnly: Bool
        /// 当該系統で観測された拡張データ（Tier 1 拡張 / Tier 2 動的指標）の有効サンプル数です。
        public let extendedSampleCount: Int

        /// 1 系統分のハブ入力を生成します。
        ///
        /// 責務: 詳細解析の具象型に依存せず、スコア・データ有無・注目要約・サンプル数・重みおよび拡張観察件数を値型として渡します。
        /// - Parameters:
        ///   - kind: 対象の解析系統。
        ///   - hasData: 標準指標側の有効データが存在するか。
        ///   - observationStabilityScore: 標準指標から算出した観察安定スコア（`0...100`）。
        ///   - sampleCount: 標準指標側の実測サンプル数。
        ///   - highlightSummaryKey: 注目トピックの要約ローカライズキーまたは表示文字列。
        ///   - attentionTopicCount: 注目・確認目安トピック件数。
        ///   - weight: 明示指定の重み（`nil` で既定重み）。
        ///   - hasExtendedDataOnly: 標準 PID 不在かつ拡張 `verified` データのみを保持する場合に `true`（標準安定指標の算出対象外）。
        ///   - extendedSampleCount: `sampleCount` とは独立して計上する拡張データの有効サンプル数。
        public init(
            kind: AnalysisHubSystemKind,
            hasData: Bool,
            observationStabilityScore: Double? = nil,
            sampleCount: Int = 0,
            highlightSummaryKey: String? = nil,
            attentionTopicCount: Int = 0,
            weight: Double? = nil,
            hasExtendedDataOnly: Bool = false,
            extendedSampleCount: Int = 0
        ) {
            self.kind = kind
            self.hasData = hasData
            self.observationStabilityScore = observationStabilityScore
            self.sampleCount = max(0, sampleCount)
            self.highlightSummaryKey = highlightSummaryKey
            self.attentionTopicCount = max(0, attentionTopicCount)
            self.weight = weight
            self.hasExtendedDataOnly = hasExtendedDataOnly
            self.extendedSampleCount = max(0, extendedSampleCount)
        }
    }

    /// 対象車両の全セッション総数（墓石除外済み）です。
    public let totalSessionCount: Int
    /// ローカル Raw ログ保持により解析対象となったセッション数です。
    public let analyzedSessionCount: Int
    /// クラウド等に保管され未ダウンロードのセッション数です。
    public let pendingDownloadSessionCount: Int
    /// 未ダウンロードセッションの推定データ容量（バイト）です。
    public let pendingDownloadEstimatedBytes: Int64
    /// 対象セッション群の合計走行距離（km）です。
    public let totalDistanceKilometers: Double
    /// 現在適用中の共通天候フィルタです。
    public let appliedWeatherFilter: AnalysisWeatherFilter
    /// 各系統の入力配列です。
    public let systemInputs: [SystemInput]
    /// 整備ケア目安の対象件数です。
    public let maintenanceCareItemCount: Int
    /// 設定目安に接近・到達した整備項目の件数です。
    public let maintenanceAttentionCount: Int

    /// 全体解析ハブ統合用の入力値を生成します。
    ///
    /// 責務: セッション件数・同期状況・合計距離・5 系統スコア・整備目安件数を不変入力として保持します。
    public init(
        totalSessionCount: Int,
        analyzedSessionCount: Int,
        pendingDownloadSessionCount: Int,
        pendingDownloadEstimatedBytes: Int64 = 0,
        totalDistanceKilometers: Double,
        appliedWeatherFilter: AnalysisWeatherFilter = .all,
        systemInputs: [SystemInput],
        maintenanceCareItemCount: Int = 0,
        maintenanceAttentionCount: Int = 0
    ) {
        self.totalSessionCount = max(0, totalSessionCount)
        self.analyzedSessionCount = max(0, analyzedSessionCount)
        self.pendingDownloadSessionCount = max(0, pendingDownloadSessionCount)
        self.pendingDownloadEstimatedBytes = max(0, pendingDownloadEstimatedBytes)
        self.totalDistanceKilometers = totalDistanceKilometers
        self.appliedWeatherFilter = appliedWeatherFilter
        self.systemInputs = systemInputs
        self.maintenanceCareItemCount = max(0, maintenanceCareItemCount)
        self.maintenanceAttentionCount = max(0, maintenanceAttentionCount)
    }
}
