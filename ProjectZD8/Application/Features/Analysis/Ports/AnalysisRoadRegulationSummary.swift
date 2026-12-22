import Foundation
import ZD8Domain

/// 複数セッションを横断集計した交通規制順守サマリーです。
nonisolated struct AnalysisRoadRegulationSummary: Equatable, Sendable {
    /// 空の初期サマリーです。
    static let empty = AnalysisRoadRegulationSummary(
        hasActiveDatasets: false,
        evaluatedSessionCount: 0,
        excludedRemovedSessionCount: 0,
        noTrackSessionCount: 0,
        noRegulationDataSessionCount: 0,
        speedLimitTotalCount: 0,
        speedLimitCompliantCount: 0,
        speedLimitExceededCount: 0,
        stopTotalCount: 0,
        stopCompliantCount: 0,
        stopNotStoppedCount: 0,
        oneWayTotalCount: 0,
        oneWayCompliantCount: 0,
        oneWayPossibleIssueCount: 0,
        slowDownTotalCount: 0,
        sessionSummariesByID: [:]
    )

    /// 有効な交通規制データセットが 1 件以上取り込まれているかを示します。
    let hasActiveDatasets: Bool
    /// 交通規制照合が完了したセッション数です。
    let evaluatedSessionCount: Int
    /// `.removed`（車速 Raw 不在）により集計から除外されたセッション数です。
    let excludedRemovedSessionCount: Int
    /// 位置軌跡がないため照合対象外となったセッション数です。
    let noTrackSessionCount: Int
    /// 有効規制データの範囲外等により照合データなしとなったセッション数です。
    let noRegulationDataSessionCount: Int
    /// 最高速度判定の総数です。
    let speedLimitTotalCount: Int
    /// 最高速度の制限内件数です。
    let speedLimitCompliantCount: Int
    /// 最高速度の超過件数です。
    let speedLimitExceededCount: Int
    /// 一時停止判定の総数です。
    let stopTotalCount: Int
    /// 一時停止の停止件数です。
    let stopCompliantCount: Int
    /// 一時停止の未停止件数です。
    let stopNotStoppedCount: Int
    /// 一方通行判定の総数です。
    let oneWayTotalCount: Int
    /// 一方通行の順行件数です。
    let oneWayCompliantCount: Int
    /// 一方通行の逆走可能性件数です。
    let oneWayPossibleIssueCount: Int
    /// 徐行区間の判定総数です。
    let slowDownTotalCount: Int
    /// セッション単位のサマリー辞書です（共通フィルタ再集計用）。
    let sessionSummariesByID: [ConnectionSessionID: AnalysisRoadRegulationSessionSummary]

    /// 最高速度の順守率（0.0...1.0）です。有効判定 0 件時は `nil`。
    var speedLimitComplianceRate: Double? {
        let denominator = speedLimitCompliantCount + speedLimitExceededCount
        guard denominator > 0 else { return nil }
        return Double(speedLimitCompliantCount) / Double(denominator)
    }

    /// 一時停止の順守率（0.0...1.0）です。有効判定 0 件時は `nil`。
    var stopComplianceRate: Double? {
        let denominator = stopCompliantCount + stopNotStoppedCount
        guard denominator > 0 else { return nil }
        return Double(stopCompliantCount) / Double(denominator)
    }

    /// 指定セッション ID 群のみを対象としてメモリ内のセッション別サマリーを再集計します。
    ///
    /// 責務: 期間フィルタや天候フィルタ変更時に、交通規制データベース再照会なしで順守率を再計算します。
    /// - Parameters:
    ///   - sessionIDs: 再集計対象のセッション識別子一覧。
    ///   - hasActiveDatasets: 有効データセットが存在するか。
    ///   - sessionSummariesByID: 読み込み済みのセッション単位サマリー辞書。
    /// - Returns: 対象セッション群に対する横断集計結果。
    static func aggregate(
        sessionIDs: [ConnectionSessionID],
        hasActiveDatasets: Bool,
        sessionSummariesByID: [ConnectionSessionID: AnalysisRoadRegulationSessionSummary]
    ) -> AnalysisRoadRegulationSummary {
        var evaluated = 0
        var excludedRemoved = 0
        var noTrack = 0
        var noReg = 0
        var speedTotal = 0
        var speedCompliant = 0
        var speedExceeded = 0
        var stopTotal = 0
        var stopCompliant = 0
        var stopNotStopped = 0
        var oneWayTotal = 0
        var oneWayCompliant = 0
        var oneWayIssue = 0
        var slowDownTotal = 0
        var subset: [ConnectionSessionID: AnalysisRoadRegulationSessionSummary] = [:]

        for id in sessionIDs {
            guard let item = sessionSummariesByID[id] else { continue }
            subset[id] = item
            switch item.outcome {
            case .evaluated:
                evaluated += 1
            case .excludedRemoved:
                excludedRemoved += 1
            case .noTrack:
                noTrack += 1
            case .noRegulationData:
                noReg += 1
            }
            speedTotal += item.speedLimitTotal
            speedCompliant += item.speedLimitCompliant
            speedExceeded += item.speedLimitExceeded
            stopTotal += item.stopTotal
            stopCompliant += item.stopCompliant
            stopNotStopped += item.stopNotStopped
            oneWayTotal += item.oneWayTotal
            oneWayCompliant += item.oneWayCompliant
            oneWayIssue += item.oneWayPossibleIssue
            slowDownTotal += item.slowDownTotal
        }

        return AnalysisRoadRegulationSummary(
            hasActiveDatasets: hasActiveDatasets,
            evaluatedSessionCount: evaluated,
            excludedRemovedSessionCount: excludedRemoved,
            noTrackSessionCount: noTrack,
            noRegulationDataSessionCount: noReg,
            speedLimitTotalCount: speedTotal,
            speedLimitCompliantCount: speedCompliant,
            speedLimitExceededCount: speedExceeded,
            stopTotalCount: stopTotal,
            stopCompliantCount: stopCompliant,
            stopNotStoppedCount: stopNotStopped,
            oneWayTotalCount: oneWayTotal,
            oneWayCompliantCount: oneWayCompliant,
            oneWayPossibleIssueCount: oneWayIssue,
            slowDownTotalCount: slowDownTotal,
            sessionSummariesByID: subset
        )
    }
}
