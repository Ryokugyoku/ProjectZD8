import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 接続履歴の時間・距離表示変換を検証します。
@MainActor
final class ConnectionHistoryMeasurementFormatterTests: XCTestCase {
    /// ロケール非依存の結果を得るため英語POSIXロケールを注入した変換器です。
    private let formatter: ConnectionHistoryMeasurementFormatter = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return ConnectionHistoryMeasurementFormatter(calendar: calendar, locale: Locale(identifier: "en_US_POSIX"))
    }()

    /// 3600秒未満は分だけで表示します。
    ///
    /// 責務: 0秒、1分未満、1分、3599秒の境界が分単位表記になることを確認します。
    func testDurationBelowOneHourUsesMinutesOnly() {
        XCTAssertEqual(formatter.durationText(0), "0 min")
        XCTAssertEqual(formatter.durationText(59), "0 min")
        XCTAssertEqual(formatter.durationText(60), "1 min")
        XCTAssertEqual(formatter.durationText(3_599), "59 min")
    }

    /// 3600秒以上は時と分を0埋めして表示します。
    ///
    /// 責務: 3600秒ちょうどと端数を含む値が時分表記になることを確認します。
    func testDurationFromOneHourUsesHoursAndPaddedMinutes() {
        XCTAssertEqual(formatter.durationText(3_600), "1 hr, 0 min")
        XCTAssertEqual(formatter.durationText(3_660), "1 hr, 1 min")
        XCTAssertEqual(formatter.durationText(7_322), "2 hr, 2 min")
    }

    /// 負の秒数は0分として表示します。
    ///
    /// 責務: 小さい負値と1時間相当の負値がいずれも0分へ丸められることを確認します。
    func testNegativeDurationIsClampedToZeroMinutes() {
        XCTAssertEqual(formatter.durationText(-1), "0 min")
        XCTAssertEqual(formatter.durationText(-7_200), "0 min")
    }

    /// 既定の変換器は現在カレンダーで従来と同じ設定の書式を使います。
    ///
    /// 責務: 注入なしの生成が自動更新カレンダーと現在ロケールを使うことを確認します。
    func testDefaultFormatterUsesCurrentCalendarAndLocale() {
        let defaultFormatter = ConnectionHistoryMeasurementFormatter()
        let expected = DateComponentsFormatter()
        expected.allowedUnits = [.hour, .minute]
        expected.unitsStyle = .short
        expected.zeroFormattingBehavior = .pad

        XCTAssertEqual(defaultFormatter.calendar, .autoupdatingCurrent)
        XCTAssertEqual(defaultFormatter.locale, .current)
        XCTAssertEqual(defaultFormatter.durationText(3_600), expected.string(from: 3_600))
    }

    /// 走行距離が未確定なら非対応文言を返します。
    ///
    /// 責務: `nil` 距離が `history.distance.unsupported` の文言になることを確認します。
    func testNilDistanceUsesUnsupportedText() {
        XCTAssertEqual(formatter.distanceText(nil), String(localized: "history.distance.unsupported"))
    }

    /// 1 km未満はメートルの整数で表示します。
    ///
    /// 責務: 0、1 km直前、負値がメートル表記になることを確認します。
    func testDistanceBelowOneKilometerUsesMeters() {
        XCTAssertEqual(formatter.distanceText(0), "0 m")
        XCTAssertEqual(formatter.distanceText(0.999), "999 m")
        XCTAssertEqual(formatter.distanceText(-0.5), "-500 m")
    }

    /// 1 km以上はキロメートルの小数1桁で表示します。
    ///
    /// 責務: 1.0 kmちょうどと端数を含む値がキロメートル表記になることを確認します。
    func testDistanceFromOneKilometerUsesKilometers() {
        XCTAssertEqual(formatter.distanceText(1.0), "1.0 km")
        XCTAssertEqual(formatter.distanceText(12.34), "12.3 km")
    }

    /// 距離の小数点は注入したロケールに従います。
    ///
    /// 責務: ロケール注入が数値整形へ反映されることを確認します。
    func testDistanceUsesInjectedLocaleDecimalSeparator() {
        let german = ConnectionHistoryMeasurementFormatter(locale: Locale(identifier: "de_DE"))

        XCTAssertEqual(german.distanceText(12.34), "12,3 km")
    }

    /// 終了済みセッションの記録時間は終了と開始の差です。
    ///
    /// 責務: 終了日時がある場合に差分秒数を返すことを確認します。
    func testSessionDurationUsesEndMinusStart() {
        var session = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 100))
        session.endedAt = Date(timeIntervalSince1970: 3_700)

        XCTAssertEqual(formatter.sessionDuration(session), 3_600)
    }

    /// 終了日時が無いセッションの記録時間は0です。
    ///
    /// 責務: 未終了セッションを0秒として扱うことを確認します。
    func testSessionDurationWithoutEndIsZero() {
        let session = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 100))

        XCTAssertEqual(formatter.sessionDuration(session), 0)
    }

    /// 終了日時が開始より前のセッションの記録時間は0です。
    ///
    /// 責務: 負の差分を0秒へ丸めることを確認します。
    func testSessionDurationWithEndBeforeStartIsZero() {
        var session = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 100))
        session.endedAt = Date(timeIntervalSince1970: 50)

        XCTAssertEqual(formatter.sessionDuration(session), 0)
    }

    /// `localized(_:)` はカレンダーのロケールを同期し専用バンドルで文言解決します。
    ///
    /// 責務: `ja` / `en` / `es` の非対応距離と時間表記がアプリ内ロケールへ追従することを確認します。
    func testLocalizedFactorySyncsCalendarLocaleAndResolvesLocalizedBundle() {
        let expectations: [(String, String, String, String)] = [
            ("ja_JP", "走行距離非対応", "0分", "1時間 0分"),
            ("en_US", "Distance unsupported", "0 min", "1 hr, 0 min"),
            ("es_ES", "Distancia no compatible", "0 min", "1 h y 0 min")
        ]

        for (identifier, unsupported, zeroDuration, oneHourDuration) in expectations {
            let locale = Locale(identifier: identifier)
            let localized = ConnectionHistoryMeasurementFormatter.localized(locale)

            XCTAssertEqual(localized.locale, locale, identifier)
            XCTAssertEqual(localized.calendar.locale, locale, identifier)
            XCTAssertEqual(localized.distanceText(nil), unsupported, identifier)
            XCTAssertEqual(localized.durationText(0), zeroDuration, identifier)
            XCTAssertEqual(localized.durationText(-60), zeroDuration, identifier)
            XCTAssertEqual(localized.durationText(3_600), oneHourDuration, identifier)
        }
    }

    /// 距離未記録の文言が `ja` / `en` / `es` ロケールへ追従します。
    ///
    /// 責務: `unrecordedDistanceText()` が各言語の固定文言を返すことを確認します。
    func testUnrecordedDistanceTextResolvesAcrossLocales() {
        let expectations: [(String, String)] = [
            ("ja_JP", "未記録"),
            ("en_US", "Not Recorded"),
            ("es_ES", "Sin registro")
        ]

        for (identifier, expected) in expectations {
            let localized = ConnectionHistoryMeasurementFormatter.localized(Locale(identifier: identifier))
            XCTAssertEqual(localized.unrecordedDistanceText(), expected, identifier)
        }
    }

    /// Raw 件数は境界値・負値クランプ・3桁区切りを `ja` / `en` / `es` で整形します。
    ///
    /// 責務: `0` / `1` / `1,234` / `12,345` / `-1` / `Int64.min` および `Int` オーバーロードを確認します。
    func testRecordCountTextFormatsBoundariesAndClampsNegativeAcrossLocales() {
        let ja = ConnectionHistoryMeasurementFormatter.localized(Locale(identifier: "ja_JP"))
        XCTAssertEqual(ja.recordCountText(Int64(0)), "0件")
        XCTAssertEqual(ja.recordCountText(Int64(1)), "1件")
        XCTAssertEqual(ja.recordCountText(Int64(1_234)), "1,234件")
        XCTAssertEqual(ja.recordCountText(Int64(-1)), "0件")
        XCTAssertEqual(ja.recordCountText(Int64.min), "0件")
        XCTAssertEqual(ja.recordCountText(Int(1_234)), "1,234件")
        XCTAssertEqual(ja.recordCountText(Int(-5)), "0件")

        let en = ConnectionHistoryMeasurementFormatter.localized(Locale(identifier: "en_US"))
        XCTAssertEqual(en.recordCountText(Int64(0)), "0 records")
        XCTAssertEqual(en.recordCountText(Int64(1)), "1 records")
        XCTAssertEqual(en.recordCountText(Int64(1_234)), "1,234 records")
        XCTAssertEqual(en.recordCountText(Int64(-1)), "0 records")

        let es = ConnectionHistoryMeasurementFormatter.localized(Locale(identifier: "es_ES"))
        XCTAssertEqual(es.recordCountText(Int64(0)), "0 registros")
        XCTAssertEqual(es.recordCountText(Int64(1)), "1 registros")
        // CLDR のスペイン語仕様（minimumGroupingDigits = 2）により 10,000 未満の 4 桁整数では区切り記号が入らない。
        XCTAssertEqual(es.recordCountText(Int64(1_234)), "1234 registros")
        XCTAssertEqual(es.recordCountText(Int64(12_345)), "12.345 registros")
        XCTAssertEqual(es.recordCountText(Int64(-1)), "0 registros")
    }

    /// 既定 `init()` および `init(locale:)` 経路でも `recordCountText` と `unrecordedDistanceText` を整形します。
    ///
    /// 責務: `localized(_:)` 以外の公開イニシャライザ経由でも文言キーに落ちず単位付き整形が機能することを確認します。
    func testDefaultAndLocaleInitSupportRecordCountAndUnrecordedDistance() {
        let defaultFormatter = ConnectionHistoryMeasurementFormatter()
        let validUnrecorded: Set<String> = ["未記録", "Not Recorded", "Sin registro"]

        let defaultUnrecorded = defaultFormatter.unrecordedDistanceText()
        XCTAssertNotEqual(defaultUnrecorded, "history.distance.unrecorded")
        XCTAssertTrue(validUnrecorded.contains(defaultUnrecorded), defaultUnrecorded)

        let defaultCount = defaultFormatter.recordCountText(Int64(1_234))
        XCTAssertNotEqual(defaultCount, "history.raw.records.count")
        XCTAssertTrue(defaultCount.contains("1,234") || defaultCount.contains("1234"), defaultCount)

        let explicit = ConnectionHistoryMeasurementFormatter(locale: Locale(identifier: "en_US"))
        XCTAssertEqual(explicit.unrecordedDistanceText(), "Not Recorded")
        XCTAssertEqual(explicit.recordCountText(Int64(1_234)), "1,234 records")
        XCTAssertEqual(explicit.recordCountText(Int(-1)), "0 records")
    }
}
