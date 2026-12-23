import Foundation
import XCTest
@testable import ProjectZD8

/// `VehicleInspectionDeadlineStatus` の UTC 00:00 日付正規化・4 段階境界・国別ラベルキー解決を検証します。
@MainActor
final class VehicleInspectionDeadlineStatusTests: XCTestCase {
    /// 異なるタイムゾーン間で保存・ピッカー復元を行っても年月日が 1 日ずれないことを検証します。
    ///
    /// 責務: JST (+9) → UTC 00:00 → LA (-7/-8) や UTC+14・夏時間移行日・和暦でも同一暦日が保たれることを確認します。
    func testNormalizedStorageDateAndPickerDatePreventTimezoneDayShift() throws {
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))

        var losAngeles = Calendar(identifier: .gregorian)
        losAngeles.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))

        var kiritimati = Calendar(identifier: .gregorian)
        kiritimati.timeZone = try XCTUnwrap(TimeZone(identifier: "Pacific/Kiritimati"))

        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))

        // JST で 2026-03-08（米国 DST 開始日）の 23:55 を選択した場合も UTC 2026-03-08 00:00 に正規化される
        let tokyoPicked = try XCTUnwrap(tokyo.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 23, minute: 55)))
        let stored = VehicleInspectionDeadlineStatus.normalizedStorageDate(from: tokyoPicked, in: tokyo)
        let utcComponents = utc.dateComponents([.year, .month, .day, .hour, .minute, .second], from: stored)
        XCTAssertEqual(utcComponents.year, 2026)
        XCTAssertEqual(utcComponents.month, 3)
        XCTAssertEqual(utcComponents.day, 8)
        XCTAssertEqual(utcComponents.hour, 0)
        XCTAssertEqual(utcComponents.minute, 0)
        XCTAssertEqual(utcComponents.second, 0)

        let restoredInLA = VehicleInspectionDeadlineStatus.pickerDate(from: stored, in: losAngeles)
        let laComponents = losAngeles.dateComponents([.year, .month, .day, .hour], from: restoredInLA)
        XCTAssertEqual(laComponents.year, 2026)
        XCTAssertEqual(laComponents.month, 3)
        XCTAssertEqual(laComponents.day, 8)
        XCTAssertEqual(laComponents.hour, 0)

        let restoredInKiritimati = VehicleInspectionDeadlineStatus.pickerDate(from: stored, in: kiritimati)
        let kirComponents = kiritimati.dateComponents([.year, .month, .day, .hour], from: restoredInKiritimati)
        XCTAssertEqual(kirComponents.year, 2026)
        XCTAssertEqual(kirComponents.month, 3)
        XCTAssertEqual(kirComponents.day, 8)
        XCTAssertEqual(kirComponents.hour, 0)

        // 和暦カレンダーでも時代 (era) を落とさずに往復できる
        var japanese = Calendar(identifier: .japanese)
        japanese.timeZone = tokyo.timeZone
        let japanesePicked = try XCTUnwrap(japanese.date(from: DateComponents(era: 236, year: 8, month: 10, day: 15, hour: 12)))
        let storedFromJapanese = VehicleInspectionDeadlineStatus.normalizedStorageDate(from: japanesePicked, in: japanese)
        let restoredGregorian = VehicleInspectionDeadlineStatus.pickerDate(from: storedFromJapanese, in: tokyo)
        let gregComponents = tokyo.dateComponents([.year, .month, .day], from: restoredGregorian)
        XCTAssertEqual(gregComponents.year, 2026)
        XCTAssertEqual(gregComponents.month, 10)
        XCTAssertEqual(gregComponents.day, 15)
    }

    /// 残日数（`-1`, `0`, `30`, `31`, `60`, `61`）に基づく 4 段階ステータスの境界値を検証します。
    ///
    /// 責務: `overdue` / `dueSoon` / `upcoming` / `scheduled` の境界日と `daysRemaining` が仕様通り判定されることを確認します。
    func testStatusThresholdsAndDaysRemainingBoundaries() throws {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        var losAngeles = Calendar(identifier: .gregorian)
        losAngeles.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))

        let dueDate = try XCTUnwrap(utc.date(from: DateComponents(year: 2026, month: 10, day: 15)))
        let baseDay = try XCTUnwrap(losAngeles.date(from: DateComponents(year: 2026, month: 10, day: 15, hour: 22)))

        let cases: [(offsetDays: Int, expected: VehicleInspectionDeadlineStatus)] = [
            (1, .overdue(days: 1)),
            (0, .dueSoon(days: 0)),
            (-30, .dueSoon(days: 30)),
            (-31, .upcoming(days: 31)),
            (-60, .upcoming(days: 60)),
            (-61, .scheduled(days: 61))
        ]
        for (offsetDays, expected) in cases {
            let ref = try XCTUnwrap(losAngeles.date(byAdding: .day, value: offsetDays, to: baseDay))
            let status = VehicleInspectionDeadlineStatus(dueDate: dueDate, referenceDate: ref, calendar: losAngeles)
            XCTAssertEqual(status, expected, "offsetDays=\(offsetDays)")
            XCTAssertEqual(status.daysRemaining, -offsetDays, "offsetDays=\(offsetDays)")
        }
    }

    /// UI ロケール地域コードから国別検査ラベルキーが正しく解決されることを検証します。
    ///
    /// 責務: `JP` / `GB` / `DE` / `FR` とその他・地域なしフォールバックを確認します。
    func testInspectionLabelKeyResolutionByLocaleRegion() {
        XCTAssertEqual(
            VehicleInspectionDeadlineStatus.inspectionLabelKey(for: Locale(identifier: "ja_JP")),
            "garage.inspection.label.jp"
        )
        XCTAssertEqual(
            VehicleInspectionDeadlineStatus.inspectionLabelKey(for: Locale(identifier: "en_jp")),
            "garage.inspection.label.jp"
        )
        XCTAssertEqual(
            VehicleInspectionDeadlineStatus.inspectionLabelKey(for: Locale(identifier: "en_GB")),
            "garage.inspection.label.gb"
        )
        XCTAssertEqual(
            VehicleInspectionDeadlineStatus.inspectionLabelKey(for: Locale(identifier: "de_DE")),
            "garage.inspection.label.de"
        )
        XCTAssertEqual(
            VehicleInspectionDeadlineStatus.inspectionLabelKey(for: Locale(identifier: "fr_FR")),
            "garage.inspection.label.fr"
        )
        XCTAssertEqual(
            VehicleInspectionDeadlineStatus.inspectionLabelKey(for: Locale(identifier: "en_US")),
            "garage.inspection.label.generic"
        )
        XCTAssertEqual(
            VehicleInspectionDeadlineStatus.inspectionLabelKey(for: Locale(identifier: "ja")),
            "garage.inspection.label.generic"
        )
    }

    /// 新規追加した法定検査・識別子マージ・エディタ項目用ローカライズキー全 16 件が `ja`/`en`/`es` で揃っていることを検証します。
    ///
    /// 責務: `LocalizableCatalogChecker` による訳欠落・書式指定子不一致・未翻訳がないことと、
    /// `GaragePresentationContent.resolvedBundle(for:)` で実際に翻訳文字列へ解決されることを確認します。
    func testInspectionAndIdentifierLinkLocalizationKeysAreTranslatedInAllLanguages() throws {
        let keys = [
            "garage.error.identifier_link",
            "garage.field.inspection_due_date",
            "garage.field.model_code",
            "garage.field.model_code.placeholder",
            "garage.identification.merge.action",
            "garage.identification.merge.description",
            "garage.identification.merge.linking",
            "garage.identification.merge.title",
            "garage.inspection.label.jp",
            "garage.inspection.label.gb",
            "garage.inspection.label.de",
            "garage.inspection.label.fr",
            "garage.inspection.label.generic",
            "garage.inspection.status.overdue %lld",
            "garage.inspection.status.due_today",
            "garage.inspection.status.remaining %lld"
        ]
        let checker = try LocalizableCatalogChecker()
        checker.assertDistinct(keys, expectedCount: 16)
        checker.assertAll(keys)

        let locales: [(language: String, locale: Locale)] = [
            ("ja", Locale(identifier: "ja_JP")),
            ("en", Locale(identifier: "en_US")),
            ("es", Locale(identifier: "es_ES"))
        ]
        for (language, locale) in locales {
            let bundle = GaragePresentationContent.resolvedBundle(for: locale)
            for key in keys {
                let resolved = bundle.localizedString(forKey: key, value: nil, table: nil)
                let expected = try XCTUnwrap(checker.translation(key, language: language), "\(key) [\(language)]")
                XCTAssertEqual(resolved, expected, "\(key) [\(language)]")
                XCTAssertNotEqual(resolved, key, "\(key) [\(language)] が未解決です")
            }
        }
    }

    /// 既定引数オーバーロード経由でも正規化・復元・残日数算出・ラベルキー解決が一貫して動作することを検証します。
    ///
    /// 責務: `calendar`・`referenceDate`・`locale` 省略時のデフォルト引数パスが異常値を返さないことを確認します。
    func testDefaultParameterOverloadsProduceConsistentResults() {
        let picked = Date(timeIntervalSince1970: 1_900_000_000)
        let stored = VehicleInspectionDeadlineStatus.normalizedStorageDate(from: picked)
        let restored = VehicleInspectionDeadlineStatus.pickerDate(from: stored)
        // 各呼び出しが内部で独立に `Date()` を参照するため、0 時 00 分跨ぎでも最大 1 日差以内であることを確認する。
        let remaining = VehicleInspectionDeadlineStatus.daysRemaining(until: stored)
        let status = VehicleInspectionDeadlineStatus(dueDate: stored)
        XCTAssertLessThanOrEqual(abs(status.daysRemaining - remaining), 1)
        XCTAssertFalse(VehicleInspectionDeadlineStatus.inspectionLabelKey().isEmpty)
        XCTAssertGreaterThan(restored.timeIntervalSince1970, 0)
    }
}
