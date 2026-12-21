#if os(macOS)
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MacOSGarageSidebarPresentation` の車両サブ行生成・欠損フォールバック・ロケール切替を検証します。
@MainActor
final class MacOSGarageSidebarPresentationTests: XCTestCase {
    /// スペック完備時の正常系とセッション数境界（0 / -1 / 1 / 23）および多言語ロケールを検証します。
    ///
    /// 責務: セッション数が 0 以下のときは単位付き件数を付与せず、1 件以上では `ja_JP` / `en_US` / `es_ES` の各単位で結合することを確認します。
    func testRowSubtitleSessionCountBoundariesAndLocales() {
        let vehicle = VehicleProfile(
            vin: "JF1ZD8A11P9000001",
            name: "BRZ",
            manufacturer: "スバル",
            engineModel: "FA20",
            modelYear: 2025
        )
        let japanese = Locale(identifier: "ja_JP")
        let english = Locale(identifier: "en_US")
        let spanish = Locale(identifier: "es_ES")

        XCTAssertEqual(
            MacOSGarageSidebarPresentation.rowSubtitle(
                for: vehicle,
                activity: VehicleActivitySummary(sessionCount: 0),
                locale: japanese
            ),
            "スバル • FA20 • 2025"
        )
        XCTAssertEqual(
            MacOSGarageSidebarPresentation.rowSubtitle(
                for: vehicle,
                activity: VehicleActivitySummary(sessionCount: -1),
                locale: japanese
            ),
            "スバル • FA20 • 2025"
        )
        XCTAssertEqual(
            MacOSGarageSidebarPresentation.rowSubtitle(
                for: vehicle,
                activity: VehicleActivitySummary(sessionCount: 1),
                locale: japanese
            ),
            "スバル • FA20 • 2025 • 1件"
        )
        XCTAssertEqual(
            MacOSGarageSidebarPresentation.rowSubtitle(
                for: vehicle,
                activity: VehicleActivitySummary(sessionCount: 23),
                locale: japanese
            ),
            "スバル • FA20 • 2025 • 23件"
        )
        XCTAssertEqual(
            MacOSGarageSidebarPresentation.rowSubtitle(
                for: vehicle,
                activity: VehicleActivitySummary(sessionCount: 1),
                locale: english
            ),
            "スバル • FA20 • 2025 • 1 sessions"
        )
        XCTAssertEqual(
            MacOSGarageSidebarPresentation.rowSubtitle(
                for: vehicle,
                activity: VehicleActivitySummary(sessionCount: 23),
                locale: english
            ),
            "スバル • FA20 • 2025 • 23 sessions"
        )
        XCTAssertEqual(
            MacOSGarageSidebarPresentation.rowSubtitle(
                for: vehicle,
                activity: VehicleActivitySummary(sessionCount: 23),
                locale: spanish
            ),
            "スバル • FA20 • 2025 • 23 sesiones"
        )
    }

    /// メーカー・エンジン型式・年式の部分欠損および全欠損時の識別子・ダッシュフォールバックを検証します。
    ///
    /// 責務: 一部欠損時は存在する項目のみ結合し、全欠損時は VIN → OBD 識別子 → `"—"` の順で基底文字列を決定することを確認します。
    func testRowSubtitleMissingSpecAndIdentifierFallbacks() {
        let english = Locale(identifier: "en_US")
        let activityFive = VehicleActivitySummary(sessionCount: 5)
        let activityZero = VehicleActivitySummary(sessionCount: 0)

        let noEngine = VehicleProfile(vin: "V1", name: "BRZ", manufacturer: "SUBARU", engineModel: " ", modelYear: 2025)
        XCTAssertEqual(
            MacOSGarageSidebarPresentation.rowSubtitle(for: noEngine, activity: activityFive, locale: english),
            "SUBARU • 2025 • 5 sessions"
        )

        let engineOnly = VehicleProfile(vin: "V2", name: "BRZ", manufacturer: "", engineModel: "FA24", modelYear: nil)
        XCTAssertEqual(
            MacOSGarageSidebarPresentation.rowSubtitle(for: engineOnly, activity: activityZero, locale: english),
            "FA24"
        )

        let vinFallback = VehicleProfile(vin: "JF1ZD8A11P9000001", name: "BRZ", manufacturer: " ", engineModel: "", modelYear: nil)
        XCTAssertEqual(
            MacOSGarageSidebarPresentation.rowSubtitle(for: vinFallback, activity: activityFive, locale: english),
            "JF1ZD8A11P9000001 • 5 sessions"
        )

        let obdFallback = VehicleProfile(vin: "", obdIdentifier: "OBD-99", name: "BRZ")
        XCTAssertEqual(
            MacOSGarageSidebarPresentation.rowSubtitle(for: obdFallback, activity: activityZero, locale: english),
            "OBD-99"
        )

        let allMissing = VehicleProfile(vin: " ", obdIdentifier: nil, name: "BRZ")
        XCTAssertEqual(
            MacOSGarageSidebarPresentation.rowSubtitle(for: allMissing, activity: activityZero, locale: english),
            "—"
        )
        XCTAssertEqual(
            MacOSGarageSidebarPresentation.rowSubtitle(for: allMissing, activity: activityFive, locale: english),
            "— • 5 sessions"
        )
    }

    /// 規定ロケール（`.autoupdatingCurrent`）と未対応ロケール・カスタムバンドルのフォールバック挙動を検証します。
    ///
    /// 責務: ロケールフォールバック時でもベース文字列と件数が欠落せず、カスタムバンドルが透過的に使われることを確認します。
    func testRowSubtitleDefaultLocaleAndFallbackBundle() {
        let vehicle = VehicleProfile(vin: "JF1ZD8", name: "BRZ", manufacturer: "SUBARU", engineModel: "FA24", modelYear: 2024)
        let activity = VehicleActivitySummary(sessionCount: 23)

        let autoResult = MacOSGarageSidebarPresentation.rowSubtitle(for: vehicle, activity: activity)
        XCTAssertTrue(autoResult.hasPrefix("SUBARU • FA24 • 2024 • "))
        XCTAssertTrue(autoResult.contains("23"))

        let unknownLocaleResult = MacOSGarageSidebarPresentation.rowSubtitle(
            for: vehicle,
            activity: activity,
            locale: Locale(identifier: "zz_ZZ")
        )
        XCTAssertTrue(unknownLocaleResult.hasPrefix("SUBARU • FA24 • 2024 • "))
        XCTAssertTrue(unknownLocaleResult.contains("23"))

        let customBundle = Bundle(for: MacOSGarageSidebarPresentationTests.self)
        let customResult = MacOSGarageSidebarPresentation.rowSubtitle(
            for: vehicle,
            activity: activity,
            locale: Locale(identifier: "ja_JP"),
            bundle: customBundle
        )
        XCTAssertEqual(customResult, "SUBARU • FA24 • 2024 • garage.sidebar.session_count 23")
    }
}
#endif
