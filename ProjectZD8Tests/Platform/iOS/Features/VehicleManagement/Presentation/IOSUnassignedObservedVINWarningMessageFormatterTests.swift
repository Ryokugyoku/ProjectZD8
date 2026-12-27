#if os(iOS)
import Foundation
import XCTest
@testable import ProjectZD8

/// 未登録車両の警告本文の整形 `IOSUnassignedObservedVINWarningMessageFormatter` を検証します。
@MainActor
final class IOSUnassignedObservedVINWarningMessageFormatterTests: XCTestCase {
    /// 数字の書式を固定するロケールです。
    private let locale = Locale(identifier: "en_US_POSIX")

    /// 警告なしは本文を返しません。
    ///
    /// 責務: `.hidden` で `nil` になることを確認します。
    func testHiddenWarningHasNoMessage() {
        XCTAssertNil(IOSUnassignedObservedVINWarningMessageFormatter.message(for: .hidden, locale: locale))
    }

    /// 失敗の本文は書式指定子もキーも残さない文章です。
    ///
    /// 責務: `.loadFailed` の本文が空でなく、キーそのものや `%` を含まないことを確認します。
    func testLoadFailedMessageIsLocalizedText() throws {
        let message = try XCTUnwrap(IOSUnassignedObservedVINWarningMessageFormatter.message(for: .loadFailed, locale: locale))
        XCTAssertFalse(message.isEmpty)
        XCTAssertNotEqual(message, UnassignedObservedVINWarning.loadFailed.messageKey)
        XCTAssertFalse(message.contains("%"))
    }

    /// 未登録警告の本文には車両数とログ件数の両方が埋め込まれます。
    ///
    /// 責務: 3台7件の警告の本文に「3」と「7」が入り、書式指定子が残らないことを確認します。
    func testUnregisteredMessageEmbedsBothCounts() throws {
        let vins = ["A", "B", "C", "A", "B", "C", "A"]
        let sessions = vins.enumerated().map { index, suffix in
            UnassignedObservedVINSessionFixture.session(vin: "JF1ZD8A11P900000\(suffix)", startedAt: Double(index))
        }
        let warning = UnassignedObservedVINWarning(sessions: sessions)
        let message = try XCTUnwrap(IOSUnassignedObservedVINWarningMessageFormatter.message(for: warning, locale: locale))
        XCTAssertTrue(message.contains("3"), message)
        XCTAssertTrue(message.contains("7"), message)
        XCTAssertFalse(message.contains("%"), message)
    }

    /// 1台1件の本文にも件数が入り、書式指定子が残りません。
    ///
    /// 責務: 最小の未登録警告でも整形が書式を埋め切ることを確認します。
    func testSingleVehicleSingleLogMessageIsFormatted() throws {
        let warning = UnassignedObservedVINWarning(sessions: [UnassignedObservedVINSessionFixture.session(vin: "JF1ZD8A11P9000001", startedAt: 1)])
        let message = try XCTUnwrap(IOSUnassignedObservedVINWarningMessageFormatter.message(for: warning, locale: locale))
        XCTAssertFalse(message.isEmpty)
        XCTAssertFalse(message.contains("%"), message)
    }

    /// ロケールを `ja` / `en` / `es` へ切り替えると各警告種別の出力文字列が変化することを検証します。
    ///
    /// 責務: `.hidden` は全ロケールで `nil`、`.loadFailed` および3パターンの未登録警告は3言語すべてで異なるローカライズ済み文言になることを確認します。
    func testLocaleSwitchingAcrossJaEnEsProducesDistinctLocalizedMessages() throws {
        let locales = ["ja", "en", "es"].map(Locale.init(identifier:))
        for targetLocale in locales {
            XCTAssertNil(IOSUnassignedObservedVINWarningMessageFormatter.message(for: .hidden, locale: targetLocale))
        }

        try assertDistinctLocalizedMessages(for: .loadFailed, expectedCounts: [], locales: locales)

        let oneVehicleOneLog = UnassignedObservedVINWarning(
            sessions: [UnassignedObservedVINSessionFixture.session(vin: UnassignedObservedVINSessionFixture.firstVIN, startedAt: 1)]
        )
        try assertDistinctLocalizedMessages(for: oneVehicleOneLog, expectedCounts: ["1"], locales: locales)

        let oneVehicleManyLogs = UnassignedObservedVINWarning(sessions: [
            UnassignedObservedVINSessionFixture.session(vin: UnassignedObservedVINSessionFixture.firstVIN, startedAt: 1),
            UnassignedObservedVINSessionFixture.session(vin: UnassignedObservedVINSessionFixture.firstVIN, startedAt: 2),
            UnassignedObservedVINSessionFixture.session(vin: UnassignedObservedVINSessionFixture.firstVIN, startedAt: 3)
        ])
        try assertDistinctLocalizedMessages(for: oneVehicleManyLogs, expectedCounts: ["1", "3"], locales: locales)

        let manyVehicles = UnassignedObservedVINWarning(sessions: [
            UnassignedObservedVINSessionFixture.session(vin: UnassignedObservedVINSessionFixture.firstVIN, startedAt: 1),
            UnassignedObservedVINSessionFixture.session(vin: UnassignedObservedVINSessionFixture.secondVIN, startedAt: 2),
            UnassignedObservedVINSessionFixture.session(vin: UnassignedObservedVINSessionFixture.thirdVIN, startedAt: 3),
            UnassignedObservedVINSessionFixture.session(vin: UnassignedObservedVINSessionFixture.firstVIN, startedAt: 4)
        ])
        try assertDistinctLocalizedMessages(for: manyVehicles, expectedCounts: ["3", "4"], locales: locales)
    }

