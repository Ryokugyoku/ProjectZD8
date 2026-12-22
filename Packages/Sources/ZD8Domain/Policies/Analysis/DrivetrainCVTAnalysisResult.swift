import Foundation

/// CVT モード解析における連続レシオ分布・張り付き・巡航回転数ドリフトの集計結果です。
nonisolated public struct DrivetrainCVTAnalysisResult: Equatable, Sendable {
    /// 定速巡航時の同一速度帯における回転数ドリフト観測値です。
    nonisolated public struct CruiseRPMDrift: Equatable, Sendable {
        /// 対象となった定速巡航速度帯の下限（km/h）です。
        public let speedBandLowerKmh: Double
        /// 対象となった定速巡航速度帯の上限（km/h）です。
        public let speedBandUpperKmh: Double
        /// 当該速度帯で観測された定速巡航ウィンドウ数です。
        public let sampleCount: Int
        /// 最新（または単一）セッションの当該速度帯における中央値回転数（rpm）です。
        public let currentMedianRPM: Double
        /// 過去参照セッションの当該速度帯における中央値回転数（rpm）です。過去データ不在時は `nil`。
        public let previousMedianRPM: Double?
        /// 過去参照セッションとの中央値回転数差（最新 - 過去、rpm）です。比較不可時は `nil`。
        public let previousComparisonDeltaRPM: Double?
        /// セッション内での後半と前半の回転数差（後半中央値 - 前半中央値、rpm）です。算出不可時は `nil`。
        public let intraSessionDeltaRPM: Double?
        /// セッション内の経時回転数傾き（rpm/h）です。算出不可時は `nil`。
        public let intraSessionSlopeRPMPerHour: Double?

        /// 定速巡航時回転数ドリフト観測値を生成します。
        ///
        /// 責務: 同一速度帯での前回比較およびセッション内経時変化の客観観測値を保持します。
        public init(
            speedBandLowerKmh: Double,
            speedBandUpperKmh: Double,
            sampleCount: Int,
            currentMedianRPM: Double,
            previousMedianRPM: Double? = nil,
            previousComparisonDeltaRPM: Double? = nil,
            intraSessionDeltaRPM: Double? = nil,
            intraSessionSlopeRPMPerHour: Double? = nil
        ) {
            self.speedBandLowerKmh = speedBandLowerKmh
            self.speedBandUpperKmh = speedBandUpperKmh
            self.sampleCount = max(0, sampleCount)
            self.currentMedianRPM = currentMedianRPM
            self.previousMedianRPM = previousMedianRPM
            self.previousComparisonDeltaRPM = previousComparisonDeltaRPM
            self.intraSessionDeltaRPM = intraSessionDeltaRPM
            self.intraSessionSlopeRPMPerHour = intraSessionSlopeRPMPerHour
        }
    }

    /// 連続レシオとして用いた比の単位種別です。
    nonisolated public enum RatioUnitKind: String, Codable, Equatable, Sendable {
        /// 1000 rpm あたりの車速（km/h per 1000rpm）です。
        case speedPer1000RPM
        /// ファイナル比とタイヤ外周長から換算した総変速比です。
        case effectiveTransmissionRatio
    }

    /// 連続レシオの最小値です。
    public let minimumRatio: Double
    /// 連続レシオの最大値です。
    public let maximumRatio: Double
    /// 連続レシオの中央値です。
    public let medianRatio: Double
    /// 連続レシオ値の単位種別です。
    public let ratioUnitKind: RatioUnitKind
    /// 一定レシオ帯へ長時間連続滞留した時間割合（0.0...1.0）です。
    public let ratioStickingRatio: Double
    /// 一定レシオ帯へ長時間連続滞留した累積時間（秒）です。
    public let ratioStickingDurationSeconds: Double
    /// 定速巡航時の同一速度帯における回転数ドリフト観測値です。該当巡航帯が不足する場合は `nil`。
    public let cruiseRPMDrift: CruiseRPMDrift?
    /// 算出根拠インスペクター用の詳細記述です。
    public let evidence: CalculationEvidenceDescriptor

    /// CVT 解析結果を生成します。
    ///
    /// 責務: 連続レシオ範囲・張り付き比率・巡航回転数ドリフトおよび算出根拠を保持します。
    /// - Parameters:
    ///   - minimumRatio: 最小レシオ値。
    ///   - maximumRatio: 最大レシオ値。
    ///   - medianRatio: 中央値レシオ値。
    ///   - ratioUnitKind: レシオ値の単位種別。
    ///   - ratioStickingRatio: レシオ張り付き時間比率（0.0...1.0）。
    ///   - ratioStickingDurationSeconds: レシオ張り付き累積時間（秒）。
    ///   - cruiseRPMDrift: 定速巡航時の回転数ドリフト観測値。
    ///   - evidence: 算出根拠記述。
    public init(
        minimumRatio: Double,
        maximumRatio: Double,
        medianRatio: Double,
        ratioUnitKind: RatioUnitKind,
        ratioStickingRatio: Double,
        ratioStickingDurationSeconds: Double,
        cruiseRPMDrift: CruiseRPMDrift?,
        evidence: CalculationEvidenceDescriptor
    ) {
        self.minimumRatio = minimumRatio
        self.maximumRatio = maximumRatio
        self.medianRatio = medianRatio
        self.ratioUnitKind = ratioUnitKind
        self.ratioStickingRatio = min(max(0, ratioStickingRatio), 1)
        self.ratioStickingDurationSeconds = max(0, ratioStickingDurationSeconds)
        self.cruiseRPMDrift = cruiseRPMDrift
        self.evidence = evidence
    }
}
