import Foundation
import XCTest
@testable import ProjectZD8

/// `AccountSettings` の後方互換復号と設定列挙型の識別子を検証します。
@MainActor
final class AccountSettingsTests: XCTestCase {
    /// 旧 JSON（`showsExperimentalPIDs` および `automaticWeatherFetchEnabled` 欠落）からの復号既定値を検証します。
    ///
    /// 責務: 新設設定項目の欠落 JSON に対し安全な既定値（`showsExperimentalPIDs == false`, `automaticWeatherFetchEnabled == true`）が補完されることを確認します。
    func testDecodesLegacyJSONWithSafeDefaults() throws {
        let legacyJSON = Data(
            #"{"language":"japanese","appearance":"system","automaticSessionUploadEnabled":false}"#.utf8
        )
        let decoded = try JSONDecoder().decode(AccountSettings.self, from: legacyJSON)

        XCTAssertEqual(decoded.language, .japanese)
        XCTAssertEqual(decoded.appearance, .system)
        XCTAssertFalse(decoded.automaticSessionUploadEnabled)
        XCTAssertTrue(decoded.automaticWeatherFetchEnabled)
        XCTAssertFalse(decoded.showsExperimentalPIDs)
    }

    /// `showsExperimentalPIDs` を明示設定した往復エンコード・デコードが一致することを検証します。
    ///
    /// 責務: 全5フィールドが JSON 往復で欠落せず保持されることを確認します。
    func testCodableRoundTripsAllFieldsIncludingShowsExperimentalPIDs() throws {
        let original = AccountSettings(
            language: .spanish,
            appearance: .dark,
            automaticSessionUploadEnabled: true,
            automaticWeatherFetchEnabled: false,
            showsExperimentalPIDs: true
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(AccountSettings.self, from: data)

        XCTAssertEqual(decoded, original)
    }

    /// `SettingsLanguage` と `SettingsAppearance` の `Identifiable` 識別子とロケール識別子を検証します。
    ///
    /// 責務: 全ケースの `id` が `rawValue` と一致し、`localeIdentifier` が期待値に対応することを確認します。
    func testEnumIdentifiersAndLocaleIdentifiers() {
        XCTAssertEqual(SettingsLanguage.allCases.map(\.id), ["japanese", "english", "spanish"])
        XCTAssertEqual(SettingsLanguage.allCases.map(\.localeIdentifier), ["ja", "en", "es"])
        XCTAssertEqual(SettingsAppearance.allCases.map(\.id), ["system", "light", "dark"])
    }
}
