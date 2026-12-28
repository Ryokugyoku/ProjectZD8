import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `OBDPollingPresetSettingsSection` の選択肢・選択状態・文言キーを検証します。
final class OBDPollingPresetSettingsSectionTests: XCTestCase {
    /// 選択肢は fast・balanced・comprehensive の順で、選択中の値によらず全件含まれます。
    ///
    /// 責務: `presets` の内容と順序を確認します。
    func testPresetsAreAllPresetsInOrder() {
        for selected in OBDPollingPreset.allCases {
            let section = OBDPollingPresetSettingsSection(selectedPreset: selected)

            XCTAssertEqual(section.presets, [.fast, .balanced, .comprehensive])
            XCTAssertEqual(section.presets.map(\.rawValue), ["fast", "balanced", "comprehensive"])
        }
    }

    /// 選択中の値だけが選択状態です。
    ///
    /// 責務: 3つの選択中の値それぞれで、`isSelected` が1つだけ真になることを確認します。
    func testOnlySelectedPresetIsSelected() {
        for selected in OBDPollingPreset.allCases {
            let section = OBDPollingPresetSettingsSection(selectedPreset: selected)

            for candidate in OBDPollingPreset.allCases {
                XCTAssertEqual(
                    section.isSelected(candidate),
                    candidate == selected,
                    "selected=\(selected) candidate=\(candidate)"
                )
            }
        }
    }

    /// プリセットごとの表示名ローカライズキーは識別子を含む固定のキーです。
    ///
    /// 責務: `titleKey(for:)` の3つのキーをリテラルで確認します。
    func testTitleKeyPerPreset() {
        XCTAssertEqual(
            OBDPollingPresetSettingsSection.titleKey(for: .fast),
            "settings.polling_preset.preset.fast"
        )
        XCTAssertEqual(
            OBDPollingPresetSettingsSection.titleKey(for: .balanced),
            "settings.polling_preset.preset.balanced"
        )
        XCTAssertEqual(
            OBDPollingPresetSettingsSection.titleKey(for: .comprehensive),
            "settings.polling_preset.preset.comprehensive"
        )
    }

    /// プリセットごとの概要説明ローカライズキーは識別子を含む固定のキーです。
    ///
    /// 責務: `summaryKey(for:)` の3つのキーをリテラルで確認します。
    func testSummaryKeyPerPreset() {
        XCTAssertEqual(
            OBDPollingPresetSettingsSection.summaryKey(for: .fast),
            "settings.polling_preset.summary.fast"
        )
        XCTAssertEqual(
            OBDPollingPresetSettingsSection.summaryKey(for: .balanced),
            "settings.polling_preset.summary.balanced"
        )
        XCTAssertEqual(
            OBDPollingPresetSettingsSection.summaryKey(for: .comprehensive),
            "settings.polling_preset.summary.comprehensive"
        )
    }

    /// 見出し・説明の文言キーは固定です。
    ///
    /// 責務: 静的な2つの文言キーを確認します。
    func testStaticKeys() {
        XCTAssertEqual(OBDPollingPresetSettingsSection.titleKey, "settings.polling_preset.title")
        XCTAssertEqual(OBDPollingPresetSettingsSection.descriptionKey, "settings.polling_preset.description")
    }

    /// 同じ選択なら等価で、違えば等価でありません。
    ///
    /// 責務: `Equatable` が選択中の値を区別することを確認します。
    func testEqualityFollowsSelection() {
        XCTAssertEqual(
            OBDPollingPresetSettingsSection(selectedPreset: .comprehensive),
            OBDPollingPresetSettingsSection(selectedPreset: .comprehensive)
        )
        XCTAssertNotEqual(
            OBDPollingPresetSettingsSection(selectedPreset: .comprehensive),
            OBDPollingPresetSettingsSection(selectedPreset: .fast)
        )
    }
}
