import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 損傷の5つの列挙の `localizationKey` の形と、`Localizable.xcstrings` の3言語の揃いを検証します。
final class MaintenanceDamagePresentationTextTests: XCTestCase {
    /// 期待するキーの組です。`context` は失敗時にどの値かを示します。
    private struct KeyEntry {
        let key: String
        let expected: String
        let context: String
    }

    private func entries<E: CaseIterable & RawRepresentable>(
        _: E.Type, group: String, key: (E) -> String
    ) -> [KeyEntry] where E.RawValue == String {
        E.allCases.map { KeyEntry(key: key($0), expected: "maintenance.damage.\(group).\($0.rawValue)", context: "\(group) \($0.rawValue)") }
    }

    private func allEntries() -> [KeyEntry] {
        entries(MaintenanceDamageLocation.self, group: "location") { $0.localizationKey }
            + entries(MaintenanceDamageKind.self, group: "kind") { $0.localizationKey }
            + entries(MaintenanceDamageSize.self, group: "size") { $0.localizationKey }
            + entries(MaintenanceDamageCause.self, group: "cause") { $0.localizationKey }
            + entries(MaintenanceDamageStatus.self, group: "status") { $0.localizationKey }
    }

    private func loadStrings() throws -> [String: [String: Any]] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appendingPathComponent("ProjectZD8/Resources/Localization/Localizable.xcstrings")
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        let strings = (object as? [String: Any])?["strings"] as? [String: [String: Any]]
        return try XCTUnwrap(strings, "strings を読めない")
    }

    /// 代表のキーは、手で書いた文字列と一致します。
    ///
    /// 責務: 規則(接頭辞+raw value)に頼らず、仕様の文字列を直接確認します。
    func testRepresentativeKeys() {
        XCTAssertEqual(MaintenanceDamageLocation.leftFrontDoor.localizationKey, "maintenance.damage.location.left_front_door")
        XCTAssertEqual(MaintenanceDamageLocation.wheels.localizationKey, "maintenance.damage.location.wheels")
        XCTAssertEqual(MaintenanceDamageKind.doorDing.localizationKey, "maintenance.damage.kind.door_ding")
        XCTAssertEqual(MaintenanceDamageKind.paintPeel.localizationKey, "maintenance.damage.kind.paint_peel")
        XCTAssertEqual(MaintenanceDamageSize.medium.localizationKey, "maintenance.damage.size.medium")
        XCTAssertEqual(MaintenanceDamageCause.hitAndRun.localizationKey, "maintenance.damage.cause.hit_and_run")
        XCTAssertEqual(MaintenanceDamageStatus.repairScheduled.localizationKey, "maintenance.damage.status.repair_scheduled")
    }

    /// 全ケースのキーが「接頭辞+raw value」の形です。
    ///
    /// 責務: 5つの列挙の全ケースの形を確認します。
    func testAllKeysFollowPrefixPlusRawValue() {
        let all = allEntries()

        XCTAssertEqual(all.count, 18 + 7 + 3 + 4 + 3)
        for entry in all {
            XCTAssertEqual(entry.key, entry.expected, entry.context)
        }
        XCTAssertEqual(Set(all.map(\.key)).count, all.count)
    }

    /// 全キーが `Localizable.xcstrings` に ja・en・es で、`translated` かつ空でない値で入っています。
    ///
    /// 責務: 3言語の揃いを確認します。
    func testAllKeysExistInThreeLanguages() throws {
        let strings = try loadStrings()

        for entry in allEntries() {
            let localizations = strings[entry.key]?["localizations"] as? [String: [String: Any]]
            XCTAssertNotNil(localizations, "\(entry.context): キーがありません")
            for language in ["ja", "en", "es"] {
                let unit = localizations?[language]?["stringUnit"] as? [String: Any]
                XCTAssertEqual(unit?["state"] as? String, "translated", "\(entry.context) \(language)")
                XCTAssertFalse((unit?["value"] as? String ?? "").isEmpty, "\(entry.context) \(language) の値")
            }
        }
    }
}
