import Foundation
import ZD8Domain

/// 短時間または短距離の接続セッションを一覧から非表示にするかを判定するポリシーです。
struct ConnectionHistoryShortSessionFilterPolicy: Equatable, Sendable {
    /// 短時間とみなす記録時間の下限しきい値（秒）です。
    static let minimumDurationSeconds: TimeInterval = 120
    /// 短距離とみなす記録走行距離の下限しきい値（km）です。
    static let minimumDistanceKilometers: Double = 0.5

    /// 指定したセッションが短時間または短距離の絞り込み対象に該当するかを返します。
    ///
    /// 責務: 記録時間が2分未満または確定距離が0.5km未満の終了済みセッションを検出し、距離未取得時は距離条件で除外しないよう判定します。
    /// - Parameter session: 判定対象の接続セッション。
    /// - Returns: 非表示対象となる短時間・短距離セッションの場合は `true`。
    func isShortSession(_ session: ConnectionSession) -> Bool {
        guard let endedAt = session.endedAt else { return false }
        let duration = max(0, endedAt.timeIntervalSince(session.startedAt))
        let isShortDuration = duration < Self.minimumDurationSeconds
        let isShortDistance = session.recordedDistanceKilometers.map {
            $0 < Self.minimumDistanceKilometers
        } ?? false
        return isShortDuration || isShortDistance
    }

    /// 与えられたセッション配列のうち短時間フィルタで非表示となる件数を返します。
    ///
    /// 責務: 絞り込み対象群に含まれる短時間・短距離セッションの件数を集計します。
    /// - Parameter sessions: 件数を算出する対象の接続セッション一覧。
    /// - Returns: `isShortSession(_:)` が `true` となるセッション件数。
    func hiddenCount(in sessions: [ConnectionSession]) -> Int {
        sessions.reduce(0) { count, session in
            count + (isShortSession(session) ? 1 : 0)
        }
    }
}
