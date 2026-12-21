#if os(macOS)
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// macOS 接続履歴一覧行の純粋プレゼンテーション算出を検証します。
@MainActor
final class MacOSConnectionHistorySessionRowPresentationTests: XCTestCase {
    /// 固定日時算出に使う東京タイムゾーンのグレゴリオ暦を生成します。
    ///
    /// 責務: タイムゾーンや実行環境に左右されない日付境界検証用カレンダーを返します。
    private func makeCalendar(localeIdentifier: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .gmt
        calendar.locale = Locale(identifier: localeIdentifier)
        return calendar
    }

    /// 既定イニシャライザと `localized(_:)` のロケール同期を確認します。
    ///
    /// 責務: 既定生成が自動更新値を保持し、`localized(_:)` がカレンダーのロケールも同期することを確認します。
    func testLocalizedFactorySyncsCalendarLocaleAndDefaultInitUsesAutoupdating() {
        let defaultPresentation = MacOSConnectionHistorySessionRowPresentation()
        XCTAssertEqual(defaultPresentation.calendar, .autoupdatingCurrent)
        XCTAssertEqual(defaultPresentation.locale, .autoupdatingCurrent)

        let esLocale = Locale(identifier: "es_ES")
        let localized = MacOSConnectionHistorySessionRowPresentation.localized(esLocale)
        XCTAssertEqual(localized.locale, esLocale)
        XCTAssertEqual(localized.calendar.locale, esLocale)
    }

