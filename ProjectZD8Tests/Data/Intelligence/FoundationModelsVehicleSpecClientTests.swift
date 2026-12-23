import XCTest
@testable import ProjectZD8

/// `VehicleSpecificationExtractionOutput`・可用性・クライアントエラー DTO の仕様を検証します。
final class FoundationModelsVehicleSpecClientTests: XCTestCase {
    /// 中間出力 DTO の既定初期化と `Equatable` 比較を検証します。
    ///
    /// 責務: 未指定時の全フィールド既定値および値差異による等価性判定を確認します。
    func testExtractionOutputDefaultsAndEquatable() {
        let empty = VehicleSpecificationExtractionOutput()
        XCTAssertNil(empty.manufacturer)
        XCTAssertNil(empty.name)
        XCTAssertNil(empty.modelCode)
        XCTAssertNil(empty.engineModel)
        XCTAssertNil(empty.powertrainRawValue)
        XCTAssertTrue(empty.energySourceRawValues.isEmpty)
        XCTAssertNil(empty.tankCapacityLiters)
        XCTAssertNil(empty.modelYear)

        let filled = VehicleSpecificationExtractionOutput(
            manufacturer: "Subaru",
            name: "BRZ",
            modelCode: "3BA-ZD8",
            engineModel: "FA24",
            powertrainRawValue: "combustion",
            energySourceRawValues: ["gasolinePremium"],
            tankCapacityLiters: 50.0,
            modelYear: 2023
        )
        let same = VehicleSpecificationExtractionOutput(
            manufacturer: "Subaru",
            name: "BRZ",
            modelCode: "3BA-ZD8",
            engineModel: "FA24",
            powertrainRawValue: "combustion",
            energySourceRawValues: ["gasolinePremium"],
            tankCapacityLiters: 50.0,
            modelYear: 2023
        )
        XCTAssertEqual(filled, same)
        XCTAssertNotEqual(empty, filled)
    }

    /// 可用性 enum とエラー enum の全ケースが区別されることを検証します。
    ///
    /// 責務: SDK 非依存ステータスおよびエラー種別の網羅的な等価性を確認します。
    func testAvailabilityAndErrorEnumCases() {
        let availabilities: [FoundationModelsVehicleSpecClientAvailability] = [
            .available,
            .appleIntelligenceNotEnabled,
            .deviceNotEligible,
            .modelNotReady,
            .unavailable,
        ]
        XCTAssertEqual(Set(availabilities.map { String(describing: $0) }).count, 5)
        XCTAssertEqual(FoundationModelsVehicleSpecClientAvailability.available, .available)
        XCTAssertNotEqual(FoundationModelsVehicleSpecClientAvailability.available, .modelNotReady)

        XCTAssertEqual(FoundationModelsVehicleSpecClientError.assetsUnavailable, .assetsUnavailable)
        XCTAssertNotEqual(FoundationModelsVehicleSpecClientError.assetsUnavailable, .generationFailed)
    }
}
