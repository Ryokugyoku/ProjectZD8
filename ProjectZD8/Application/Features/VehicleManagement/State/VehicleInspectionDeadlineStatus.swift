import Foundation

/// 車両の法定検査・車検満了日に関する期限判定と日付正規化・地域別ラベル解決を提供する純粋型です。
enum VehicleInspectionDeadlineStatus: Equatable, Sendable {
    /// 満了日を過ぎた超過状態です（`days` は 1 以上の超過日数）。
    case overdue(days: Int)
    /// 当日〜30日以内の注意状態です（`days` は `0...30`）。
    case dueSoon(days: Int)
    /// 31日〜60日以内の接近状態です（`days` は `31...60`）。
    case upcoming(days: Int)
    /// 61日以上先の通常状態です（`days` は `61...`）。
    case scheduled(days: Int)

    /// 当日基準の残り日数を符号付きで返します（超過時は負数）。
    var daysRemaining: Int {
        switch self {
        case let .overdue(days):
            return -days
        case let .dueSoon(days), let .upcoming(days), let .scheduled(days):
            return days
        }
    }

    /// 満了日（UTC 00:00 正規化保持）と基準日から期限ステータスを算出します。
    ///
    /// 責務: 基準日の `calendar` 上の当日と満了日の UTC 暦年月日を同一 `calendar` 基準で比較し、4段階ステータスへ分類します。
    /// - Parameters:
    ///   - dueDate: 保存済みの満了日（UTC 00:00 正規化済み日時）。
    ///   - referenceDate: 判定基準とする現在日時。既定は `Date()` です。
    ///   - calendar: 基準日の「当日」および日差計算に用いるカレンダー。既定は `.autoupdatingCurrent` です。
    init(dueDate: Date, referenceDate: Date = Date(), calendar: Calendar = .autoupdatingCurrent) {
        let remaining = Self.daysRemaining(until: dueDate, from: referenceDate, calendar: calendar)
        if remaining < 0 {
            self = .overdue(days: -remaining)
        } else if remaining <= 30 {
            self = .dueSoon(days: remaining)
        } else if remaining <= 60 {
            self = .upcoming(days: remaining)
        } else {
            self = .scheduled(days: remaining)
        }
    }

    /// ユーザーがピッカー等で選んだ日時を、選択カレンダー上の年月日の UTC 00:00 へ正規化して返します。
    ///
    /// 責務: タイムゾーンを跨いで同期・再表示しても暦日（年月日）が 1 日ずれない永続化用 `Date` を生成します。
    /// - Parameters:
    ///   - pickerDate: 選択カレンダー上で選ばれた日時。
    ///   - calendar: 選択された年月日を解釈するカレンダー。既定は `.autoupdatingCurrent` です。
    /// - Returns: 同じ年月日を表す UTC 00:00:00 の `Date`。
    static func normalizedStorageDate(from pickerDate: Date, in calendar: Calendar = .autoupdatingCurrent) -> Date {
        let components = calendar.dateComponents([.era, .year, .month, .day], from: pickerDate)
        let utc = utcCalendar(basedOn: calendar)
        return utc.date(from: components) ?? pickerDate
    }

    /// UTC 00:00 で保存された満了日を、表示・ピッカー用の対象カレンダー 00:00 へ復元します。
    ///
    /// 責務: 保存値から UTC 暦年月日を取り出し、対象カレンダーの同じ年月日 00:00:00 を返します。
    /// - Parameters:
    ///   - storageDate: UTC 00:00 で保存された満了日。
    ///   - calendar: ピッカー表示に用いるカレンダー。既定は `.autoupdatingCurrent` です。
    /// - Returns: 対象カレンダーの同じ年月日 00:00:00 を表す `Date`。
    static func pickerDate(from storageDate: Date, in calendar: Calendar = .autoupdatingCurrent) -> Date {
        let utc = utcCalendar(basedOn: calendar)
        let components = utc.dateComponents([.era, .year, .month, .day], from: storageDate)
        return calendar.date(from: components) ?? storageDate
    }

    /// 基準日の `calendar` 上の当日と、満了日の UTC 暦年月日との残日数を返します。
    ///
    /// 責務: タイムゾーン差や夏時間移行による 1 日ズレを排し、同一カレンダー基準で暦日差を計算します。
    /// - Parameters:
    ///   - dueDate: 保存済みの満了日（UTC 00:00 基準）。
    ///   - referenceDate: 判定基準とする現在日時。既定は `Date()` です。
    ///   - calendar: 当日判定および日差計算に用いるカレンダー。既定は `.autoupdatingCurrent` です。
    /// - Returns: 満了日までの残日数（満了当日は `0`、超過時は負数）。
    static func daysRemaining(
        until dueDate: Date,
        from referenceDate: Date = Date(),
        calendar: Calendar = .autoupdatingCurrent
    ) -> Int {
        let todayComponents = calendar.dateComponents([.era, .year, .month, .day], from: referenceDate)
        let startOfToday = calendar.date(from: todayComponents) ?? calendar.startOfDay(for: referenceDate)
        let targetDay = pickerDate(from: dueDate, in: calendar)
        return calendar.dateComponents([.day], from: startOfToday, to: targetDay).day ?? 0
    }

    /// UI ロケールの地域識別子から国別の法定検査ラベル用ローカライズキーを解決します。
    ///
    /// 責務: `JP`・`GB`・`DE`・`FR` の地域慣習名称と、それ以外／地域未指定時の汎用検査ラベルキーを返します。
    /// - Parameter locale: 解決対象の UI ロケール。既定は `.autoupdatingCurrent` です。
    /// - Returns: ローカライズキー文字列。
    static func inspectionLabelKey(for locale: Locale = .autoupdatingCurrent) -> String {
        switch locale.region?.identifier.uppercased() {
        case "JP":
            return "garage.inspection.label.jp"
        case "GB":
            return "garage.inspection.label.gb"
        case "DE":
            return "garage.inspection.label.de"
        case "FR":
            return "garage.inspection.label.fr"
        default:
            return "garage.inspection.label.generic"
        }
    }

    /// 指定カレンダーの暦法を維持したままタイムゾーンを UTC に切り替えたカレンダーを返します。
    ///
    /// 責務: グレゴリオ暦以外の暦法でも一貫した年月日コンポーネント抽出を行えるようにします。
    private static func utcCalendar(basedOn calendar: Calendar) -> Calendar {
        var utc = calendar
        utc.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return utc
    }
}
