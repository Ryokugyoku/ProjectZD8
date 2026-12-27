#if os(iOS)
import Foundation
import XCTest
@testable import ProjectZD8

/// 車両不明ログの警告本文整形 `IOSVehicleUnknownSessionWarningMessageFormatter` を検証します。
@MainActor
final class IOSVehicleUnknownSessionWarningMessageFormatterTests: XCTestCase {
    /// 検証対象のアプリ内対応ロケール一覧です。
    private let supportedLocales = ["ja", "en", "es"].map(Locale.init(identifier:))

    /// 非表示の警告および 0 件・負数件数からの生成時は全ロケールで `nil` を返します。
    ///
    /// 責務: `.hidden`・`count == 0`・`count == -1` の境界で本文が生成されないことを確認します。
    func testHiddenAndNonPositiveCountWarningsReturnNilAcrossAllLocales() {
        let hiddenVariants: [VehicleUnknownSessionWarning] = [
            .hidden,
            VehicleUnknownSessionWarning(count: 0),
            VehicleUnknownSessionWarning(count: -1)
        ]
        for targetLocale in supportedLocales {
            for warning in hiddenVariants {
                XCTAssertNil(
                    IOSVehicleUnknownSessionWarningMessageFormatter.message(for: warning, locale: targetLocale),
                    "locale=\(targetLocale.identifier), warning=\(warning)"
                )
            }
        }
    }

    /// 照会失敗の警告は `ja` / `en` / `es` でそれぞれ異なるローカライズ済み文言を返します。
    ///
    /// 責務: `.loadFailed` でキー名や `%` を残さず、3言語で異なる失敗案内文言へ変換されることを確認します。
    func testLoadFailedMessageSwitchesAcrossJaEnEs() throws {
        try assertDistinctLocalizedMessages(
            for: .loadFailed,
            expectedCountText: nil
        )
    }

    /// 1件（`.one`）と 2件以上（`.many`）の警告本文が `ja` / `en` / `es` でそれぞれ切り替わり件数を埋め込みます。
    ///
    /// 責務: 1件・2件（境界）・15件の各件数で書式指定子を残さず3言語とも異なる本文になることを確認します。
    func testSessionCountMessagesSwitchAcrossJaEnEsAndEmbedCounts() throws {
        try assertDistinctLocalizedMessages(for: .sessions(count: 1), expectedCountText: "1")
        try assertDistinctLocalizedMessages(for: .sessions(count: 2), expectedCountText: "2")
        try assertDistinctLocalizedMessages(for: .sessions(count: 15), expectedCountText: "15")
    }

    /// 1件と2件の境界で英語・スペイン語の単数形と複数形が切り替わることを検証します。
    ///
    /// 責務: `count == 1`（`.one`）と `count == 2`（`.many`）で数値以外のテンプレート語形も変化することを確認します。
    func testSingularAndPluralTemplatesDifferAtBoundaryInEnglishAndSpanish() throws {
        for identifier in ["en", "es"] {
            let targetLocale = Locale(identifier: identifier)
            let singular = try XCTUnwrap(
                IOSVehicleUnknownSessionWarningMessageFormatter.message(for: .sessions(count: 1), locale: targetLocale)
            )
            let plural = try XCTUnwrap(
                IOSVehicleUnknownSessionWarningMessageFormatter.message(for: .sessions(count: 2), locale: targetLocale)
            )
            XCTAssertNotEqual(
                singular.replacingOccurrences(of: "1", with: "2"),
                plural,
                "\(identifier) で1件と2件の単数/複数テンプレートが区別されていません"
            )
        }
    }

    /// 全対応ロケールで空文字・キー未解決・書式指定子残留がなく、3言語すべてが異なる文字列を返すことを検証します。
    ///
    /// 責務: 各ロケールの文字列解決と埋め込み件数の検証を一貫して行います。
    private func assertDistinctLocalizedMessages(
        for warning: VehicleUnknownSessionWarning,
        expectedCountText: String?,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let key = try XCTUnwrap(warning.messageKey, file: file, line: line)
        var resolvedMessages: [String] = []
        for targetLocale in supportedLocales {
            let message = try XCTUnwrap(
                IOSVehicleUnknownSessionWarningMessageFormatter.message(for: warning, locale: targetLocale),
                "locale=\(targetLocale.identifier)",
                file: file,
                line: line
            )
            XCTAssertFalse(message.isEmpty, "locale=\(targetLocale.identifier)", file: file, line: line)
            XCTAssertNotEqual(message, key, "locale=\(targetLocale.identifier)", file: file, line: line)
            XCTAssertFalse(message.contains("%"), "locale=\(targetLocale.identifier): \(message)", file: file, line: line)
            if let expectedCountText {
                XCTAssertTrue(
                    message.contains(expectedCountText),
                    "locale=\(targetLocale.identifier): \(message)",
                    file: file,
                    line: line
                )
            }
            resolvedMessages.append(message)
        }
        XCTAssertEqual(
            Set(resolvedMessages).count,
            supportedLocales.count,
            "ロケール間で同一文言になりました: \(resolvedMessages)",
            file: file,
            line: line
        )
    }
}
#endif
