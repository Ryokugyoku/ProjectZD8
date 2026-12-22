import Foundation
import ZD8Domain

/// 単一セッションに対する交通規制照合の軽量サマリーです。
nonisolated struct AnalysisRoadRegulationSessionSummary: Equatable, Sendable {
    /// セッション単位の照合結果種別です。
    nonisolated enum Outcome: String, Codable, Equatable, Sendable {
        /// 交通規制データと正常に照合・集計されました。
        case evaluated
        /// ローカル Raw ログが `.removed` 等のため車速不在として除外されました。
        case excludedRemoved
        /// 走行軌跡が存在しないため照合対象外でした。
        case noTrack
        /// 該当エリアの有効な交通規制データが存在しませんでした。
        case noRegulationData
    }

    /// セッション識別子です。
    let sessionID: ConnectionSessionID
    /// 照合の到達種別です。
    let outcome: Outcome
    /// 最高速度の判定総数です。
    let speedLimitTotal: Int
    /// 最高速度の適合件数です。
    let speedLimitCompliant: Int
    /// 最高速度の超過確認件数です。
    let speedLimitExceeded: Int
    /// 一時停止の判定総数です。
    let stopTotal: Int
    /// 一時停止の停止確認件数です。
    let stopCompliant: Int
    /// 一時停止の未停止確認件数です。
    let stopNotStopped: Int
    /// 一方通行の判定総数です。
    let oneWayTotal: Int
    /// 一方通行の順行確認件数です。
    let oneWayCompliant: Int
    /// 一方通行の逆走確認件数です。
    let oneWayPossibleIssue: Int
    /// 徐行の判定総数です。
    let slowDownTotal: Int

    /// 単一セッションの交通規制サマリーを生成します。
    ///
    /// 責務: `RoadRegulation` 具象型を持たない純粋な集計値として 1 セッションの結果を保持します。
    init(
        sessionID: ConnectionSessionID,
        outcome: Outcome,
        speedLimitTotal: Int = 0,
        speedLimitCompliant: Int = 0,
        speedLimitExceeded: Int = 0,
        stopTotal: Int = 0,
        stopCompliant: Int = 0,
        stopNotStopped: Int = 0,
        oneWayTotal: Int = 0,
        oneWayCompliant: Int = 0,
        oneWayPossibleIssue: Int = 0,
        slowDownTotal: Int = 0
    ) {
        self.sessionID = sessionID
        self.outcome = outcome
        self.speedLimitTotal = max(0, speedLimitTotal)
        self.speedLimitCompliant = max(0, speedLimitCompliant)
        self.speedLimitExceeded = max(0, speedLimitExceeded)
        self.stopTotal = max(0, stopTotal)
        self.stopCompliant = max(0, stopCompliant)
        self.stopNotStopped = max(0, stopNotStopped)
        self.oneWayTotal = max(0, oneWayTotal)
        self.oneWayCompliant = max(0, oneWayCompliant)
        self.oneWayPossibleIssue = max(0, oneWayPossibleIssue)
        self.slowDownTotal = max(0, slowDownTotal)
    }
}
