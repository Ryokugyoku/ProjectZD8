import Foundation
import ZD8Domain

/// 接続履歴画面の走行時間と走行距離を単位付き文字列へ変換します。
///
/// iOS と macOS の履歴画面で共通に使う純粋な表示変換で、ロケールとカレンダーを注入できます。
struct ConnectionHistoryMeasurementFormatter {
    /// 時分表記に使うカレンダーです。ロケール依存の単位名はこのカレンダーのロケールに従います。
    let calendar: Calendar
    /// 距離表記の数値整形に使うロケールです。
    let locale: Locale
    /// 明示指定された Locale に応じてバンドル解決を行うかを示します。
    private let usesLocalizedBundle: Bool

    /// 表示に使うカレンダーとロケールを固定して生成します。
    ///
    /// 責務: 時間と距離の整形に使うロケール依存の設定を1組にまとめます。
    /// 既定イニシャライザは既存テスト互換用にシステム既定の文言解決を維持するため、
    /// アプリ内言語切替（`.lproj` バンドル解決）へ追従させる場合は `localized(_:calendar:)` を使用してください。
    /// - Parameters:
    ///   - calendar: 時分表記に使うカレンダー。既定は現在の自動更新カレンダー。
    ///   - locale: 距離表記に使うロケール。既定は現在ロケール。
    init(calendar: Calendar = .autoupdatingCurrent, locale: Locale = .current) {
        self.calendar = calendar
        self.locale = locale
        self.usesLocalizedBundle = false
    }

    /// 内部でバンドル解決有無を指定して生成します。
    ///
    /// 責務: `localized(_:calendar:)` 経由で生成された場合にカレンダー・ロケール・バンドル解決を一括で有効化します。
    private init(calendar: Calendar, locale: Locale, usesLocalizedBundle: Bool) {
        self.calendar = calendar
        self.locale = locale
        self.usesLocalizedBundle = usesLocalizedBundle
    }

    /// 指定された Locale に追従する整形器を生成します。
    ///
    /// 責務: カレンダーのロケール・数値表記・文字列バンドルを指定の `Locale` へ揃えて返します。
    /// - Parameters:
    ///   - locale: 追従対象の Locale。
    ///   - calendar: 基準とするカレンダー。既定は自動更新の現在カレンダー。
    /// - Returns: 指定 Locale 向けの計測整形器。
    static func localized(
        _ locale: Locale,
        calendar: Calendar = .autoupdatingCurrent
    ) -> ConnectionHistoryMeasurementFormatter {
        var localizedCalendar = calendar
        localizedCalendar.locale = locale
        return ConnectionHistoryMeasurementFormatter(
            calendar: localizedCalendar,
            locale: locale,
            usesLocalizedBundle: true
        )
    }

    /// 秒数を単位名が明確な時分表記へ変換します。
    ///
    /// 責務: 1件の秒数を3600秒以上は時と分、未満は分だけの固定幅時間文字列へ変換します。
    /// - Parameter interval: 表示する秒数。負値は0秒として扱います。
    /// - Returns: 短い単位名と0埋めを使った時間文字列。
    func durationText(_ interval: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.calendar = calendar
        formatter.allowedUnits = interval >= 3_600 ? [.hour, .minute] : [.minute]
        formatter.unitsStyle = .short
        formatter.zeroFormattingBehavior = .pad
        return formatter.string(from: max(0, interval)) ?? localizedString("history.duration.zero")
    }

    /// セッション差分をメートルまたはキロメートルの明確な距離表記へ変換します。
    ///
    /// 責務: 1件の任意走行距離を距離単位付き表示または非対応表示へ変換します。
    /// - Parameter kilometers: A6累積値の差分。確定できない場合は `nil`。
    /// - Returns: 1 km未満はm、1 km以上はkm、未確定時は走行距離非対応の文字列。
    func distanceText(_ kilometers: Double?) -> String {
        guard let kilometers else { return localizedString("history.distance.unsupported") }
        if kilometers < 1 { return String(format: "%.0f m", locale: locale, kilometers * 1_000) }
        return String(format: "%.1f km", locale: locale, kilometers)
    }

    /// 走行距離が未記録であることを示すローカライズ済み文言を返します。
    ///
    /// 責務: View 内で `String(localized:)` を直接呼ばずに未記録表現を取得します。
    /// - Returns: `history.distance.unrecorded` のローカライズ文字列。
    func unrecordedDistanceText() -> String {
        ConnectionHistoryLocalizationBundle.localizedString("history.distance.unrecorded", locale: locale)
    }

    /// Raw ログ件数を 3 桁区切りと単位付きで整形します。
    ///
    /// 責務: 負値を 0 に丸めた上で現在ロケールに応じた桁区切り数値と単位書式へ埋め込みます。
    /// - Parameter count: 記録された Raw 件数。
    /// - Returns: 例：`7,080件` / `7,080 records` / `7.080 registros`。
    func recordCountText(_ count: Int64) -> String {
        let formattedNumber = max(0, count).formatted(.number.locale(locale))
        let format = ConnectionHistoryLocalizationBundle.localizedString("history.raw.records.count", locale: locale)
        return String(format: format, locale: locale, formattedNumber)
    }

    /// Int 型の Raw ログ件数を 3 桁区切りと単位付きで整形します。
    ///
    /// 責務: `Int` 値の件数を `Int64` 版の単位付き表記へ委譲します。
    /// - Parameter count: 記録された Raw 件数。
    /// - Returns: 単位付きの件数文字列。
    func recordCountText(_ count: Int) -> String {
        recordCountText(Int64(count))
    }

    /// セッションの確定走行時間を返します。
    ///
    /// 責務: 1件のセッションの開始・終了日時から非負の記録時間を算出します。
    /// - Parameter session: 時間を求めるセッション。
    /// - Returns: 秒単位の非負記録時間。終了日時が無い場合は0。
    func sessionDuration(_ session: ConnectionSession) -> TimeInterval {
        max(0, session.endedAt?.timeIntervalSince(session.startedAt) ?? 0)
    }

    /// 設定に応じた方式で既存キーの文言を解決します。
    ///
    /// 責務: `localized(_:)` 生成時はバンドル解決を用い、既定生成時は従来の `String(localized:)` 互換を維持します。
    private func localizedString(_ key: String) -> String {
        guard usesLocalizedBundle else {
            return String(localized: String.LocalizationValue(key))
        }
        return ConnectionHistoryLocalizationBundle.localizedString(key, locale: locale)
    }
}
