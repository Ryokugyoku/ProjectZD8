import XCTest
@testable import ZD8Domain

/// 標準整備カタログが使うローカライズキーの形(§4.5)と、`Localizable.xcstrings` の3言語の揃いを検証します。
final class MaintenanceStandardCatalogLocalizationTests: XCTestCase {
    /// キーとその期待する形です。`context` は失敗時にどの要素かを示します。
    private struct KeyEntry {
        let key: String
        let expected: String
        let context: String
    }

    private let catalog = MaintenanceStandardCatalog.catalog

    /// 期待値の表から求めた、領域・部位・部品のキー数です(項目と選択肢は含まない下限)。
    private var treeKeyCount: Int {
        let expectation = MaintenanceStandardCatalogExpectation.self
        let sections = expectation.sectionIDsByArea.values.map(\.count).reduce(0, +)
        return expectation.areaIDs.count + sections + expectation.partIDs.count
    }

    /// `maintenance.catalog.` を前置した期待キーつきのエントリを作ります。
    private func entry(_ key: String, _ suffix: String, _ context: String) -> KeyEntry {
        KeyEntry(key: key, expected: "maintenance.catalog.\(suffix)", context: context)
    }

    /// 領域・部位・部品のキーを集めます。
    private func treeEntries() -> [KeyEntry] {
        var entries: [KeyEntry] = []
        for area in catalog.areas {
            entries.append(entry(area.localizationKey, "area.\(area.id)", "領域 \(area.id)"))
            for section in area.sections {
                let id = "\(area.id).\(section.id)"
                entries.append(entry(section.localizationKey, "section.\(id)", "部位 \(id)"))
                for part in section.parts {
                    let partID = part.id.rawValue
                    entries.append(entry(part.localizationKey, "part.\(partID)", "部品 \(partID)"))
                }
            }
        }
        return entries
    }

    /// 項目と選択肢のキーを集めます。
    private func fieldEntries() -> [KeyEntry] {
        let typeFields = MaintenanceWorkType.allCases.flatMap { catalog.workTypeFields(for: $0) }
        let fields = catalog.allParts.flatMap(\.fields) + catalog.commonFields + typeFields
        var entries: [KeyEntry] = []
        for field in fields {
            let id = field.id.rawValue
            entries.append(entry(field.localizationKey, "field.\(id)", "項目 \(id)"))
            for option in field.kind.testOptions ?? [] {
                let optionID = "\(id).\(option.id)"
                entries.append(entry(option.localizationKey, "option.\(optionID)", "選択肢 \(optionID)"))
            }
        }
        return entries
    }

    /// `Localizable.xcstrings` の `strings` を読みます。
    private func loadStrings() throws -> [String: [String: Any]] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let url = root.appendingPathComponent("ProjectZD8/Resources/Localization/Localizable.xcstrings")
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        let strings = (object as? [String: Any])?["strings"] as? [String: [String: Any]]
        return try XCTUnwrap(strings, "strings を読めない")
    }

    /// 言語ごとの訳の状態と値を返します。なければ nil です。
    private func translation(_ entry: [String: Any]?, _ language: String) -> (state: String?, value: String?)? {
        let localizations = entry?["localizations"] as? [String: [String: Any]]
        guard let unit = localizations?[language]?["stringUnit"] as? [String: Any] else { return nil }
        return (unit["state"] as? String, unit["value"] as? String)
    }

    /// すべてのキーが §4.5 の形です。
    ///
    /// 責務: 領域・部位・部品・項目・選択肢のキーが規定の文字列と一致することを確認します。
    func testKeysFollowSpecFormat() {
        let entries = treeEntries() + fieldEntries()

        XCTAssertGreaterThanOrEqual(entries.count, treeKeyCount)
        for entry in entries {
            XCTAssertEqual(entry.key, entry.expected, "\(entry.context) のキー")
        }
    }

    /// すべてのキーが `Localizable.xcstrings` に ja・en・es の3言語で、`translated` かつ空でない値で入っています。
    ///
    /// 責務: カタログが使う全キーの3言語の揃いを、キーごとに報告しながら確認します。
    func testAllKeysAreTranslatedInThreeLanguages() throws {
        let strings = try loadStrings()
        let keys = Set((treeEntries() + fieldEntries()).map(\.key))

        XCTAssertGreaterThanOrEqual(keys.count, treeKeyCount)
        for key in keys.sorted() {
            for language in ["ja", "en", "es"] {
                let found = translation(strings[key], language)
                XCTAssertEqual(found?.state, "translated", "\(key) の \(language) が translated でない")
                XCTAssertFalse((found?.value ?? "").isEmpty, "\(key) の \(language) の値が空")
            }
        }
    }
}
