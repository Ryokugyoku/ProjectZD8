import Foundation

/// 匿名コミュニティ報告から閉形式で信頼性スコアおよび確信度グレードを算出する純粋ポリシーです。
nonisolated public struct PIDReliabilityScoringPolicy: Sendable {
    /// 報告日時の未来側時計ズレとして許容する最大秒数（+24時間）です。
    public static let futureSkewToleranceSeconds: TimeInterval = 86_400
    /// 集計対象とする過去遡及ウィンドウ（365日）です。
    public static let maxLookbackWindowSeconds: TimeInterval = 365 * 86_400
    /// `.insufficient` を抜けるために必要な最小独立報告者数です。
    public static let minimumIndependentReporters = 3
    /// `.low` と判定するスコア下限閾値です。
    public static let lowScoreThreshold = 0.60
    /// `.low` と判定する失敗率上限閾値です。
    public static let lowFailureRateThreshold = 0.25
    /// `.high` と判定するスコア下限閾値です。
    public static let highScoreThreshold = 0.85
    /// `.high` と判定する失敗率上限閾値です。
    public static let highFailureRateThreshold = 0.10
    /// `.high` と判定するために必要な `.successValid` 参照器確認の最小件数です。
    public static let minimumReferenceVerifiedCountForHigh = 1

    /// 信頼性スコア算出ポリシーを生成します。
    ///
    /// 責務: ステートレスな信頼性スコア評価ポリシーを初期化します。
    public init() {}

    /// 報告シグナル群を対象数式ダイジェスト単位で重複排除・検証し、信頼性スコアを算出します。
    ///
    /// 責務: 数式一致・過去365日〜未来+24時間フィルタ・報告者別最新1件採用・閉形式重み付け集計・MECEグレード判定を行います。
    /// - Parameters:
    ///   - signals: 評価対象の報告シグナル配列。
    ///   - targetFormulaDigest: 集計対象とする変換数式の正規化ダイジェスト。
    ///   - referenceNow: 未来日時・遡及ウィンドウ判定に用いる基準時刻。
    /// - Returns: 集計された `PIDReliabilityScore`。
    public func evaluate(
        signals: [PIDReliabilitySignal],
        targetFormulaDigest: String,
        referenceNow: Date = Date()
    ) -> PIDReliabilityScore {
        let filtered = filterValidSignals(
            signals,
            targetFormulaDigest: targetFormulaDigest,
            referenceNow: referenceNow
        )
        let deduplicated = deduplicateLatestPerReporter(filtered)

        guard !deduplicated.isEmpty else {
            return PIDReliabilityScore(
                targetFormulaDigest: targetFormulaDigest,
                normalizedScore: 0.0,
                failureRate: 1.0,
                uniqueReporterCount: 0,
                referenceMeterVerifiedCount: 0,
                totalObservedSampleCount: 0,
                grade: .insufficient,
                evaluatedAt: referenceNow
            )
        }

        return computeScore(
            from: deduplicated,
            targetFormulaDigest: targetFormulaDigest,
            referenceNow: referenceNow
        )
    }

    /// 対象数式一致・非空指紋・日時有効範囲（`now - 365d ... now + 24h`）を満たす報告のみを抽出します。
    ///
    /// 責務: 旧版数式・空指紋・未来+24時間超過（C-5）・期限切れの報告を集計対象から除外します。
    private func filterValidSignals(
        _ signals: [PIDReliabilitySignal],
        targetFormulaDigest: String,
        referenceNow: Date
    ) -> [PIDReliabilitySignal] {
        let normalizedTarget = targetFormulaDigest.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedTarget.isEmpty else { return [] }

        let earliestAllowed = referenceNow.addingTimeInterval(-Self.maxLookbackWindowSeconds)
        let latestAllowed = referenceNow.addingTimeInterval(Self.futureSkewToleranceSeconds)

        return signals.filter { signal in
            let hasValidDigest = signal.reportedFormulaDigest == normalizedTarget
            let hasValidReporter = !signal.reporterFingerprint
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .isEmpty
            let isWithinWindow = signal.reportedAt >= earliestAllowed
                && signal.reportedAt <= latestAllowed
            return hasValidDigest && hasValidReporter && isWithinWindow
        }
    }

    /// 同一 `reporterFingerprint` の複数報告から最新の1件のみを残します。
    ///
    /// 責務: 1報告者1票原則を強制し、同一日時はサンプル数・結果文字順で決定的にタイブレークします。
    private func deduplicateLatestPerReporter(
        _ signals: [PIDReliabilitySignal]
    ) -> [PIDReliabilitySignal] {
        var latestByReporter: [String: PIDReliabilitySignal] = [:]
        for signal in signals {
            if let existing = latestByReporter[signal.reporterFingerprint] {
                if isPreferredSignal(signal, over: existing) {
                    latestByReporter[signal.reporterFingerprint] = signal
                }
            } else {
                latestByReporter[signal.reporterFingerprint] = signal
            }
        }
        return latestByReporter
            .sorted { $0.key < $1.key }
            .map(\.value)
    }

    /// 重複排除時に新規候補を既存報告より優先すべきか判定します。
    ///
    /// 責務: `reportedAt` 新しい順、同率時は `observedSampleCount` 大、さらに同率時は `outcome.rawValue` 昇順で比較します。
    private func isPreferredSignal(
        _ candidate: PIDReliabilitySignal,
        over current: PIDReliabilitySignal
    ) -> Bool {
        if candidate.reportedAt != current.reportedAt {
            return candidate.reportedAt > current.reportedAt
        }
        if candidate.observedSampleCount != current.observedSampleCount {
            return candidate.observedSampleCount > current.observedSampleCount
        }
        return candidate.outcome.rawValue < current.outcome.rawValue
    }

    /// 重複排除済み有効報告から閉形式スコアと MECE グレードを計算します。
    ///
    /// 責務: 重み付け和・失敗率・`.successValid` 限定参照器確認件数（C-1）を算出し最終結果を構築します。
    private func computeScore(
        from signals: [PIDReliabilitySignal],
        targetFormulaDigest: String,
        referenceNow: Date
    ) -> PIDReliabilityScore {
        var totalWeight = 0.0
        var weightedScoreSum = 0.0
        var failureCount = 0
        var referenceVerifiedCount = 0
        var totalSampleCount = 0

        for signal in signals {
            let clampedSamples = max(0, signal.observedSampleCount)
            totalSampleCount += clampedSamples

            let weight = reportWeight(
                hasReferenceVerification: signal.hasReferenceMeterVerification,
                observedSampleCount: clampedSamples
            )
            totalWeight += weight
            weightedScoreSum += weight * signal.outcome.scoreSign

            if signal.outcome == .successValid {
                if signal.hasReferenceMeterVerification {
                    referenceVerifiedCount += 1
                }
            } else {
                failureCount += 1
            }
        }

        let rawNormalized = totalWeight > 0 ? weightedScoreSum / totalWeight : 0.0
        let normalizedScore = min(1.0, max(0.0, rawNormalized))
        let failureRate = Double(failureCount) / Double(signals.count)
        let grade = determineGrade(
            uniqueReporterCount: signals.count,
            normalizedScore: normalizedScore,
            failureRate: failureRate,
            referenceMeterVerifiedCount: referenceVerifiedCount
        )

        return PIDReliabilityScore(
            targetFormulaDigest: targetFormulaDigest,
            normalizedScore: normalizedScore,
            failureRate: failureRate,
            uniqueReporterCount: signals.count,
            referenceMeterVerifiedCount: referenceVerifiedCount,
            totalObservedSampleCount: totalSampleCount,
            grade: grade,
            evaluatedAt: referenceNow
        )
    }

    /// 1件の報告に与える重み `(1 + bonus) * clamp(samples / 10, 0.1, 1.0)` を計算します。
    ///
    /// 責務: 参照器ボーナスとサンプル数係数を組み合わせた閉形式重みを返します。
    private func reportWeight(
        hasReferenceVerification: Bool,
        observedSampleCount: Int
    ) -> Double {
        let referenceBonus = hasReferenceVerification ? 1.0 : 0.0
        let sampleFactor = max(0.1, min(1.0, Double(observedSampleCount) / 10.0))
        return (1.0 + referenceBonus) * sampleFactor
    }

    /// C-1 確定表に基づき MECE 優先順で確信度グレードを判定します。
    ///
    /// 責務: `.insufficient` → `.low` → `.high` → `.medium` の完全排他ルールでグレードを決定します。
    private func determineGrade(
        uniqueReporterCount: Int,
        normalizedScore: Double,
        failureRate: Double,
        referenceMeterVerifiedCount: Int
    ) -> PIDReliabilityGrade {
        if uniqueReporterCount < Self.minimumIndependentReporters {
            return .insufficient
        }
        if normalizedScore < Self.lowScoreThreshold || failureRate > Self.lowFailureRateThreshold {
            return .low
        }
        let meetsHighScore = normalizedScore >= Self.highScoreThreshold
        let meetsHighFailure = failureRate <= Self.highFailureRateThreshold
        let meetsReferenceCount = referenceMeterVerifiedCount >= Self.minimumReferenceVerifiedCountForHigh
        if meetsHighScore && meetsHighFailure && meetsReferenceCount {
            return .high
        }
        return .medium
    }
}
