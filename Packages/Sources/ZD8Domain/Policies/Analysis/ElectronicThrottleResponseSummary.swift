import Foundation

/// アクセルペダル開度に対する電子制御スロットル追従応答の解析結果です。
nonisolated public struct ElectronicThrottleResponseSummary: Equatable, Sendable {
    /// アクセル踏み込み入力変化に対するスロットル追従遅延の平均（秒）です。ステップイベント未検出時は `nil`。
    public let averageResponseLagSeconds: Double?
    /// アクセル開度に対するスロットル開度の追従比（中央値）です。
    public let medianThrottleToPedalRatio: Double
    /// 観測された最大アクセルペダル開度（%）です。
    public let peakPedalPercent: Double
    /// 観測された最大スロットル開度（%）です。
    public let peakThrottlePercent: Double
    /// 追従遅延計測に用いたアクセル踏み込みステップの検出回数です。
    public let stepEventCount: Int
    /// 対応付けられたペダル／スロットル有効サンプル組の件数です。
    public let sampleCount: Int
    /// 算出根拠インスペクター用の詳細記述です。
    public let evidence: CalculationEvidenceDescriptor

    /// 電スロ追従応答の解析結果を生成します。
    ///
    /// 責務: 追従遅延・追従比・ピーク開度および算出根拠をまとめて保持します。
    /// - Parameters:
    ///   - averageResponseLagSeconds: 平均追従遅延（秒）。
    ///   - medianThrottleToPedalRatio: 追従比（中央値）。
    ///   - peakPedalPercent: 最大ペダル開度（%）。
    ///   - peakThrottlePercent: 最大スロットル開度（%）。
    ///   - stepEventCount: 検出ステップ回数。
    ///   - sampleCount: 有効対応ペア件数。
    ///   - evidence: 算出根拠記述。
    public init(
        averageResponseLagSeconds: Double?,
        medianThrottleToPedalRatio: Double,
        peakPedalPercent: Double,
        peakThrottlePercent: Double,
        stepEventCount: Int,
        sampleCount: Int,
        evidence: CalculationEvidenceDescriptor
    ) {
        self.averageResponseLagSeconds = averageResponseLagSeconds
        self.medianThrottleToPedalRatio = medianThrottleToPedalRatio
        self.peakPedalPercent = peakPedalPercent
        self.peakThrottlePercent = peakThrottlePercent
        self.stepEventCount = max(0, stepEventCount)
        self.sampleCount = max(0, sampleCount)
        self.evidence = evidence
    }
}
