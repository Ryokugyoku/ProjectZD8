#if os(macOS)
import Foundation
import ZD8Domain

/// macOS の接続履歴一覧行における日時見出し・指標文字列・要確認バッジ判定を算出する純粋型です。
struct MacOSConnectionHistorySessionRowPresentation: Sendable {
    /// 日時フォーマットと同一日判定に使うカレンダーです。
    let calendar: Calendar
    /// 日時・数値・単位文言の整形に使うロケールです。
    let locale: Locale

    /// カレンダーとロケールを固定して生成します。
    ///
    /// 責務: 一覧行の表示算出に使う暦とロケールを保持します。
    /// - Parameters:
    ///   - calendar: 日時レンジ判定と整形に使うカレンダー。既定は自動更新の現在カレンダー。
    ///   - locale: 日時・数値・文言解決に使うロケール。既定は自動更新の現在ロケール。
    init(calendar: Calendar = .autoupdatingCurrent, locale: Locale = .autoupdatingCurrent) {
        self.calendar = calendar
        self.locale = locale
    }

    /// 指定された Locale に追従するプレゼンテーションを生成します。
    ///
    /// 責務: カレンダーのロケールを指定 Locale に同期し、アプリ内言語切替に追従できるようにします。
    /// - Parameter locale: 追従対象の Locale。
    /// - Returns: 指定 Locale 向けの行プレゼンテーション。
    static func localized(_ locale: Locale) -> MacOSConnectionHistorySessionRowPresentation {
        var localizedCalendar = Calendar.autoupdatingCurrent
        localizedCalendar.locale = locale
        return MacOSConnectionHistorySessionRowPresentation(calendar: localizedCalendar, locale: locale)
    }

    /// セッションの開始日時〜終了時刻を識別しやすい主見出し文字列として返します。
    ///
    /// 責務: 終了済みで同日内なら終了時刻のみ、日跨ぎなら終了日時も添え、未終了や時刻逆転時は開始日時のみ返します。
    /// - Parameter session: 見出しを作成する接続セッション。
    /// - Returns: ロケールおよびカレンダーに従った日時レンジ見出し。
    func primaryDateTimeRangeText(for session: ConnectionSession) -> String {
        let dateTimeStyle = Date.FormatStyle(
            date: .numeric,
            time: .shortened,
            locale: locale,
            calendar: calendar,
            timeZone: calendar.timeZone
        )
        let startText = session.startedAt.formatted(dateTimeStyle)
        guard let endedAt = session.endedAt, endedAt >= session.startedAt else {
            return startText
        }
        if calendar.isDate(session.startedAt, inSameDayAs: endedAt) {
            let timeStyle = Date.FormatStyle(
                date: .omitted,
                time: .shortened,
                locale: locale,
                calendar: calendar,
                timeZone: calendar.timeZone
            )
            return "\(startText) – \(endedAt.formatted(timeStyle))"
        }
        return "\(startText) – \(endedAt.formatted(dateTimeStyle))"
    }

    /// 所要時間・OBD 走行距離・単位付き Raw 件数を中黒で連結した指標行文字列を返します。
    ///
    /// 責務: 距離未記録を `0 km` に潰さず未記録文言とし、注入された `calendar` / `locale` を引き継いで時間・件数を整形します。
    /// - Parameter session: 指標を整形する接続セッション。
    /// - Returns: 例：`42分 ・ 18.4 km ・ 7,080件`。
    func metricsLineText(for session: ConnectionSession) -> String {
        let measurement = ConnectionHistoryMeasurementFormatter.localized(locale, calendar: calendar)
        let duration = measurement.durationText(measurement.sessionDuration(session))
        let distance = session.recordedDistanceKilometers.map { measurement.distanceText($0) }
            ?? measurement.unrecordedDistanceText()
        let records = measurement.recordCountText(session.rawLogSummary.recordCount)
        return "\(duration) ・ \(distance) ・ \(records)"
    }

    /// 要確認バッジを表示すべきセッションの場合だけ、バッジ見出しのローカライズキーを返します。
    ///
    /// 責務: ユーザーによる停止確認が未完了のセッション（`needsStopReview == true`）のみバッジ対象と判定します。
    /// - Parameter session: 判定する接続セッション。
    /// - Returns: 要確認時は `"history.row.attention.stop_review"`、それ以外は `nil`。
    func attentionBadgeKey(for session: ConnectionSession) -> String? {
        session.needsStopReview ? "history.row.attention.stop_review" : nil
    }
}
#endif