    /// 同日内の開始〜終了セッションは終了側の時刻だけを表示します。
    ///
    /// 責務: 同日終了・開始終了同時刻で日付が重複せず、`ja` / `en` / `es` のロケール書式に従うことを確認します。
    func testPrimaryDateTimeRangeTextForSameDaySessionOmitsDuplicateEndDate() throws {
        let start = try makeDate(year: 2026, month: 12, day: 21, hour: 14, minute: 30)
        let sameDayEnd = try makeDate(year: 2026, month: 12, day: 21, hour: 15, minute: 12)
        let session = makeSession(startedAt: start, endedAt: sameDayEnd)
        let equalEndSession = makeSession(startedAt: start, endedAt: start)

        for identifier in ["ja_JP", "en_US", "es_ES"] {
            let locale = Locale(identifier: identifier)
            let calendar = makeCalendar(localeIdentifier: identifier)
            let presentation = MacOSConnectionHistorySessionRowPresentation(calendar: calendar, locale: locale)
            let dateOnly = start.formatted(
                Date.FormatStyle(date: .numeric, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            )
            let startTimeOnly = start.formatted(
                Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            )
            let endTimeOnly = sameDayEnd.formatted(
                Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            )

            let text = presentation.primaryDateTimeRangeText(for: session)
            let parts = text.components(separatedBy: " – ")
            XCTAssertEqual(parts.count, 2, "\(identifier): \(text)")
            XCTAssertTrue(parts[0].contains(dateOnly), "\(identifier): \(text)")
            XCTAssertEqual(parts[1], endTimeOnly, "\(identifier): \(text)")

            let equalText = presentation.primaryDateTimeRangeText(for: equalEndSession)
            let equalParts = equalText.components(separatedBy: " – ")
            XCTAssertEqual(equalParts.count, 2, "\(identifier): \(equalText)")
            XCTAssertTrue(equalParts[0].contains(dateOnly), "\(identifier): \(equalText)")
            XCTAssertEqual(equalParts[1], startTimeOnly, "\(identifier): \(equalText)")
        }
    }

    /// 日を跨いで終了したセッションは終了側にも日付を含めます。
    ///
    /// 責務: 23:45 開始〜翌日 00:15 終了の日跨ぎで開始日・終了日の両方が含まれることを確認します。
    func testPrimaryDateTimeRangeTextForCrossDaySessionIncludesEndDate() throws {
        let start = try makeDate(year: 2026, month: 12, day: 21, hour: 23, minute: 45)
        let nextDayEnd = try makeDate(year: 2026, month: 12, day: 22, hour: 0, minute: 15)
        let session = makeSession(startedAt: start, endedAt: nextDayEnd)

        for identifier in ["ja_JP", "en_US", "es_ES"] {
            let locale = Locale(identifier: identifier)
            let calendar = makeCalendar(localeIdentifier: identifier)
            let presentation = MacOSConnectionHistorySessionRowPresentation(calendar: calendar, locale: locale)
            let startDateOnly = start.formatted(
                Date.FormatStyle(date: .numeric, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            )
            let endDateOnly = nextDayEnd.formatted(
                Date.FormatStyle(date: .numeric, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            )

            let text = presentation.primaryDateTimeRangeText(for: session)
            let parts = text.components(separatedBy: " – ")
            XCTAssertEqual(parts.count, 2, "\(identifier): \(text)")
            XCTAssertTrue(parts[0].contains(startDateOnly), "\(identifier): \(text)")
            XCTAssertTrue(parts[1].contains(endDateOnly), "\(identifier): \(text)")
        }
    }

    /// 未終了または終了時刻が開始時刻より前のセッションは開始日時のみを表示します。
    ///
    /// 責務: `endedAt == nil` と時刻逆転時のフォールバックを `ja` / `en` / `es` の 3 言語で確認します。
    func testPrimaryDateTimeRangeTextForUnendedAndReversedSessionsShowsStartOnly() throws {
        let start = try makeDate(year: 2026, month: 12, day: 21, hour: 14, minute: 30)
        let earlierEnd = try makeDate(year: 2026, month: 12, day: 21, hour: 14, minute: 0)
        let unended = makeSession(startedAt: start, endedAt: nil)
        let reversed = makeSession(startedAt: start, endedAt: earlierEnd)

        for identifier in ["ja_JP", "en_US", "es_ES"] {
            let locale = Locale(identifier: identifier)
            let calendar = makeCalendar(localeIdentifier: identifier)
            let presentation = MacOSConnectionHistorySessionRowPresentation(calendar: calendar, locale: locale)
            let expectedStart = start.formatted(
                Date.FormatStyle(date: .numeric, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            )

            XCTAssertEqual(presentation.primaryDateTimeRangeText(for: unended), expectedStart, identifier)
            XCTAssertEqual(presentation.primaryDateTimeRangeText(for: reversed), expectedStart, identifier)
        }
    }

    /// 注入された `calendar.timeZone` に応じて同日／日跨ぎ判定が切り替わります。
    ///
    /// 責務: UTC では同日、東京タイムゾーンでは日跨ぎとなる時刻境界で終了側の日付有無が変わることを確認します。
    func testCalendarTimeZoneDeterminesSameDayVsCrossDayBoundary() throws {
        let start = Date(timeIntervalSince1970: 1_797_863_400) // 2026-12-21T14:30:00Z (JST 23:30)
        let end = start.addingTimeInterval(3_600) // 2026-12-21T15:30:00Z (JST 2026-12-22 00:30)
        let session = makeSession(startedAt: start, endedAt: end)
        let locale = Locale(identifier: "ja_JP")

        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        utcCalendar.locale = locale
        let utcText = MacOSConnectionHistorySessionRowPresentation(calendar: utcCalendar, locale: locale)
            .primaryDateTimeRangeText(for: session)
        XCTAssertEqual(utcText, "2026/12/21 14:30 – 15:30")

        let jstText = MacOSConnectionHistorySessionRowPresentation(
            calendar: makeCalendar(localeIdentifier: "ja_JP"),
            locale: locale
        ).primaryDateTimeRangeText(for: session)
        XCTAssertEqual(jstText, "2026/12/21 23:30 – 2026/12/22 0:30")
    }

    /// `localized(_:)` で生成したインスタンスからも 3 言語の指標行・見出しレンジを正しく算出します。
    ///
    /// 責務: 本番 View と同じ `.localized(locale)` 経由で時間・距離・件数および見出しがロケール追従することを確認します。
    func testLocalizedFactoryOutputsMetricsAndDateTimeRangeAcrossLocales() throws {
        let start = try makeDate(year: 2026, month: 12, day: 21, hour: 14, minute: 0)
        let end = start.addingTimeInterval(42 * 60)
        var session = makeSession(startedAt: start, endedAt: end, recordCount: 7_080)
        session.startingOdometerKilometers = 100.0
        session.endingOdometerKilometers = 118.4

        // CLDR スペイン語ロケールは 10,000 未満の 4 桁整数で桁区切り記号を付けないため 7080 となる。
        let expectations: [(String, String)] = [
            ("ja_JP", "42分 ・ 18.4 km ・ 7,080件"),
            ("en_US", "42 min ・ 18.4 km ・ 7,080 records"),
            ("es_ES", "42 min ・ 18,4 km ・ 7080 registros")
        ]

        for (identifier, expectedMetrics) in expectations {
            let presentation = MacOSConnectionHistorySessionRowPresentation.localized(Locale(identifier: identifier))
            XCTAssertEqual(presentation.metricsLineText(for: session), expectedMetrics, identifier)

            let rangeText = presentation.primaryDateTimeRangeText(for: session)
            let parts = rangeText.components(separatedBy: " – ")
            XCTAssertEqual(parts.count, 2, "\(identifier): \(rangeText)")
            XCTAssertFalse(parts[0].isEmpty, identifier)
            XCTAssertFalse(parts[1].isEmpty, identifier)
        }
    }

    /// 記録済み距離があるセッションの指標行は時間・距離・単位付き件数を連結します。
    ///
    /// 責務: `ja` / `en` / `es` の各ロケールで時間・距離・7,080件表記が正しく並ぶことを確認します。
    func testMetricsLineTextWithRecordedDistanceAcrossLocales() throws {
        let start = try makeDate(year: 2026, month: 12, day: 21, hour: 14, minute: 0)
        let end = start.addingTimeInterval(42 * 60)
        var session = makeSession(startedAt: start, endedAt: end, recordCount: 7_080)
        session.startingOdometerKilometers = 100.0
        session.endingOdometerKilometers = 118.4

        let expectations: [(String, String)] = [
            ("ja_JP", "42分 ・ 18.4 km ・ 7,080件"),
            ("en_US", "42 min ・ 18.4 km ・ 7,080 records"),
            ("es_ES", "42 min ・ 18,4 km ・ 7080 registros")
        ]

        for (identifier, expected) in expectations {
            let locale = Locale(identifier: identifier)
            let presentation = MacOSConnectionHistorySessionRowPresentation(
                calendar: makeCalendar(localeIdentifier: identifier),
                locale: locale
            )
            XCTAssertEqual(presentation.metricsLineText(for: session), expected, identifier)
        }
    }

    /// 距離未記録・0件のセッションは未記録文言と0件単位表記を出します。
    ///
    /// 責務: 距離 `nil` を `0 km` に潰さず、未記録文言と 0 件表記になることを 3 言語で確認します。
    func testMetricsLineTextWithUnrecordedDistanceAndZeroRecordsAcrossLocales() throws {
        let start = try makeDate(year: 2026, month: 12, day: 21, hour: 14, minute: 0)
        let session = makeSession(startedAt: start, endedAt: nil, recordCount: 0)

        let expectations: [(String, String)] = [
            ("ja_JP", "0分 ・ 未記録 ・ 0件"),
            ("en_US", "0 min ・ Not Recorded ・ 0 records"),
            ("es_ES", "0 min ・ Sin registro ・ 0 registros")
        ]

        for (identifier, expected) in expectations {
            let locale = Locale(identifier: identifier)
            let presentation = MacOSConnectionHistorySessionRowPresentation(
                calendar: makeCalendar(localeIdentifier: identifier),
                locale: locale
            )
            XCTAssertEqual(presentation.metricsLineText(for: session), expected, identifier)
        }
    }

    /// 停止確認が未完了のセッションだけを要確認バッジ対象とします。
    ///
    /// 責務: `needsStopReview` が真の 2 理由のみバッジキーを返し、承認済みや通常終了・その他中断は `nil` になることを確認します。
    func testAttentionBadgeKeyShowsOnlyWhenStopReviewIsNeeded() throws {
        let presentation = MacOSConnectionHistorySessionRowPresentation.localized(Locale(identifier: "ja_JP"))
        let start = try makeDate(year: 2026, month: 12, day: 21, hour: 14, minute: 0)

        for reason in [ConnectionSessionEndReason.vehicleNoResponse, .connectionLost] {
            let needsReview = makeSession(startedAt: start, endedAt: start, endReason: reason)
            XCTAssertEqual(presentation.attentionBadgeKey(for: needsReview), "history.row.attention.stop_review")

            let accepted = makeSession(startedAt: start, endedAt: start, endReason: reason, decision: .userInitiated)
            XCTAssertNil(presentation.attentionBadgeKey(for: accepted))
        }

        let nonReviewReasons: [ConnectionSessionEndReason?] = [
            nil, .userDisconnected, .acquisitionFailed, .superseded, .accountSignedOut, .unexpectedTermination
        ]
        for reason in nonReviewReasons {
            let session = makeSession(startedAt: start, endedAt: reason == nil ? nil : start, endReason: reason)
            XCTAssertNil(presentation.attentionBadgeKey(for: session))
        }
    }

    /// 検証用の接続セッションを生成します。
    ///
    /// 責務: 開始・終了日時・終了理由・件数だけを指定したセッションを返します。
    private func makeSession(
        startedAt: Date,
        endedAt: Date?,
        endReason: ConnectionSessionEndReason? = .userDisconnected,
        decision: ConnectionSessionStopReviewDecision? = nil,
        recordCount: Int64 = 0
    ) -> ConnectionSession {
        var session = ConnectionSession(accountIdentifier: "account", startedAt: startedAt)
        session.endedAt = endedAt
        session.endReason = endedAt == nil ? nil : endReason
        session.stopReviewDecision = decision
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: recordCount,
            byteCount: 0,
            localState: recordCount > 0 ? .available : .empty,
            cloudState: .notUploaded,
            manifestDigest: nil,
            macImportReceipt: nil
        )
        return session
    }

    /// 指定年月の日時を生成します。
    ///
    /// 責務: 東京タイムゾーンでの確定 `Date` を返します。
    private func makeDate(year: Int, month: Int, day: Int, hour: Int, minute: Int) throws -> Date {
        let components = DateComponents(
            calendar: makeCalendar(localeIdentifier: "en_US_POSIX"),
            timeZone: TimeZone(identifier: "Asia/Tokyo"),
            year: year,
            month: month,
            day: day,
            hour: hour,
            minute: minute
        )
        return try XCTUnwrap(components.date)
    }
}
#endif
