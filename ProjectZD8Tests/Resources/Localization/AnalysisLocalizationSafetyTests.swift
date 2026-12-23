import Foundation
import XCTest
import ZD8Domain
@testable import ProjectZD8

/// 解析機能（`analysis.*`）の 3 言語ローカライズ網羅性・書式指定子整合・安全表現（`SessionAnalysisSafetyValidator` 準拠）を検証します。
@MainActor
final class AnalysisLocalizationSafetyTests: XCTestCase {
    /// Phase 4 で新規登録した `analysis.*` キーの接頭辞一覧です。
    private static let phase4Prefixes = [
        "analysis.hub.",
        "analysis.engine.",
        "analysis.thermal.",
        "analysis.drivetrain.",
        "analysis.driving.",
        "analysis.electrical.",
        "analysis.inspector.",
        "analysis.period_filter.",
        "analysis.weather_filter.",
        "analysis.weather_metric.",
        "analysis.maintenance.",
        "analysis.maintenance_domain.",
        "analysis.workspace.",
        "analysis.batch_download.",
        "analysis.preferences.",
        "analysis.common.",
        "analysis.detail."
    ]

    /// `AnalysisPresentationTextCatalog.allEntries` の全キーが `Localizable.xcstrings` に `ja` / `en` / `es` で翻訳済みであることを検証します。
    ///
    /// 責務: カタログ全キーの重複不在・3 言語非空・`state == "translated"`・未翻訳写しの不在を確認します。
    func testCatalogEntriesExistAndTranslatedInAllLanguages() throws {
        let entries = AnalysisPresentationTextCatalog.allEntries
        XCTAssertFalse(entries.isEmpty, "AnalysisPresentationTextCatalog.allEntries が空です")
        let keys = entries.map(\.key)
        let catalog = try LocalizableCatalogChecker()
        catalog.assertDistinct(keys, expectedCount: entries.count)
        catalog.assertAll(keys)

        let rawStrings = try loadRawStringsCatalog()
        for key in keys {
            try assertTranslatedStates(for: key, in: rawStrings)
        }
    }

    /// `AnalysisPresentationTextCatalog.text(for:language:)` が `Localizable.xcstrings` の `ja` / `en` と一致することを検証します。
    ///
    /// 責務: カタログ正本と `.xcstrings` の `ja` / `en` 文言に乖離がないことを保証します。
    func testCatalogTextMatchesLocalizableCatalogInJapaneseAndEnglish() throws {
        let catalog = try LocalizableCatalogChecker()
        for entry in AnalysisPresentationTextCatalog.allEntries {
            let jaCatalog = try XCTUnwrap(
                AnalysisPresentationTextCatalog.text(for: entry.key, language: .ja),
                "\(entry.key) の ja がカタログから解決できない"
            )
            let enCatalog = try XCTUnwrap(
                AnalysisPresentationTextCatalog.text(for: entry.key, language: .en),
                "\(entry.key) の en がカタログから解決できない"
            )
            XCTAssertEqual(catalog.translation(entry.key, language: "ja"), jaCatalog, "\(entry.key) [ja]")
            XCTAssertEqual(catalog.translation(entry.key, language: "en"), enCatalog, "\(entry.key) [en]")
        }
    }

    /// `Localizable.xcstrings` 内の全 `analysis.*` キーの `ja` / `en` が安全表現検査を通過することを検証します。
    ///
    /// 責務: 診断・故障断定・寿命予測・修理処方・健全ベースライン表現の混入を静的回帰で防止します。
    func testAllAnalysisKeysPassSessionAnalysisSafetyValidator() throws {
        let catalog = try LocalizableCatalogChecker()
        let keys = catalog.catalogKeys(prefix: "analysis.")
        XCTAssertFalse(keys.isEmpty, "analysis.* キーが存在しません")

        let validator = SessionAnalysisSafetyValidator()
        for key in keys {
            assertSafeTranslation(key: key, language: "ja", catalog: catalog, validator: validator)
            assertSafeTranslation(key: key, language: "en", catalog: catalog, validator: validator)
        }
    }

    /// 全 `analysis.*` キーで書式指定子・翻訳状態・未翻訳防止が保たれていることを検証します。
    ///
    /// 責務: `%lld` や `%@` 等の指定子一致、3 言語翻訳済み状態、日本語のままの未訳放置が無いことを確認します。
    func testAllAnalysisKeysHaveConsistentSpecifiersAndTranslatedState() throws {
        let catalog = try LocalizableCatalogChecker()
        let allKeys = catalog.catalogKeys(prefix: "analysis.")
        XCTAssertFalse(allKeys.isEmpty)
        catalog.assertAll(allKeys)

        let rawStrings = try loadRawStringsCatalog()
        let phase4Keys = allKeys.filter { key in
            Self.phase4Prefixes.contains { key.hasPrefix($0) }
        }
        XCTAssertFalse(phase4Keys.isEmpty)
        for key in phase4Keys {
            try assertTranslatedStates(for: key, in: rawStrings)
        }
    }

    /// `Localizable.xcstrings` の生 `strings` 辞書を読み込みます。
    ///
    /// 責務: `stringUnit.state == "translated"` の厳密検証用に JSON 辞書を取得します。
    private func loadRawStringsCatalog() throws -> [String: Any] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appendingPathComponent("ProjectZD8/Resources/Localization/Localizable.xcstrings")
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        return try XCTUnwrap((object as? [String: Any])?["strings"] as? [String: Any], "strings が読めない")
    }

    /// 指定キーが 3 言語とも非空かつ `state == "translated"` であることを検証します。
    ///
    /// 責務: `new` や `needs_review` のままの未確定エントリを検出します。
    private func assertTranslatedStates(for key: String, in rawStrings: [String: Any]) throws {
        let entry = try XCTUnwrap(rawStrings[key] as? [String: Any], "キーが存在しない: \(key)")
        let localizations = try XCTUnwrap(entry["localizations"] as? [String: Any], "localizations が無い: \(key)")
        for language in LocalizableCatalogChecker.languages {
            let langEntry = try XCTUnwrap(localizations[language] as? [String: Any], "\(key) [\(language)] が無い")
            let stringUnit = try XCTUnwrap(langEntry["stringUnit"] as? [String: Any], "\(key) [\(language)] stringUnit が無い")
            let state = stringUnit["state"] as? String
            let value = (stringUnit["value"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            XCTAssertEqual(state, "translated", "\(key) [\(language)] state が translated ではない")
            XCTAssertFalse(value.isEmpty, "\(key) [\(language)] が空")
        }
    }

    /// 指定キー・言語の訳が `SessionAnalysisSafetyValidator` を通過することを検証します。
    ///
    /// 責務: 禁止表現検出時にキー・言語・違反内容を明示して失敗させます。
    private func assertSafeTranslation(
        key: String,
        language: String,
        catalog: LocalizableCatalogChecker,
        validator: SessionAnalysisSafetyValidator
    ) {
        guard let text = catalog.translation(key, language: language) else {
            XCTFail("翻訳が取得できない: \(key) [\(language)]")
            return
        }
        if case let .rejected(violations) = validator.validate(text) {
            XCTFail("安全表現違反: \(key) [\(language)] '\(text)' -> \(violations)")
        }
    }
}
