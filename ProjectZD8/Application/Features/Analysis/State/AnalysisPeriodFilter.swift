import Foundation

/// 解析ワークスペース（ハブおよび 5 詳細画面）で共通使用する集計期間フィルタです。
nonisolated enum AnalysisPeriodFilter: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    /// 全期間のセッションを対象とします。
    case all
    /// 直近 30 日間のセッションを対象とします。
    case last30Days
    /// 直近 90 日間のセッションを対象とします。
    case last90Days
    /// 直近 1 年間（365 日）のセッションを対象とします。
    case last1Year

    /// 表示用のローカライズキーです。
    var localizationKey: String {
        "analysis.period_filter.\(rawValue)"
    }

    /// 基準日時から期間開始時刻のカットオフを算出します。全期間時は `nil`。
    ///
    /// 責務: 選択期間に応じてセッション開始時刻の比較下限を返します。
    /// - Parameters:
    ///   - referenceDate: 基準日時。
    ///   - calendar: 日数加算に使用するカレンダー。
    /// - Returns: この日時以降を対象とする下限日時。全期間の場合は `nil`。
    func cutoffDate(from referenceDate: Date, calendar: Calendar = .current) -> Date? {
        switch self {
        case .all:
            return nil
        case .last30Days:
            return calendar.date(byAdding: .day, value: -30, to: referenceDate)
        case .last90Days:
            return calendar.date(byAdding: .day, value: -90, to: referenceDate)
        case .last1Year:
            return calendar.date(byAdding: .day, value: -365, to: referenceDate)
        }
    }

    /// 指定日時が期間フィルタに含まれるかを判定します。
    ///
    /// 責務: カットオフ以降の日時のみ `true` とします。
    func includes(_ date: Date, referenceDate: Date, calendar: Calendar = .current) -> Bool {
        guard let cutoff = cutoffDate(from: referenceDate, calendar: calendar) else {
            return true
        }
        return date >= cutoff
    }
}
