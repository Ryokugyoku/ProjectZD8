import Foundation
@testable import ProjectZD8
import XCTest
import ZD8Domain

/// `AnalysisPresentationTextCatalog+Phase4` の登録整合性・安全表現・`Localizable.xcstrings`（`ja`/`en`/`es`）網羅性を検証します。
final class AnalysisPresentationTextCatalogPhase4Tests: XCTestCase {
    /// `AnalysisPresentationTextCatalog.allEntries` に `phase4Entries` の全件が重複なく含まれることを検証します。
    ///
    /// 責務: `phase4Entries` の非空性・キー重複不在・`allEntries` への全件組み込み・`text(for:language:)` 解決を確認します。
    func testAllEntriesIncludesAllPhase4EntriesWithoutDuplicates() {
        let phase4 = AnalysisPresentationTextCatalog.phase4Entries
        let all = AnalysisPresentationTextCatalog.allEntries

        XCTAssertFalse(phase4.isEmpty, "phase4Entries が空です")
        XCTAssertEqual(Set(phase4.map(\.key)).count, phase4.count, "phase4Entries に重複キーが存在します")
        XCTAssertEqual(Set(all.map(\.key)).count, all.count, "allEntries に重複キーが存在します")

        let allByKey = Dictionary(uniqueKeysWithValues: all.map { ($0.key, $0) })
        for entry in phase4 {
            let registered = allByKey[entry.key]
            XCTAssertNotNil(registered, "allEntries に Phase 4 キーが未登録です: \(entry.key)")
            XCTAssertEqual(registered?.ja, entry.ja, "\(entry.key) の ja が一致しません")
            XCTAssertEqual(registered?.en, entry.en, "\(entry.key) の en が一致しません")
            XCTAssertEqual(AnalysisPresentationTextCatalog.text(for: entry.key, language: .ja), entry.ja)
            XCTAssertEqual(AnalysisPresentationTextCatalog.text(for: entry.key, language: .en), entry.en)
        }
    }

    /// `phase4Entries` 全文言が `SessionAnalysisSafetyValidator` 違反 0 件であることを検証します。
    ///
    /// 責務: 日英すべての Phase 4 カタログ文言から故障断定・寿命予測・修理処方表現が排除されていることを確認します。
    func testPhase4EntriesPassSessionAnalysisSafetyValidator() {
        let validator = SessionAnalysisSafetyValidator()
        for entry in AnalysisPresentationTextCatalog.phase4Entries {
            assertSafe(entry.ja, label: "\(entry.key) [ja]", validator: validator)
            assertSafe(entry.en, label: "\(entry.key) [en]", validator: validator)
        }
    }

    /// `Localizable.xcstrings` を JSON 読込し、`phase4Entries` 全キーで `ja`/`en`/`es` の欠落 0 件および翻訳済み状態を検証します。
    ///
    /// 責務: カタログ全キーが `.xcstrings` に `ja`/`en`/`es` で登録済み・非空・`state == "translated"`・カタログ値一致であることを保証します。
    func testPhase4EntriesHaveZeroMissingTranslationsInLocalizableCatalog() throws {
        let strings = try loadLocalizableStringsDictionary()
        let validator = SessionAnalysisSafetyValidator()
        let requiredLanguages = ["ja", "en", "es"]

        for entry in AnalysisPresentationTextCatalog.phase4Entries {
            let rawEntry = try XCTUnwrap(strings[entry.key] as? [String: Any], "Localizable.xcstrings に未登録: \(entry.key)")
            let localizations = try XCTUnwrap(rawEntry["localizations"] as? [String: Any], "localizations が無い: \(entry.key)")

            var valuesByLang: [String: String] = [:]
            for language in requiredLanguages {
                let langObj = try XCTUnwrap(localizations[language] as? [String: Any], "\(entry.key) [\(language)] が欠落")
                let stringUnit = try XCTUnwrap(langObj["stringUnit"] as? [String: Any], "\(entry.key) [\(language)] stringUnit が欠落")
                XCTAssertEqual(stringUnit["state"] as? String, "translated", "\(entry.key) [\(language)] が translated ではありません")
                let value = try XCTUnwrap(stringUnit["value"] as? String, "\(entry.key) [\(language)] value が欠落")
                XCTAssertFalse(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(entry.key) [\(language)] が空文字です")
                valuesByLang[language] = value
                assertSafe(value, label: "xcstrings:\(entry.key) [\(language)]", validator: validator)
            }

            XCTAssertEqual(valuesByLang["ja"], entry.ja, "\(entry.key) の xcstrings(ja) とカタログ不一致")
            XCTAssertEqual(valuesByLang["en"], entry.en, "\(entry.key) の xcstrings(en) とカタログ不一致")
            XCTAssertNotEqual(valuesByLang["es"], entry.ja, "\(entry.key) [es] が日本語のまま未訳です")
        }
    }

    private func loadLocalizableStringsDictionary() throws -> [String: Any] {
        var current = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            let candidate = current.appendingPathComponent("ProjectZD8/Resources/Localization/Localizable.xcstrings")
            if FileManager.default.fileExists(atPath: candidate.path) {
                let data = try Data(contentsOf: candidate)
                let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                return try XCTUnwrap(root?["strings"] as? [String: Any], "strings 辞書を取得できません")
            }
            current = current.deletingLastPathComponent()
        }
        XCTFail("Localizable.xcstrings が見つかりません")
        return [:]
    }

    private func assertSafe(
        _ text: String,
        label: String,
        validator: SessionAnalysisSafetyValidator,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        if case let .rejected(violations) = validator.validate(text) {
            XCTFail("禁止表現検出 (\(label)): '\(text)' -> \(violations)", file: file, line: line)
        }
    }
}
