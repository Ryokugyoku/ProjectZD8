import Foundation

/// 有段トランスミッションとして解析したギア段滞在・シフト頻度の集計結果です。
nonisolated public struct DrivetrainSteppedAnalysisResult: Equatable, Sendable {
    /// ギア段割り当ての基準種別です。
    nonisolated public enum RatioSource: String, Codable, Equatable, Sendable {
        /// ユーザー設定の理論ギア比・ファイナル比・タイヤ外周長を用いた最近傍マッチングです。
        case configuredGearRatios
        /// 速度/回転数比の分布ピークに基づく自動クラスタ順位です。
        case clusteredPeaks
    }

    /// ギア段ごとの滞在・回転数サマリー配列（段数昇順）です。
    public let gearSummaries: [DrivetrainGearSummary]
    /// 検出された確定シフト回数です。
    public let totalShiftCount: Int
    /// 有効走行 1 分あたりのシフト回数です。有効走行時間が 0 以下の場合は `nil`。
    public let shiftsPerMinute: Double?
    /// ギア段割り当てに使用した比の基準種別です。
    public let ratioSource: RatioSource
    /// 算出根拠インスペクター用の詳細記述です。
    public let evidence: CalculationEvidenceDescriptor

    /// 有段トランスミッション解析結果を生成します。
    ///
    /// 責務: ギア段別サマリー・シフト回数・比ソース・算出根拠をまとめて保持します。
    /// - Parameters:
    ///   - gearSummaries: ギア段ごとのサマリー配列。
    ///   - totalShiftCount: 確定シフト回数。
    ///   - shiftsPerMinute: 1 分あたりシフト回数。
    ///   - ratioSource: ギア段判定の基準種別。
    ///   - evidence: 算出根拠記述。
    public init(
        gearSummaries: [DrivetrainGearSummary],
        totalShiftCount: Int,
        shiftsPerMinute: Double?,
        ratioSource: RatioSource,
        evidence: CalculationEvidenceDescriptor
    ) {
        self.gearSummaries = gearSummaries
        self.totalShiftCount = max(0, totalShiftCount)
        self.shiftsPerMinute = shiftsPerMinute
        self.ratioSource = ratioSource
        self.evidence = evidence
    }
}
