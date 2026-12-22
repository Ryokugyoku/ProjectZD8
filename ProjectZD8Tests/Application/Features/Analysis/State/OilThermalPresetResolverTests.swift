import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `OilThermalPresetResolver` の粘度・規格自動判定およびユーザー手動設定優先ルールを検証します。
final class OilThermalPresetResolverTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_000)

    /// 手動設定が存在する場合は整備記録より最優先されることを検証します。
    ///
    /// 責務: `userOverride` が整備記録の粘度推定を上書きすることを確認します。
    func testUserManualOverrideTakesPrecedenceOverMaintenanceMetadata() {
        let manual = OilThermalThresholdProfile(
            warningTemperatureCelsius: 118,
            severeTemperatureCelsius: 128,
            coldRunThresholdCelsius: 68,
            sourcePresetKind: .custom
        )
        let metadata = AnalysisOilMaintenanceMetadata(
            performedAt: baseDate,
            viscosityCode: "0w16",
            oilStandard: "ILSAC GF-6B"
        )

        let resolved = OilThermalPresetResolver.resolve(
            manualProfile: manual,
            maintenanceMetadata: metadata
        )

        XCTAssertEqual(resolved.source, .userOverride)
        XCTAssertEqual(resolved.profile, manual)
        XCTAssertEqual(resolved.matchedViscosity, "0w16")
    }

    /// 整備記録の各種 SAE 粘度および規格・キーワードから適切なプリセットが選ばれることを検証します。
    ///
    /// 責務: `0W-16` / `0W-20` / `5W-30` / `5W-40` / `10W-50` / レーシング規格の自動解決を確認します。
    func testMaintenanceViscosityAndStandardResolveExpectedPresets() {
        let cases: [(viscosity: String?, standard: String?, product: String?, expected: OilThermalPresetKind)] = [
            ("0w16", "API SP", nil, .lowViscosity),
            ("0W-20", "ILSAC GF-6A", nil, .standard),
            ("5W-30", "API SP", nil, .standard),
            ("5w40", "ACEA A3/B4", nil, .highViscosity),
            ("10W-50", "Full Synthetic", nil, .heavyDuty),
            ("5W-40", "Ester Racing", nil, .heavyDuty),
            (nil, "サーキット専用 エステル", nil, .heavyDuty),
            ("15w50", nil, "Motorsport 300V", .heavyDuty)
        ]

        for item in cases {
            let metadata = AnalysisOilMaintenanceMetadata(
                performedAt: baseDate,
                viscosityCode: item.viscosity,
                oilStandard: item.standard,
                productName: item.product
            )
            let resolved = OilThermalPresetResolver.resolve(
                manualProfile: nil,
                maintenanceMetadata: metadata
            )
            XCTAssertEqual(resolved.source, .maintenanceRecord)
            XCTAssertEqual(resolved.profile, .preset(for: item.expected), "viscosity=\(item.viscosity ?? "nil")")
        }
    }

    /// 手動設定・整備記録とも不在または解釈不能時は `.standard` へフォールバックすることを検証します。
    ///
    /// 責務: 欠損・未知文字列での安全な既定値返却を確認します。
    func testMissingOrUnrecognizedMetadataFallsBackToStandard() {
        let emptyResolved = OilThermalPresetResolver.resolve(
            manualProfile: nil,
            maintenanceMetadata: nil
        )
        XCTAssertEqual(emptyResolved.source, .defaultStandard)
        XCTAssertEqual(emptyResolved.profile, .standard)

        let unknownMetadata = AnalysisOilMaintenanceMetadata(
            performedAt: baseDate,
            viscosityCode: "unknown",
            oilStandard: "custom"
        )
        let unknownResolved = OilThermalPresetResolver.resolve(
            manualProfile: nil,
            maintenanceMetadata: unknownMetadata
        )
        XCTAssertEqual(unknownResolved.source, .defaultStandard)
        XCTAssertEqual(unknownResolved.profile, .standard)
        XCTAssertNil(OilThermalPresetResolver.parseHotViscosityGrade(from: "invalid"))
        XCTAssertNil(OilThermalPresetResolver.parseHotViscosityGrade(from: "OW-20"))
        XCTAssertNil(OilThermalPresetResolver.parseHotViscosityGrade(from: "W-40"))
        XCTAssertNil(OilThermalPresetResolver.parseHotViscosityGrade(from: "5W-"))
    }

    /// 混在文字列からの厳密粘度抽出、`specification` フォールバック、および各番手境界値を検証します。
    ///
    /// 責務: 英単語中の `W` への誤マッチ防止と `16/17`・`39/40`・`49/50`・`5W-30 + Racing` の仕様境界を確認します。
    func testMixedStringsSpecificationFallbackAndViscosityBoundaries() {
        XCTAssertEqual(OilThermalPresetResolver.parseHotViscosityGrade(from: "Low Ash 5W-40"), 40)
        XCTAssertEqual(OilThermalPresetResolver.parseHotViscosityGrade(from: "Water-free 5W-30"), 30)
        XCTAssertEqual(OilThermalPresetResolver.parseHotViscosityGrade(from: "SAE 5W-40"), 40)
        XCTAssertEqual(OilThermalPresetResolver.parseHotViscosityGrade(from: "LowSAPS 5W-40"), 40)

        let specFallbackMetadata = AnalysisOilMaintenanceMetadata(
            performedAt: baseDate,
            viscosityCode: nil,
            oilStandard: "API SP",
            productName: nil,
            specification: "Low Ash 5W-40 Synthetic"
        )
        let specResolved = OilThermalPresetResolver.resolve(
            manualProfile: nil,
            maintenanceMetadata: specFallbackMetadata
        )
        XCTAssertEqual(specResolved.source, .maintenanceRecord)
        XCTAssertEqual(specResolved.profile, .preset(for: .highViscosity))

        let boundaries: [(viscosity: String, standard: String?, expected: OilThermalPresetKind)] = [
            ("0W-16", nil, .lowViscosity),
            ("0W-17", nil, .standard),
            ("5W-39", nil, .standard),
            ("5W-40", nil, .highViscosity),
            ("10W-49", nil, .highViscosity),
            ("10W-50", nil, .heavyDuty),
            ("5W-30", "Racing", .standard)
        ]
        for item in boundaries {
            let metadata = AnalysisOilMaintenanceMetadata(
                performedAt: baseDate,
                viscosityCode: item.viscosity,
                oilStandard: item.standard
            )
            let resolved = OilThermalPresetResolver.resolve(manualProfile: nil, maintenanceMetadata: metadata)
            XCTAssertEqual(resolved.profile, .preset(for: item.expected), "boundary=\(item.viscosity)")
        }
    }
}
