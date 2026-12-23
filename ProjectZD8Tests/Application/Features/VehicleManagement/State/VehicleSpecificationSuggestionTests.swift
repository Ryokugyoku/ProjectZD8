import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleSpecificationSuggestion` の既定値・`Equatable`・`hasAnySpecificationValue`・`Confidence` 順序を検証します。
final class VehicleSpecificationSuggestionTests: XCTestCase {
    /// 既定引数での初期化時、確認必須が `true`・AI 生成フラグが `false` かつ空諸元であることを検証します。
    ///
    /// 責務: `requiresConfirmation` 既定 `true` および空状態での `hasAnySpecificationValue == false` を保証します。
    func testDefaultInitializationAndEmptySpecificationState() {
        let suggestion = VehicleSpecificationSuggestion(sourceKind: .offlineCatalog, confidence: .low)

        XCTAssertNil(suggestion.manufacturer)
        XCTAssertNil(suggestion.name)
        XCTAssertNil(suggestion.modelCode)
        XCTAssertNil(suggestion.engineModel)
        XCTAssertNil(suggestion.powertrain)
        XCTAssertTrue(suggestion.energySources.isEmpty)
        XCTAssertNil(suggestion.tankCapacityLiters)
        XCTAssertNil(suggestion.modelYear)
        XCTAssertEqual(suggestion.sourceKind, .offlineCatalog)
        XCTAssertNil(suggestion.sourceURL)
        XCTAssertEqual(suggestion.confidence, .low)
        XCTAssertTrue(suggestion.requiresConfirmation)
        XCTAssertFalse(suggestion.isAIGenerated)
        XCTAssertFalse(suggestion.hasAnySpecificationValue)
    }

    /// 各諸元フィールドが単独で設定された場合に `hasAnySpecificationValue` が `true` を返すことを検証します。
    ///
    /// 責務: 8 種の主要諸元フィールドそれぞれが有効値判定に寄与することを確認します。
    func testHasAnySpecificationValueDetectsEveryFieldIndividually() {
        let cases: [VehicleSpecificationSuggestion] = [
            VehicleSpecificationSuggestion(manufacturer: "Subaru", sourceKind: .offlineCatalog, confidence: .low),
            VehicleSpecificationSuggestion(name: "BRZ", sourceKind: .offlineCatalog, confidence: .low),
            VehicleSpecificationSuggestion(modelCode: "ZD8", sourceKind: .offlineCatalog, confidence: .low),
            VehicleSpecificationSuggestion(engineModel: "FA24", sourceKind: .offlineCatalog, confidence: .low),
            VehicleSpecificationSuggestion(powertrain: .combustion, sourceKind: .offlineCatalog, confidence: .low),
            VehicleSpecificationSuggestion(energySources: [.gasolinePremium], sourceKind: .offlineCatalog, confidence: .low),
            VehicleSpecificationSuggestion(tankCapacityLiters: 50.0, sourceKind: .offlineCatalog, confidence: .low),
            VehicleSpecificationSuggestion(modelYear: 2024, sourceKind: .offlineCatalog, confidence: .low),
        ]

        for item in cases {
            XCTAssertTrue(item.hasAnySpecificationValue)
        }
    }

    /// `Confidence` の `Comparable` 比較順序が `.low < .medium < .high` であることを検証します。
    ///
    /// 責務: 信頼度ランキングの大小関係と非反射性を保証します。
    func testConfidenceComparableOrdering() {
        XCTAssertLessThan(VehicleSpecificationSuggestion.Confidence.low, .medium)
        XCTAssertLessThan(VehicleSpecificationSuggestion.Confidence.medium, .high)
        XCTAssertLessThan(VehicleSpecificationSuggestion.Confidence.low, .high)
        XCTAssertFalse(VehicleSpecificationSuggestion.Confidence.high < .medium)
        XCTAssertFalse(VehicleSpecificationSuggestion.Confidence.medium < .medium)
    }

    /// `Equatable` 実装と `SourceKind` 全ケースの rawValue を検証します。
    ///
    /// 責務: 全プロパティ一致時の等価性、差異時の非等価性、およびソース種別識別子の固定値を確認します。
    func testEquatableAndSourceKindRawValues() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com/spec"))
        let lhs = VehicleSpecificationSuggestion(
            manufacturer: "Subaru",
            name: "BRZ",
            modelCode: "3BA-ZD8",
            engineModel: "FA24",
            powertrain: .combustion,
            energySources: [.gasolinePremium],
            tankCapacityLiters: 50.0,
            modelYear: 2023,
            sourceKind: .webTextLLM,
            sourceURL: url,
            confidence: .high,
            requiresConfirmation: true,
            isAIGenerated: true
        )
        let same = VehicleSpecificationSuggestion(
            manufacturer: "Subaru",
            name: "BRZ",
            modelCode: "3BA-ZD8",
            engineModel: "FA24",
            powertrain: .combustion,
            energySources: [.gasolinePremium],
            tankCapacityLiters: 50.0,
            modelYear: 2023,
            sourceKind: .webTextLLM,
            sourceURL: url,
            confidence: .high,
            requiresConfirmation: true,
            isAIGenerated: true
        )
        let different = VehicleSpecificationSuggestion(
            manufacturer: "Toyota",
            name: "GR86",
            modelCode: "3BA-ZN8",
            sourceKind: .webTextRules,
            sourceURL: url,
            confidence: .medium
        )

        XCTAssertEqual(lhs, same)
        XCTAssertNotEqual(lhs, different)
        let sourceKinds: [VehicleSpecificationSuggestion.SourceKind] = [
            .offlineCatalog,
            .vinDecoded,
            .documentOCRLLM,
            .documentOCRRules,
            .webTextLLM,
            .webTextRules,
            .nhtsaVPIC,
            .wikidata,
            .wikipedia,
        ]
        XCTAssertEqual(
            sourceKinds.map(\.rawValue),
            [
                "offlineCatalog",
                "vinDecoded",
                "documentOCRLLM",
                "documentOCRRules",
                "webTextLLM",
                "webTextRules",
                "nhtsaVPIC",
                "wikidata",
                "wikipedia",
            ]
        )

        let forcedURL = try XCTUnwrap(URL(string: "https://vpic.nhtsa.dot.gov/api/"))
        let enforced = different.withEnforcedSourceURL(forcedURL)
        XCTAssertEqual(enforced.sourceURL, forcedURL)
        XCTAssertTrue(enforced.requiresConfirmation)
    }
}
