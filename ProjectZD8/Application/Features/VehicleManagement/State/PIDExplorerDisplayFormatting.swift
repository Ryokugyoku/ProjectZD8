import Foundation
import ZD8Domain

/// 独自 PID 探索画面（iOS / macOS 共通）の取得頻度ラベル、信頼性配色トーン、統計要約を整形する純粋プレゼンテーション型です。
nonisolated enum PIDExplorerDisplayFormatting {
    /// 信頼性評価の視覚的強調トーンです。
    nonisolated enum ReliabilityTone: String, Equatable, Hashable, Sendable {
        /// 高信頼を示す緑トーンです。
        case healthyGreen
        /// 中信頼を示すシアントーンです。
        case accentCyan
        /// 低信頼・要注意を示すオレンジトーンです。
        case warningOrange
        /// 判定不能・データ不足を示すニュートラルトーンです。
        case neutral
    }

    /// 信頼性スコアカードおよび一覧表示向けの整形済み統計要約です。
    nonisolated struct ReliabilityMetricsSummary: Equatable, Sendable {
        /// 0〜100 にクランプした整数パーセント表記（例: `"87%"`）です。
        let scorePercentText: String
        /// 0〜100 にクランプした失敗率パーセント表記（例: `"13%"`）です。
        let failurePercentText: String
        /// 0 以上に正規化した観測サンプル総数です。
        let totalSampleCount: Int
        /// 0 以上に正規化した独立報告者数です。
        let uniqueReporterCount: Int
        /// 0 以上に正規化した基準器裏取り件数です。
        let referenceVerifiedCount: Int
        /// 確信度グレードに対応するローカライズキーです。
        let gradeKey: String
        /// 確信度グレードに対応する配色トーンです。
        let tone: ReliabilityTone
        /// 統計要約行のローカライズ書式キーです。
        let metricsFormatKey: String
    }

    /// 統計要約行のローカライズ書式キーです。
    static let reliabilityMetricsFormatKey = "pid_explorer.reliability.metrics_summary %lld %lld %@ %lld"

    /// 取得頻度階層に対応するローカライズキーを返します。
    ///
    /// 責務: `OBDPIDPollingTier` の各段階を iOS / macOS 共通の表示用キーへ変換します。
    static func pollingTierTitleKey(for tier: OBDPIDPollingTier) -> String {
        switch tier {
        case .high: "pid_explorer.polling_tier.high"
        case .normal: "pid_explorer.polling_tier.normal"
        case .low: "pid_explorer.polling_tier.low"
        }
    }

    /// 信頼性評価グレードに対応するローカライズキーを返します。
    ///
    /// 責務: `PIDReliabilityGrade` の各段階を信頼性バッジ用の文言キーへ変換します。
    static func reliabilityGradeKey(for grade: PIDReliabilityGrade) -> String {
        switch grade {
        case .insufficient: "pid_explorer.reliability_grade.insufficient"
        case .low: "pid_explorer.reliability_grade.low"
        case .medium: "pid_explorer.reliability_grade.medium"
        case .high: "pid_explorer.reliability_grade.high"
        }
    }

    /// 信頼性評価グレードに対応する意味的配色トーンを返します。
    ///
    /// 責務: 高信頼は緑、中信頼はシアン、低信頼はオレンジ、不足はニュートラルへ統一割り当てします。
    static func reliabilityGradeTone(for grade: PIDReliabilityGrade) -> ReliabilityTone {
        switch grade {
        case .high: .healthyGreen
        case .medium: .accentCyan
        case .low: .warningOrange
        case .insufficient: .neutral
        }
    }

    /// 信頼性スコアからパーセント表記・件数・グレードキー・配色トーンを含む統計要約を構築します。
    ///
    /// 責務: 割合の `0...100%` クランプと件数の非負正規化を行い、UI 表示用の一貫した要約モデルを返します。
    static func reliabilityMetricsSummary(for score: PIDReliabilityScore) -> ReliabilityMetricsSummary {
        ReliabilityMetricsSummary(
            scorePercentText: "\(clampedPercent(from: score.normalizedScore))%",
            failurePercentText: "\(clampedPercent(from: score.failureRate))%",
            totalSampleCount: max(0, score.totalObservedSampleCount),
            uniqueReporterCount: max(0, score.uniqueReporterCount),
            referenceVerifiedCount: max(0, score.referenceMeterVerifiedCount),
            gradeKey: reliabilityGradeKey(for: score.grade),
            tone: reliabilityGradeTone(for: score.grade),
            metricsFormatKey: reliabilityMetricsFormatKey
        )
    }

    /// `0.0...1.0` 比率を四捨五入し、`0...100` の整数パーセント値へクランプします。
    ///
    /// 責務: 非有限値や範囲外数値が入力されても安全なパーセント整数へ正規化します。
    private static func clampedPercent(from ratio: Double) -> Int {
        guard ratio.isFinite else { return 0 }
        return min(100, max(0, Int((ratio * 100).rounded())))
    }
}
