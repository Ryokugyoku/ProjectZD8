import XCTest
@testable import ZD8Domain

/// OBDポーリング間引きプリセットの値・順序・識別子を検証します。
final class OBDPollingPresetTests: XCTestCase {
    /// `allCases` の並び順と各プリセットの `rawValue`・`id`・既定値を検証します。
    ///
    /// 責務: プリセット一覧の順序・永続化文字列・識別子・標準既定値が仕様どおりであることを確認します。
    func testPresetCasesRawValuesAndStandardDefault() {
        XCTAssertEqual(OBDPollingPreset.allCases, [.fast, .balanced, .comprehensive])
        XCTAssertEqual(OBDPollingPreset.standard, .balanced)

        XCTAssertEqual(OBDPollingPreset.fast.rawValue, "fast")
        XCTAssertEqual(OBDPollingPreset.balanced.rawValue, "balanced")
        XCTAssertEqual(OBDPollingPreset.comprehensive.rawValue, "comprehensive")

        for preset in OBDPollingPreset.allCases {
            XCTAssertEqual(preset.id, preset.rawValue)
            XCTAssertEqual(OBDPollingPreset(rawValue: preset.rawValue), preset)
        }
        XCTAssertNil(OBDPollingPreset(rawValue: "unknown"))
    }
}
