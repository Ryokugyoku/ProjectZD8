#if os(iOS)
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `IOSMaintenanceEditorFastenerChecklistView.formattedStepsSummary(of:locale:)` のロケール解決と段階締め要約を検証します。
@MainActor
final class IOSMaintenanceEditorFastenerChecklistViewTests: XCTestCase {
    /// 検証対象の言語ロケール一覧です。
    private let locales: [(code: String, locale: Locale)] = [
        ("ja", Locale(identifier: "ja")),
        ("en", Locale(identifier: "en")),
        ("es", Locale(identifier: "es"))
    ]

    /// 段階が空のときは全ロケールで空文字を返します。
    ///
    /// 責務: 空配列に対して `ja` / `en` / `es` いずれでも `""` が返ることを確認します。
    func testFormattedStepsSummaryWithEmptyStepsReturnsEmptyString() {
        for entry in locales {
            let result = IOSMaintenanceEditorFastenerChecklistView.formattedStepsSummary(of: [], locale: entry.locale)
            XCTAssertEqual(result, "", "空配列は空文字であるべき (\(entry.code))")
        }
    }

    /// トルク段階1件では矢印や未置換プレースホルダを含まない書式で返します。
    ///
    /// 責務: `[.torque(newtonMeters: 30)]` が `ja` / `en` / `es` いずれでも `"30 N·m"` となり、キーや `%@` が残らないことを確認します。
    func testFormattedStepsSummaryWithSingleTorqueStepFormatsAcrossLocales() {
        let steps: [MaintenanceTighteningStep] = [.torque(newtonMeters: 30)]
        for entry in locales {
            let result = IOSMaintenanceEditorFastenerChecklistView.formattedStepsSummary(of: steps, locale: entry.locale)
            XCTAssertEqual(result, "30 N·m", "\(entry.code)")
            XCTAssertFalse(result.contains("%@"), "\(entry.code)")
            XCTAssertFalse(result.contains("maintenance.fastener.step"), "\(entry.code)")
            XCTAssertFalse(result.contains(" → "), "\(entry.code)")
        }
    }

    /// 角度段階1件では矢印や未置換プレースホルダを含まない角度表記で返します。
    ///
    /// 責務: `[.angle(degrees: 90)]` が `ja` / `en` / `es` いずれでも `"90°"` となり、キーや `%@` が残らないことを確認します。
    func testFormattedStepsSummaryWithSingleAngleStepFormatsAcrossLocales() {
        let steps: [MaintenanceTighteningStep] = [.angle(degrees: 90)]
        for entry in locales {
            let result = IOSMaintenanceEditorFastenerChecklistView.formattedStepsSummary(of: steps, locale: entry.locale)
            XCTAssertEqual(result, "90°", "\(entry.code)")
            XCTAssertFalse(result.contains("%@"), "\(entry.code)")
            XCTAssertFalse(result.contains("maintenance.fastener.step"), "\(entry.code)")
            XCTAssertFalse(result.contains(" → "), "\(entry.code)")
        }
    }

    /// トルクと角度を混ぜた複数段階では指定順のまま矢印区切りで連結します。
    ///
    /// 責務: 複数段階（桁区切りなし大値含む）が `ja` / `en` / `es` で順序通りに `" → "` で連結されることを確認します。
    func testFormattedStepsSummaryWithMixedMultipleStepsPreservesOrderAndSeparator() {
        let steps: [MaintenanceTighteningStep] = [
            .torque(newtonMeters: 30),
            .angle(degrees: 90),
            .torque(newtonMeters: 1200)
        ]

        // `maintenance.fastener.step.{torque,angle}` は現在 ja/en/es 共通単位記号のため同一書式が期待値となる。
        for entry in locales {
            let result = IOSMaintenanceEditorFastenerChecklistView.formattedStepsSummary(of: steps, locale: entry.locale)
            XCTAssertEqual(result, "30 N·m → 90° → 1200 N·m", "\(entry.code)")
        }
    }
}
#endif
