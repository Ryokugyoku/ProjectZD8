import XCTest
@testable import ProjectZD8

/// `GenerableVehicleSpecification` から中間出力 DTO への変換を検証します。
final class GenerableVehicleSpecificationTests: XCTestCase {
    #if canImport(FoundationModels)
    /// 全フィールド設定時および `nil` 時の `toExtractionOutput()` 変換を検証します。
    ///
    /// 責務: `@Generable` モデルの全プロパティが欠落なく `VehicleSpecificationExtractionOutput` へ写像されることを確認します。
    func testToExtractionOutputMapsAllFields() {
        let generable = GenerableVehicleSpecification(
            manufacturer: "Subaru",
            name: "BRZ",
            modelCode: "3BA-ZD8",
            engineModel: "FA24",
            powertrainRawValue: "combustion",
            energySourceRawValues: ["gasolinePremium"],
            tankCapacityLiters: 50.0,
            modelYear: 2024
        )
        let expected = VehicleSpecificationExtractionOutput(
            manufacturer: "Subaru",
            name: "BRZ",
            modelCode: "3BA-ZD8",
            engineModel: "FA24",
            powertrainRawValue: "combustion",
            energySourceRawValues: ["gasolinePremium"],
            tankCapacityLiters: 50.0,
            modelYear: 2024
        )
        XCTAssertEqual(generable.toExtractionOutput(), expected)

        let emptyGenerable = GenerableVehicleSpecification(
            manufacturer: nil,
            name: nil,
            modelCode: nil,
            engineModel: nil,
            powertrainRawValue: nil,
            energySourceRawValues: [],
            tankCapacityLiters: nil,
            modelYear: nil
        )
        XCTAssertEqual(emptyGenerable.toExtractionOutput(), VehicleSpecificationExtractionOutput())
    }
    #endif
}
