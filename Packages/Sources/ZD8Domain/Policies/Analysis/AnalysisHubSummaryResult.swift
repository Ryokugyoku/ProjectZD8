import Foundation

/// 全体解析ハブ（#12）の統合指標および 5 系統サマリーカード出力モデルです。
nonisolated public struct AnalysisHubSummaryResult: Equatable, Sendable {
    /// 全体および系統別の観察安定傾向ラベル種別です。
    nonisolated public enum StabilityTrend: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
        /// 取得範囲内で基準近傍の安定推移が観測されています。
        case stable
        /// 一部指標で偏位または確認目安となる変化が観測されています。
        case attentionRecommended
        /// 解析可能な観測データが不足しています。
        case insufficientData

        /// 表示用のローカライズキーです。
        public var localizationKey: String {
            "analysis.hub.stability_trend.\(rawValue)"
        }
    }

    /// ハブの Bento カード 1 枚に対応する系統サマリーです。
    nonisolated public struct SystemCardSummary: Equatable, Identifiable, Sendable {
        /// 対象の解析系統です。
        public let kind: AnalysisHubSystemKind
        /// 当該系統に有効なデータが存在するかを示します。
        public let hasData: Bool
        /// クランプ済みの観察安定指標（`0...100`）です。データ不在時は `nil`。
        public let observationStabilityScore: Double?
        /// 系統別の安定傾向ラベルです。
        public let stabilityTrend: StabilityTrend
        /// 実測サンプル数です。
        public let sampleCount: Int
        /// 全体指標算出時に適用された重みです（非採用時は `0`）。
        public let weightUsed: Double
        /// 注目トピック要約のローカライズキーまたは文字列です。
        public let highlightSummaryKey: String?
        /// 注目・確認目安トピック件数です。
        public let attentionTopicCount: Int

        /// `Identifiable` が使用する系統識別子です。
        public var id: AnalysisHubSystemKind { kind }

        /// 系統別サマリーカード値を生成します。
        ///
        /// 責務: 1 系統分のカード描画用スコア・傾向・トピック要約・重みを保持します。
        public init(
            kind: AnalysisHubSystemKind,
            hasData: Bool,
            observationStabilityScore: Double?,
            stabilityTrend: StabilityTrend,
            sampleCount: Int,
            weightUsed: Double,
            highlightSummaryKey: String?,
            attentionTopicCount: Int
        ) {
            self.kind = kind
            self.hasData = hasData
            self.observationStabilityScore = observationStabilityScore
            self.stabilityTrend = stabilityTrend
            self.sampleCount = max(0, sampleCount)
            self.weightUsed = max(0, weightUsed)
            self.highlightSummaryKey = highlightSummaryKey
            self.attentionTopicCount = max(0, attentionTopicCount)
        }
    }

    /// 有効な系統群の加重平均で算出した全体観察安定指標（`0...100`）です。全系統データ不在時は `nil`。
    public let overallObservationStabilityScore: Double?
    /// 全体の安定傾向ラベル種別です。
    public let stabilityTrend: StabilityTrend
    /// 同期カバレッジ率（`analyzedSessionCount / totalSessionCount`、`0.0...1.0`）です。
    public let syncCoverageRate: Double
    /// 対象セッション総数です。
    public let totalSessionCount: Int
    /// 解析済みセッション数です。
    public let analyzedSessionCount: Int
    /// 未ダウンロードセッション数です。
    public let pendingDownloadSessionCount: Int
    /// 未ダウンロード推定容量（バイト）です。
    public let pendingDownloadEstimatedBytes: Int64
    /// 合計走行距離（km、0 以上の有限値）です。
    public let totalDistanceKilometers: Double
    /// 適用中の共通天候フィルタです。
    public let appliedWeatherFilter: AnalysisWeatherFilter
    /// 有効データが存在する系統数（`0...5`）です。
    public let activeSystemCount: Int
    /// 全系統合算の実測サンプル数です。
    public let totalSampleCount: Int
    /// 整備ケア目安件数です。
    public let maintenanceCareItemCount: Int
    /// 整備設定目安に接近・到達した件数です。
    public let maintenanceAttentionCount: Int
    /// 全系統合算の注目・要確認トピック件数です。
    public let totalAttentionTopicCount: Int
    /// 表示順固定の 5 系統サマリーカード配列です。
    public let systemCards: [SystemCardSummary]
    /// 全体観察安定指標の `ⓘ` 算出根拠記述子です。
    public let evidence: CalculationEvidenceDescriptor

    /// 全体解析ハブの統合結果を生成します。
    ///
    /// 責務: 全体観察安定指標・同期カバレッジ・5 系統カード・算出根拠を一括保持します。
    public init(
        overallObservationStabilityScore: Double?,
        stabilityTrend: StabilityTrend,
        syncCoverageRate: Double,
        totalSessionCount: Int,
        analyzedSessionCount: Int,
        pendingDownloadSessionCount: Int,
        pendingDownloadEstimatedBytes: Int64,
        totalDistanceKilometers: Double,
        appliedWeatherFilter: AnalysisWeatherFilter,
        activeSystemCount: Int,
        totalSampleCount: Int,
        maintenanceCareItemCount: Int,
        maintenanceAttentionCount: Int,
        totalAttentionTopicCount: Int,
        systemCards: [SystemCardSummary],
        evidence: CalculationEvidenceDescriptor
    ) {
        self.overallObservationStabilityScore = overallObservationStabilityScore
        self.stabilityTrend = stabilityTrend
        self.syncCoverageRate = min(max(syncCoverageRate, 0.0), 1.0)
        self.totalSessionCount = max(0, totalSessionCount)
        self.analyzedSessionCount = max(0, analyzedSessionCount)
        self.pendingDownloadSessionCount = max(0, pendingDownloadSessionCount)
        self.pendingDownloadEstimatedBytes = max(0, pendingDownloadEstimatedBytes)
        self.totalDistanceKilometers = totalDistanceKilometers.isFinite ? max(0.0, totalDistanceKilometers) : 0.0
        self.appliedWeatherFilter = appliedWeatherFilter
        self.activeSystemCount = max(0, activeSystemCount)
        self.totalSampleCount = max(0, totalSampleCount)
        self.maintenanceCareItemCount = max(0, maintenanceCareItemCount)
        self.maintenanceAttentionCount = max(0, maintenanceAttentionCount)
        self.totalAttentionTopicCount = max(0, totalAttentionTopicCount)
        self.systemCards = systemCards
        self.evidence = evidence
    }
}
