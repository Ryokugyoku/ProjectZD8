import Foundation
import ZD8Domain

/// 接続履歴画面上部のサマリー集計値と検索クエリ絞り込みを提供します。
struct ConnectionHistorySummaryMetrics: Equatable, Sendable {
    /// 集計対象の終了済みセッション件数です。
    let sessionCount: Int
    /// 集計対象の合計走行時間（秒）です。
    let totalDuration: TimeInterval
    /// 走行距離を記録できたセッションがある場合の合計走行距離（km）です。全件未記録時は `nil` です。
    let totalRecordedDistanceKilometers: Double?
    /// 走行距離を記録できたセッション件数です。
    let distanceRecordedSessionCount: Int
    /// 停止確認または異常終了により注意喚起が必要なセッション件数です。
    let attentionCount: Int

    /// 一部または全部の終了済みセッションで走行距離が未記録かを示します。
    var hasMissingDistanceRecords: Bool {
        distanceRecordedSessionCount < sessionCount
    }

    /// 指定したセッション配列からサマリー集計を生成します。
    ///
    /// 責務: 終了済みセッションの回数・合計時間・記録済み距離・注意件数を、`nil` 距離を `0 km` に潰さず集計します。
    /// - Parameter sessions: 集計対象の接続セッション配列。
    init(sessions: [ConnectionSession]) {
        let closed = sessions.filter { $0.endedAt != nil }
        sessionCount = closed.count
        totalDuration = closed.reduce(0) { total, session in
            total + max(0, session.endedAt?.timeIntervalSince(session.startedAt) ?? 0)
        }
        let recordedDistances = closed.compactMap(\.recordedDistanceKilometers)
        distanceRecordedSessionCount = recordedDistances.count
        totalRecordedDistanceKilometers = recordedDistances.isEmpty ? nil : recordedDistances.reduce(0, +)
        attentionCount = closed.filter { $0.status == .interrupted }.count
    }

    /// 指定基準日と同じ月の終了済みセッションだけを集計します。
    ///
    /// 責務: 履歴配列から基準日と同一月内のセッションを抽出し、今月サマリー集計を生成します。
    /// - Parameters:
    ///   - sessions: 集計候補の全接続セッション。
    ///   - referenceDate: 今月判定の基準日時。既定は現在日時。
    ///   - calendar: 年月判定に使用するカレンダー。既定は現在の自動更新カレンダー。
    /// - Returns: 今月分のサマリー集計。
    static func currentMonth(
        from sessions: [ConnectionSession],
        referenceDate: Date = Date(),
        calendar: Calendar = .autoupdatingCurrent
    ) -> ConnectionHistorySummaryMetrics {
        let monthly = sessions.filter { session in
            calendar.isDate(session.startedAt, equalTo: referenceDate, toGranularity: .month)
        }
        return ConnectionHistorySummaryMetrics(sessions: monthly)
    }

    /// 検索クエリでセッション配列を絞り込みます。
    ///
    /// 責務: 前後の空白を除いた検索語が空なら全件を返し、非空時は車両名・識別値・観測VIN・端末名・短縮IDで部分一致絞り込みします。
    /// - Parameters:
    ///   - sessions: 絞り込み対象のセッション配列。
    ///   - query: ユーザーが入力した検索クエリ文字列。
    /// - Returns: 検索条件に一致したセッション配列。
    static func filter(
        _ sessions: [ConnectionSession],
        matchingQuery query: String
    ) -> [ConnectionSession] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return sessions }
        return sessions.filter { matches($0, query: trimmed) }
    }

    /// 検索クエリで車両別履歴グループを絞り込みます。
    ///
    /// 責務: 各車両グループ内で検索クエリに一致するセッションのみを残し、一致0件のグループを除外します。
    /// - Parameters:
    ///   - groups: 絞り込み対象の車両別履歴グループ配列。
    ///   - query: ユーザーが入力した検索クエリ文字列。
    /// - Returns: 一致するセッションを含む車両グループ配列。
    static func filterGroups(
        _ groups: [ConnectionHistoryVehicleGroup],
        matchingQuery query: String
    ) -> [ConnectionHistoryVehicleGroup] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return groups }
        return groups.compactMap { group in
            let matchedSessions = group.sessions.filter { matches($0, query: trimmed) }
            guard !matchedSessions.isEmpty else { return nil }
            return ConnectionHistoryVehicleGroup(
                id: group.id,
                vehicle: group.vehicle,
                sessions: matchedSessions
            )
        }
    }

    /// 1件のセッションが正規化済み検索語に一致するかを判定します。
    ///
    /// 責務: 車両名・代表識別値・観測VIN・取得端末名・短縮IDのいずれかに大文字小文字無視で部分一致するか判定します。
    /// - Parameters:
    ///   - session: 判定対象の接続セッション。
    ///   - query: 空白除去済みの非空検索語。
    /// - Returns: いずれかの検索対象項目に一致する場合は `true`。
    private static func matches(_ session: ConnectionSession, query: String) -> Bool {
        let shortID = String(session.id.rawValue.uuidString.prefix(8))
        let candidates: [String?] = [
            session.vehicle?.name,
            session.vehicle?.displayIdentifier,
            session.observedVIN,
            session.acquisitionDevice?.name,
            shortID
        ]
        return candidates.contains { candidate in
            guard let candidate, !candidate.isEmpty else { return false }
            return candidate.localizedCaseInsensitiveContains(query)
        }
    }
}
