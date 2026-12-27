import Foundation

/// テレメトリのサンプリング周期差に適応して途絶上限と結合許容窓を算出するドメインポリシーです。
nonisolated public enum AdaptiveTelemetryGapPolicy: Sendable {
    /// 指標の物理応答特性に応じた適応プロファイルです。
    nonisolated public enum Profile: String, Sendable, Equatable {
        /// 油温・水温・状態値などの低頻度・緩慢変化プロファイルです。
        case slowThermalOrState
        /// 回転数・車速・舵角・ブレーキなどの高頻度制御プロファイルです。
        case highFrequencyControl
    }

    /// 単一サンプリング列に対するギャップ評価結果です。
    nonisolated public struct Evaluation: Sendable, Equatable {
        /// 有効間隔（`dt > 0`）の実測中央値（秒）です。算出不能時は `nil` です。
        public let medianGapSeconds: TimeInterval?
        /// 有効間隔（`dt > 0`）の 95 パーセンタイル（秒）です。算出不能時は `nil` です。
        public let p95GapSeconds: TimeInterval?
        /// 通信途絶とみなさず時間積分へ算入する最大許容ギャップ（秒）です。
        public let maxGapSeconds: TimeInterval
        /// 評価に適用したプロファイルです。
        public let profile: Profile
        /// 実測中央サンプリング間隔に基づく補間限界の日本語注記です。
        public let samplingNote: String?

        /// ギャップ評価結果を生成します。
        ///
        /// 責務: 実測ギャップ統計・適応途絶上限・補間限界注記を不変値として保持します。
        /// - Parameters:
        ///   - medianGapSeconds: 有効間隔の実測中央値（秒）。
        ///   - p95GapSeconds: 有効間隔の 95 パーセンタイル（秒）。
        ///   - maxGapSeconds: 適用された最大許容ギャップ（秒）。
        ///   - profile: 適用プロファイル。
        ///   - samplingNote: 補間限界注記（任意）。
        public init(
            medianGapSeconds: TimeInterval?,
            p95GapSeconds: TimeInterval?,
            maxGapSeconds: TimeInterval,
            profile: Profile,
            samplingNote: String?
        ) {
            self.medianGapSeconds = medianGapSeconds
            self.p95GapSeconds = p95GapSeconds
            self.maxGapSeconds = maxGapSeconds
            self.profile = profile
            self.samplingNote = samplingNote
        }
    }

    /// タイムスタンプ配列から実測ギャップ統計と適応途絶上限を評価します。
    ///
    /// 責務: 単一セッション配列を `evaluateSessions(sessionTimestamps:profile:)` へ委譲し、実測ギャップ統計と適応途絶上限を返します。
    /// - Parameters:
    ///   - timestamps: 評価対象の観測時刻配列。
    ///   - profile: 指標種別に応じたプロファイル。
    /// - Returns: ギャップ統計と適用上限を含む評価結果。
    public static func evaluate(
        timestamps: [Date],
        profile: Profile
    ) -> Evaluation {
        evaluateSessions(sessionTimestamps: [timestamps], profile: profile)
    }

    /// 複数セッションのタイムスタンプ配列群からセッション跨ぎ空白を除外してギャップ統計と適応途絶上限を評価します。
    ///
    /// 責務: 各セッション配列内で個別に正間隔を抽出し、全セッションの正間隔をプールして中央値・p95・適応途絶上限・注記を算出します。
    /// - Parameters:
    ///   - sessionTimestamps: セッション単位に分割された観測時刻配列の配列。
    ///   - profile: 指標種別に応じたプロファイル。
    /// - Returns: セッション間空白を混入させないギャップ統計と適用上限を含む評価結果。
    public static func evaluateSessions(
        sessionTimestamps: [[Date]],
        profile: Profile
    ) -> Evaluation {
        let sortedGaps = sessionTimestamps
            .flatMap { extractPositiveSortedGaps(from: $0) }
            .sorted()
        guard !sortedGaps.isEmpty else {
            return Evaluation(
                medianGapSeconds: nil,
                p95GapSeconds: nil,
                maxGapSeconds: defaultMaxGapSeconds(for: profile),
                profile: profile,
                samplingNote: nil
            )
        }
        let medianGap = sortedGaps[sortedGaps.count / 2]
        let p95Index = min(
            sortedGaps.count - 1,
            Int((Double(sortedGaps.count - 1) * 0.95).rounded())
        )
        let p95Gap = sortedGaps[p95Index]
        let maxGap = computeMaxGapSeconds(medianGap: medianGap, profile: profile)
        let note = formatSamplingNote(medianGap: medianGap)
        return Evaluation(
            medianGapSeconds: medianGap,
            p95GapSeconds: p95Gap,
            maxGapSeconds: maxGap,
            profile: profile,
            samplingNote: note
        )
    }

    /// 異密度シグナル結合に用いる最近傍許容窓（秒）を解決します。
    ///
    /// 責務: 密側の実測 p95 間隔が 2.5 秒を超える場合のみ上限 4.5 秒まで許容窓を拡大し、それ以外は既定窓を返します。
    /// - Parameters:
    ///   - denseP95GapSeconds: 密側シグナルの 95 パーセンタイル間隔（秒）。
    ///   - defaultWindowSeconds: 通常時の既定許容窓（秒）。既定は `2.5` 秒。
    /// - Returns: 結合に採用する許容窓（秒）。
    public static func resolveJoinToleranceSeconds(
        denseP95GapSeconds: TimeInterval?,
        defaultWindowSeconds: TimeInterval = 2.5
    ) -> TimeInterval {
        let safeDefault = (defaultWindowSeconds.isFinite && defaultWindowSeconds > 0)
            ? defaultWindowSeconds
            : 2.5
        guard let denseP95GapSeconds, denseP95GapSeconds.isFinite, denseP95GapSeconds > 2.5 else {
            return safeDefault
        }
        return min(max(denseP95GapSeconds * 1.2, 2.5), 4.5)
    }

    /// 通信途絶区間を 0 秒として除外した各サンプルの代表滞在秒数列と評価結果を返します。
    ///
    /// 責務: 適応途絶上限を超える空白・非正間隔・末尾要素を 0.0 秒とし、滞在時間の過小・過大評価を防ぎます。
    /// - Parameters:
    ///   - timestamps: 時系列順の観測時刻配列。
    ///   - profile: 指標種別に応じたプロファイル。
    /// - Returns: 各インデックスの信頼滞在秒数列とギャップ評価結果の組。
    public static func reliableDurations(
        timestamps: [Date],
        profile: Profile
    ) -> (durations: [TimeInterval], evaluation: Evaluation) {
        let evaluation = evaluate(timestamps: timestamps, profile: profile)
        guard timestamps.count >= 2, evaluation.medianGapSeconds != nil else {
            return (Array(repeating: 0.0, count: timestamps.count), evaluation)
        }
        let durations = (0..<timestamps.count).map { index in
            reliableInterval(at: index, in: timestamps, maxGapSeconds: evaluation.maxGapSeconds)
        }
        return (durations, evaluation)
    }

    /// チャート描画時にセグメントを切断するギャップしきい値（秒）を返します。
    ///
    /// 責務: 実測中央サンプリング間隔の 3.5 倍と下限 10.0 秒の大きい方を描画切断しきい値として返します。
    /// - Parameter medianGapSeconds: 実測中央サンプリング間隔（秒）。
    /// - Returns: 線分切断判定に用いるギャップ秒数。
    public static func chartBreakGapSeconds(medianGapSeconds: TimeInterval?) -> TimeInterval {
        let safeMedian: TimeInterval
        if let medianGapSeconds, medianGapSeconds.isFinite, medianGapSeconds > 0 {
            safeMedian = medianGapSeconds
        } else {
            safeMedian = 0.0
        }
        return max(safeMedian * 3.5, 10.0)
    }

    /// 中央間隔から安全表現準拠の補間限界注記を整形します。
    ///
    /// 責務: 極短間隔（0.1 秒未満）の `"約 0.0 秒"` 表記を回避し、視認可能なサンプリング間隔注記を返します。
    private static func formatSamplingNote(medianGap: TimeInterval) -> String {
        if medianGap < 0.1 {
            return "実測中央サンプリング間隔 0.1 秒未満に基づく補間限界あり"
        }
        return String(format: "実測中央サンプリング間隔 約 %.1f 秒に基づく補間限界あり", medianGap)
    }

    /// 有限タイムスタンプを昇順整列し、正の隣接時間差を昇順で返します。
    ///
    /// 責務: 非有限値・重複時刻を除外した決定論的ギャップ配列を構築します。
    private static func extractPositiveSortedGaps(from timestamps: [Date]) -> [TimeInterval] {
        let validDates = timestamps
            .filter { $0.timeIntervalSinceReferenceDate.isFinite }
            .sorted()
        guard validDates.count >= 2 else { return [] }
        return zip(validDates, validDates.dropFirst())
            .map { $1.timeIntervalSince($0) }
            .filter { $0.isFinite && $0 > 0 }
            .sorted()
    }

    /// プロファイルごとの既定途絶上限（サンプル不足時）を返します。
    ///
    /// 責務: 0 点・1 点・同一時刻列時のフォールバック途絶上限を定義します。
    private static func defaultMaxGapSeconds(for profile: Profile) -> TimeInterval {
        switch profile {
        case .slowThermalOrState:
            return 5.0
        case .highFrequencyControl:
            return 8.0
        }
    }

    /// 中央間隔とプロファイルから適応途絶上限を算出します。
    ///
    /// 責務: 低頻度指標は最大 90 秒、高頻度指標は最大 15 秒の範囲で適応上限を計算します。
    private static func computeMaxGapSeconds(
        medianGap: TimeInterval,
        profile: Profile
    ) -> TimeInterval {
        switch profile {
        case .slowThermalOrState:
            return min(max(medianGap * 2.5, 5.0), 90.0)
        case .highFrequencyControl:
            return min(max(medianGap * 3.5, 8.0), 15.0)
        }
    }

    /// 指定インデックスの次サンプルまでの信頼区間秒数を返します。
    ///
    /// 責務: 末尾・非有限・非正間隔・途絶上限超過を 0.0 秒として除外します。
    private static func reliableInterval(
        at index: Int,
        in timestamps: [Date],
        maxGapSeconds: TimeInterval
    ) -> TimeInterval {
        guard index + 1 < timestamps.count else { return 0.0 }
        let start = timestamps[index]
        let end = timestamps[index + 1]
        guard start.timeIntervalSinceReferenceDate.isFinite,
              end.timeIntervalSinceReferenceDate.isFinite else {
            return 0.0
        }
        let dt = end.timeIntervalSince(start)
        return (dt.isFinite && dt > 0 && dt <= maxGapSeconds) ? dt : 0.0
    }
}