    /// 1台1件・1台複数件・複数台複数件で単数/複数の語形が英語・スペイン語で切り替わることを検証します。
    ///
    /// 責務: 3通りの未登録警告キーがそれぞれ個別のテンプレートへ解決されることを確認します。
    func testOneVehicleAndManyVehiclesTemplatesDifferInEnglishAndSpanish() throws {
        let oneOne = UnassignedObservedVINWarning(
            sessions: [UnassignedObservedVINSessionFixture.session(vin: UnassignedObservedVINSessionFixture.firstVIN, startedAt: 1)]
        )
        let oneMany = UnassignedObservedVINWarning(sessions: [
            UnassignedObservedVINSessionFixture.session(vin: UnassignedObservedVINSessionFixture.firstVIN, startedAt: 1),
            UnassignedObservedVINSessionFixture.session(vin: UnassignedObservedVINSessionFixture.firstVIN, startedAt: 2)
        ])
        let manyMany = UnassignedObservedVINWarning(sessions: [
            UnassignedObservedVINSessionFixture.session(vin: UnassignedObservedVINSessionFixture.firstVIN, startedAt: 1),
            UnassignedObservedVINSessionFixture.session(vin: UnassignedObservedVINSessionFixture.secondVIN, startedAt: 2)
        ])

        for identifier in ["en", "es"] {
            let targetLocale = Locale(identifier: identifier)
            let textOneOne = try XCTUnwrap(IOSUnassignedObservedVINWarningMessageFormatter.message(for: oneOne, locale: targetLocale))
            let textOneMany = try XCTUnwrap(IOSUnassignedObservedVINWarningMessageFormatter.message(for: oneMany, locale: targetLocale))
            let textManyMany = try XCTUnwrap(IOSUnassignedObservedVINWarningMessageFormatter.message(for: manyMany, locale: targetLocale))

            XCTAssertNotEqual(
                textOneOne.replacingOccurrences(of: "1", with: "2"),
                textOneMany,
                "\(identifier) で1件と複数件の語形が区別されていません"
            )
            XCTAssertNotEqual(
                textOneMany.replacingOccurrences(of: "1", with: "2"),
                textManyMany,
                "\(identifier) で1台と複数台の語形が区別されていません"
            )
        }
    }

    /// 指定した全ロケールで空でなくキーや書式指定子を残さず、互いに異なる文字列が得られることを検証します。
    ///
    /// 責務: ロケールごとの文字列解決・件数埋め込み・3言語間の差異をまとめて確認します。
    private func assertDistinctLocalizedMessages(
        for warning: UnassignedObservedVINWarning,
        expectedCounts: [String],
        locales: [Locale],
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let key = try XCTUnwrap(warning.messageKey, file: file, line: line)
        var resolvedMessages: [String] = []
        for targetLocale in locales {
            let message = try XCTUnwrap(
                IOSUnassignedObservedVINWarningMessageFormatter.message(for: warning, locale: targetLocale),
                "locale=\(targetLocale.identifier)",
                file: file,
                line: line
            )
            XCTAssertFalse(message.isEmpty, "locale=\(targetLocale.identifier)", file: file, line: line)
            XCTAssertNotEqual(message, key, "locale=\(targetLocale.identifier)", file: file, line: line)
            XCTAssertFalse(message.contains("%"), "locale=\(targetLocale.identifier): \(message)", file: file, line: line)
            for countText in expectedCounts {
                XCTAssertTrue(message.contains(countText), "locale=\(targetLocale.identifier): \(message)", file: file, line: line)
            }
            resolvedMessages.append(message)
        }
        XCTAssertEqual(Set(resolvedMessages).count, locales.count, "ロケール間で同一文言になりました: \(resolvedMessages)", file: file, line: line)
    }
}
#endif
