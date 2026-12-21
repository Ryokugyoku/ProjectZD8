import Foundation
import XCTest
@testable import ProjectZD8

/// Raw件数と容量を含む alert 本文の整形を検証します。
@MainActor
final class ConnectionHistoryRawSummaryMessageFormatterTests: XCTestCase {
    /// 書式キー、件数、容量を書式へ埋め込みます。
    ///
    /// 責務: 注入したローカライズ解決と容量表記で本文を組み立てることを確認します。
    func testTextEmbedsCountAndBytesIntoResolvedFormat() {
        var requestedKeys: [String] = []
        var requestedBytes: [Int64] = []
        let formatter = ConnectionHistoryRawSummaryMessageFormatter(
            localizedFormat: { key in
                requestedKeys.append(key)
                return "%lld records (%@)"
            },
            byteCountText: { bytes in
                requestedBytes.append(bytes)
                return "\(bytes) B"
            },
            locale: Locale(identifier: "en_US_POSIX")
        )

        XCTAssertEqual(formatter.text(formatKey: "format.key", recordCount: 12, byteCount: 2_048), "12 records (2048 B)")
        XCTAssertEqual(requestedKeys, ["format.key"])
        XCTAssertEqual(requestedBytes, [2_048])
    }

    /// 負のバイト数は0として容量表記へ渡します。
    ///
    /// 責務: 負値、0、正値の境界で容量表記へ渡す値を確認します。
    func testNegativeByteCountIsClampedToZero() {
        var requestedBytes: [Int64] = []
        let formatter = ConnectionHistoryRawSummaryMessageFormatter(
            localizedFormat: { _ in "%lld/%@" },
            byteCountText: { bytes in
                requestedBytes.append(bytes)
                return "\(bytes)"
            }
        )

        XCTAssertEqual(formatter.text(formatKey: "k", recordCount: 1, byteCount: -1), "1/0")
        XCTAssertEqual(formatter.text(formatKey: "k", recordCount: 1, byteCount: 0), "1/0")
        XCTAssertEqual(formatter.text(formatKey: "k", recordCount: 1, byteCount: 1), "1/1")
        XCTAssertEqual(requestedBytes, [0, 0, 1])
    }

    /// 既定の変換器は String Catalog と `ByteCountFormatter` の `.file` 表記を使います。
    ///
    /// 責務: 既定値が従来の View と同じ文字列を返すことを確認します。
    func testDefaultFormatterMatchesLegacyViewComposition() {
        let formatter = ConnectionHistoryRawSummaryMessageFormatter()
        let keys = ["history.raw.remove.safe.message", "history.raw.remove.warning.message", "history.delete.warning.message"]

        for key in keys {
            let format = String(localized: String.LocalizationValue(key))
            let bytes = ByteCountFormatter.string(fromByteCount: 4_096, countStyle: .file)
            let expected = String(format: format, locale: .autoupdatingCurrent, Int64(7), bytes)

            XCTAssertEqual(formatter.text(formatKey: key, recordCount: 7, byteCount: 4_096), expected, key)
            XCTAssertNotEqual(format, key, "String Catalog に \(key) が登録されていること")
        }
        XCTAssertEqual(formatter.locale, .autoupdatingCurrent)
    }

    /// `localized(_:)` が `ja` / `en` / `es` と既定ロケールで文言・容量を揃えて整形します。
    ///
    /// 責務: `localized(_:)` の各言語バンドル解決・実翻訳フレーズ埋め込み・負値バイト保護を確認します。
    func testLocalizedFactoryResolvesBundleAndByteCountAcrossLocales() {
        let cases: [(String, [(String, String)])] = [
            (
                "ja_JP",
                [
                    ("history.raw.remove.safe.message", "RawログはiCloudに保管済みです。この端末から1,234件（"),
                    ("history.raw.remove.warning.message", "iCloudへの保管を確認できません。Rawログ1,234件（"),
                    ("history.delete.warning.message", "このセッションとRawログ1,234件（")
                ]
            ),
            (
                "en_US",
                [
                    ("history.raw.remove.safe.message", "The raw log is stored in iCloud. Remove 1,234 raw records ("),
                    ("history.raw.remove.warning.message", "iCloud storage has not been confirmed. Removing 1,234 raw records ("),
                    ("history.delete.warning.message", "1,234 Raw records (")
                ]
            ),
            (
                "es_ES",
                [
                    ("history.raw.remove.safe.message", "El registro raw está guardado en iCloud. ¿Eliminar 1234 registros raw ("),
                    ("history.raw.remove.warning.message", "No se confirmó el almacenamiento en iCloud. Eliminar 1234 registros raw ("),
                    ("history.delete.warning.message", "Se eliminarán permanentemente 1234 registros raw (")
                ]
            )
        ]

        for (identifier, expectedPhrases) in cases {
            let locale = Locale(identifier: identifier)
            let localized = ConnectionHistoryRawSummaryMessageFormatter.localized(locale)
            let expectedBytes = Int64(1_500_000).formatted(.byteCount(style: .file).locale(locale))

            XCTAssertEqual(localized.locale, locale, identifier)
            for (key, phrase) in expectedPhrases {
                let text = localized.text(formatKey: key, recordCount: 1_234, byteCount: 1_500_000)
                XCTAssertNotEqual(text, key, "\(identifier): \(key)")
                XCTAssertTrue(text.contains(phrase), "\(identifier): \(key) -> \(text)")
                XCTAssertTrue(text.contains(expectedBytes), "\(identifier): \(key) -> \(text)")
            }

            let clamped = localized.text(formatKey: expectedPhrases[0].0, recordCount: 7, byteCount: -50)
            let zeroText = localized.text(formatKey: expectedPhrases[0].0, recordCount: 7, byteCount: 0)
            XCTAssertEqual(clamped, zeroText, identifier)
        }

        let currentLocalized = ConnectionHistoryRawSummaryMessageFormatter.localized(.autoupdatingCurrent)
        XCTAssertEqual(
            currentLocalized.text(formatKey: "history.raw.remove.safe.message", recordCount: 5, byteCount: 2_048),
            ConnectionHistoryRawSummaryMessageFormatter().text(formatKey: "history.raw.remove.safe.message", recordCount: 5, byteCount: 2_048)
        )
    }
}
