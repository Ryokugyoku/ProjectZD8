import Foundation

/// セッション中の取得実績から誤報防止4条件ANDガード付きで実測レート低下・高負荷を判定するポリシーです。
nonisolated public struct AcquisitionLoadSummaryPolicy: Sendable {
    /// レート低下判定に必要な最小有効計測時間（秒）です（条件1）。
    public static let minimumValidElapsedSeconds: Double = 180.0
    /// レート低下判定に必要な最小完了バッチ件数です（条件2）。
    public static let minimumCompletedBatchCount: Int = 10
    /// 高頻度更新レート低下とみなすしきい値（Hz未満）です（条件3a）。
    public static let degradedHighRateThresholdHz: Double = 1.0
    /// 1周回所要時間の遅延とみなすしきい値（秒以上）です（条件3b）。
    public static let degradedRoundDurationThresholdSeconds: Double = 1.5
    /// 高負荷寄与とみなす有効PID総数のしきい値です（条件4b）。
    public static let elevatedActivePIDCountThreshold: Int = 25
    /// 高負荷寄与とみなす高頻度PID件数のしきい値です（条件4c）。
    public static let elevatedHighFrequencyPIDCountThreshold: Int = 8

    /// ポリシーを生成します。
    ///
    /// 責務: ステートレスな取得負荷サマリー判定ポリシーを生成します。
    public init() {}

    /// 完了バッチ統計とPID設定構成から取得負荷サマリーを評価します。
    ///
    /// 責務: `highFrequencyPIDCount == 0` の未計測ガードおよび誤報防止4条件ANDガードを適用して要約を構築します。
    /// - Parameters:
    ///   - validElapsedSeconds: 完了バッチの合計経過時間（秒）。
    ///   - completedBatchCount: 完了バッチ件数。
    ///   - hasExtendedHeaderPID: 拡張CANヘッダー付きPIDを含むかどうか。
    ///   - activePIDCount: 有効収集PID総数。
    ///   - highFrequencyPIDCount: 高頻度（`.high`）PID件数。
    ///   - isEstimatedFromRawLogs: Rawログからの事後推定サマリーかどうか。
    /// - Returns: 実測指標と高負荷判定フラグを含む `ConnectionSessionAcquisitionLoadSummary`。
    public func evaluate(
        validElapsedSeconds: Double,
        completedBatchCount: Int,
        hasExtendedHeaderPID: Bool,
        activePIDCount: Int,
        highFrequencyPIDCount: Int,
        isEstimatedFromRawLogs: Bool = false
    ) -> ConnectionSessionAcquisitionLoadSummary {
        let safeElapsed = validElapsedSeconds.isFinite ? max(0.0, validElapsedSeconds) : 0.0
        let safeBatchCount = max(0, completedBatchCount)
        let safeActiveCount = max(0, activePIDCount)
        let safeHighCount = max(0, highFrequencyPIDCount)

        let averageRoundDurationSeconds: Double? = safeBatchCount > 0
            ? safeElapsed / Double(safeBatchCount)
            : nil
        let effectiveStandardHighRateHz: Double? = (safeHighCount > 0 && safeBatchCount > 0 && safeElapsed > 0.0)
            ? Double(safeBatchCount) / safeElapsed
            : nil

        let isDegraded = isRateDegradedOrHighLoad(
            validElapsedSeconds: safeElapsed,
            completedBatchCount: safeBatchCount,
            averageRoundDurationSeconds: averageRoundDurationSeconds,
            effectiveStandardHighRateHz: effectiveStandardHighRateHz,
            hasExtendedHeaderPID: hasExtendedHeaderPID,
            activePIDCount: safeActiveCount,
            highFrequencyPIDCount: safeHighCount
        )

        return ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: safeElapsed,
            completedBatchCount: safeBatchCount,
            averageRoundDurationSeconds: averageRoundDurationSeconds,
            effectiveStandardHighRateHz: effectiveStandardHighRateHz,
            hasExtendedHeaderPID: hasExtendedHeaderPID,
            activePIDCount: safeActiveCount,
            highFrequencyPIDCount: safeHighCount,
            isRateDegradedOrHighLoad: isDegraded,
            isEstimatedFromRawLogs: isEstimatedFromRawLogs
        )
    }

    /// 誤報防止4条件のAND成立可否を判定します。
    ///
    /// 責務: 最小経過時間・最小標本数・レート/周回遅延・高負荷寄与の全4条件が揃った場合のみ `true` を返します。
    private func isRateDegradedOrHighLoad(
        validElapsedSeconds: Double,
        completedBatchCount: Int,
        averageRoundDurationSeconds: Double?,
        effectiveStandardHighRateHz: Double?,
        hasExtendedHeaderPID: Bool,
        activePIDCount: Int,
        highFrequencyPIDCount: Int
    ) -> Bool {
        guard validElapsedSeconds >= Self.minimumValidElapsedSeconds,
              completedBatchCount >= Self.minimumCompletedBatchCount else {
            return false
        }
        let isHighRateDegraded = effectiveStandardHighRateHz.map { $0 < Self.degradedHighRateThresholdHz } ?? false
        let isRoundDegraded = averageRoundDurationSeconds.map { $0 >= Self.degradedRoundDurationThresholdSeconds } ?? false
        guard isHighRateDegraded || isRoundDegraded else {
            return false
        }
        return hasExtendedHeaderPID
            || activePIDCount >= Self.elevatedActivePIDCountThreshold
            || highFrequencyPIDCount >= Self.elevatedHighFrequencyPIDCountThreshold
    }

    /// 永続化されたバッチ証拠配列とPID設定構成から取得負荷サマリーを評価します。
    ///
    /// 責務: `completionState == .completed` のバッチのみを積算し、共通評価ロジックへ委譲します。
    /// - Parameters:
    ///   - batches: セッションに紐づくバッチ証拠配列。
    ///   - hasExtendedHeaderPID: 拡張CANヘッダー付きPIDを含むかどうか。
    ///   - activePIDCount: 有効収集PID総数。
    ///   - highFrequencyPIDCount: 高頻度（`.high`）PID件数。
    ///   - isEstimatedFromRawLogs: Rawログからの事後推定サマリーかどうか。
    /// - Returns: 評価済みの `ConnectionSessionAcquisitionLoadSummary`。
    public func evaluate(
        batches: [AcquisitionBatchEvidence],
        hasExtendedHeaderPID: Bool,
        activePIDCount: Int,
        highFrequencyPIDCount: Int,
        isEstimatedFromRawLogs: Bool = false
    ) -> ConnectionSessionAcquisitionLoadSummary {
        var totalElapsed = 0.0
        var completedCount = 0
        for batch in batches where batch.completionState == .completed {
            guard let completedAt = batch.completedAt else { continue }
            totalElapsed += max(0.0, completedAt.timeIntervalSince(batch.startedAt))
            completedCount += 1
        }
        return evaluate(
            validElapsedSeconds: totalElapsed,
            completedBatchCount: completedCount,
            hasExtendedHeaderPID: hasExtendedHeaderPID,
            activePIDCount: activePIDCount,
            highFrequencyPIDCount: highFrequencyPIDCount,
            isEstimatedFromRawLogs: isEstimatedFromRawLogs
        )
    }
}
