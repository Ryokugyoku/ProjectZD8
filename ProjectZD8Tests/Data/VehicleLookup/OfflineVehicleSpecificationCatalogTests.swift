import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `OfflineVehicleSpecificationCatalog` の辞書検索・VIN 検証・WMI/年式推定を検証します。
final class OfflineVehicleSpecificationCatalogTests: XCTestCase {
    private let catalog = OfflineVehicleSpecificationCatalog { 2026 }

    /// 型式コード検索の正規化（大文字小文字・前後空白・フル型式）と返却メタデータを検証します。
    ///
    /// 責務: `.offlineCatalog`・`.high` 信頼度・`requiresConfirmation == true`・`isAIGenerated == false` を確認します。
    func testLookupByNormalizedModelCode() async throws {
        let brzResults = try await catalog.lookupSpecifications(
            matching: VehicleSpecificationQuery(modelCode: "  3ba-zd8  ")
        )
        let brz = try XCTUnwrap(brzResults.first)
        XCTAssertEqual(brz.manufacturer, "Subaru")
        XCTAssertEqual(brz.name, "BRZ")
        XCTAssertEqual(brz.modelCode, "ZD8")
        XCTAssertEqual(brz.engineModel, "FA24")
        XCTAssertEqual(brz.powertrain, .combustion)
        XCTAssertEqual(brz.energySources, [.gasolinePremium])
        XCTAssertEqual(brz.tankCapacityLiters, 50.0)
        XCTAssertEqual(brz.sourceKind, .offlineCatalog)
        XCTAssertNil(brz.sourceURL)
        XCTAssertEqual(brz.confidence, .high)
        XCTAssertTrue(brz.requiresConfirmation)
        XCTAssertFalse(brz.isAIGenerated)

        let hachirokuResults = try await catalog.lookupSpecifications(
            matching: VehicleSpecificationQuery(modelCode: "dba-zn6")
        )
        XCTAssertEqual(hachirokuResults.first?.name, "86")
        XCTAssertEqual(hachirokuResults.first?.engineModel, "FA20")
    }

    /// 車種名（別名・日本語名・部分一致）とメーカー＋モデル年式の絞り込みを検証します。
    ///
    /// 責務: 別名一致・部分一致スコア順および年式範囲外除外が正しく機能することを確認します。
    func testLookupByNameAliasesAndManufacturerYearFilter() async throws {
        let miataResults = try await catalog.lookupSpecifications(
            matching: VehicleSpecificationQuery(name: "ロードスター")
        )
        XCTAssertEqual(miataResults.map(\.modelCode), ["ND5RC", "NDERC"])
        XCTAssertEqual(miataResults.first?.confidence, .medium)

        let civic2023 = try await catalog.lookupSpecifications(
            matching: VehicleSpecificationQuery(manufacturer: "Honda", name: "Civic", modelYear: 2023)
        )
        XCTAssertEqual(civic2023.map(\.modelCode), ["FL5"])
        XCTAssertEqual(civic2023.first?.modelYear, 2023)

        let civic2019 = try await catalog.lookupSpecifications(
            matching: VehicleSpecificationQuery(manufacturer: "Honda", name: "Civic", modelYear: 2019)
        )
        XCTAssertEqual(civic2019.map(\.modelCode), ["FK8"])

        let outOfRange = try await catalog.lookupSpecifications(
            matching: VehicleSpecificationQuery(modelCode: "ZD8", modelYear: 2015)
        )
        XCTAssertTrue(outOfRange.isEmpty)
    }

    /// 17 桁 VIN の形式検証（`I`/`O`/`Q` 拒否・桁数異常拒否・不正文字拒否）を検証します。
    ///
    /// 責務: 規格外 VIN 文字列を誤判定せず `nil` として弾くことを確認します。
    func testVINFormatValidationRejectsInvalidCharactersAndLengths() {
        XCTAssertNotNil(catalog.decodeVINIfValid(" jf1zd8a10n9001234 "))
        XCTAssertNil(catalog.decodeVINIfValid(nil))
        XCTAssertNil(catalog.decodeVINIfValid(""))
        XCTAssertNil(catalog.decodeVINIfValid("JF1ZD8A10N900123"))
        XCTAssertNil(catalog.decodeVINIfValid("JF1ZD8A10N90012345"))
        XCTAssertNil(catalog.decodeVINIfValid("JF1ZD8I10N9001234"))
        XCTAssertNil(catalog.decodeVINIfValid("JF1ZD8O10N9001234"))
        XCTAssertNil(catalog.decodeVINIfValid("JF1ZD8Q10N9001234"))
        XCTAssertNil(catalog.decodeVINIfValid("JF1ZD8A10N900123-"))
    }

    /// WMI メーカー推定・ISO 3779 10 桁目年式推定・30 年周期補正を検証します。
    ///
    /// 責務: 2010 年以降周期（7 桁目英字）と 1980 年周期（7 桁目数字）、および未来年 `-30` 補正を確認します。
    func testWMIManufacturerAndVINModelYearDecoding() {
        let brz2022 = catalog.decodeVINIfValid("JF1ZD8A10N9001234")
        XCTAssertEqual(brz2022?.manufacturer, "Subaru")
        XCTAssertEqual(brz2022?.modelYear, 2022)
        XCTAssertEqual(brz2022?.suggestion.sourceKind, .vinDecoded)
        XCTAssertEqual(brz2022?.suggestion.confidence, .medium)

        let porsche2002 = catalog.decodeVINIfValid("WP0AA29912S620001")
        XCTAssertEqual(porsche2002?.manufacturer, "Porsche")
        XCTAssertEqual(porsche2002?.modelYear, 2002)

        let wrappedYear = catalog.decodeVINIfValid("WP0AA2A91X1000001")
        XCTAssertEqual(wrappedYear?.manufacturer, "Porsche")
        XCTAssertEqual(wrappedYear?.modelYear, 1999)

        let unknownWMIVin = catalog.decodeVINIfValid("ZZZAA2A91N1000001")
        XCTAssertNil(unknownWMIVin?.manufacturer)
        XCTAssertEqual(unknownWMIVin?.modelYear, 2022)
        XCTAssertEqual(unknownWMIVin?.suggestion.confidence, .low)

        let unknownBoth = catalog.decodeVINIfValid("ZZZAA2A9101000001")
        XCTAssertNil(unknownBoth)
    }

    /// VIN 照合時のカタログ連携と、該当なし/空クエリ時の空配列返却・キャンセルを検証します。
    ///
    /// 責務: 重複 `.vinDecoded` の抑止、未知ブランド単独クエリでの非捏造、キャンセル伝播を確認します。
    func testLookupWithVINIntegrationEmptyResultsAndCancellation() async throws {
        let porsche2002Lookup = try await catalog.lookupSpecifications(
            matching: VehicleSpecificationQuery(vin: "WP0AA29912S620001")
        )
        XCTAssertEqual(porsche2002Lookup.count, 1)
        XCTAssertEqual(porsche2002Lookup.first?.sourceKind, .vinDecoded)
        XCTAssertEqual(porsche2002Lookup.first?.modelYear, 2002)

        let porsche2022VINOnly = try await catalog.lookupSpecifications(
            matching: VehicleSpecificationQuery(vin: "WP0AA2A91N1000001")
        )
        XCTAssertEqual(porsche2022VINOnly.count, 1)
        XCTAssertEqual(porsche2022VINOnly.first?.sourceKind, .vinDecoded)
        XCTAssertEqual(porsche2022VINOnly.first?.manufacturer, "Porsche")
        XCTAssertEqual(porsche2022VINOnly.first?.modelYear, 2022)
        XCTAssertEqual(porsche2022VINOnly.first?.confidence, .medium)

        let porscheWithModelCodeAndVIN = try await catalog.lookupSpecifications(
            matching: VehicleSpecificationQuery(vin: "WP0AA2A91N1000001", modelCode: "992")
        )
        XCTAssertTrue(porscheWithModelCodeAndVIN.contains {
            $0.sourceKind == .offlineCatalog && $0.modelCode == "992" && $0.modelYear == 2022
        })
        XCTAssertFalse(porscheWithModelCodeAndVIN.contains { $0.sourceKind == .vinDecoded })

        let mercedesOnlyVIN = try await catalog.lookupSpecifications(
            matching: VehicleSpecificationQuery(vin: "WDDHF8JB1EA123456")
        )
        XCTAssertEqual(mercedesOnlyVIN.count, 1)
        XCTAssertEqual(mercedesOnlyVIN.first?.sourceKind, .vinDecoded)
        XCTAssertEqual(mercedesOnlyVIN.first?.manufacturer, "Mercedes-Benz")
        XCTAssertEqual(mercedesOnlyVIN.first?.modelYear, 2014)

        let emptyQueryResults = try await catalog.lookupSpecifications(matching: VehicleSpecificationQuery())
        XCTAssertTrue(emptyQueryResults.isEmpty)

        let unknownModelResults = try await catalog.lookupSpecifications(
            matching: VehicleSpecificationQuery(modelCode: "UNKNOWN-9999", name: "UnknownCar")
        )
        XCTAssertTrue(unknownModelResults.isEmpty)

        let cancelledTask = Task {
            try await withTaskCancellationHandler {
                try await catalog.lookupSpecifications(matching: VehicleSpecificationQuery(modelCode: "ZD8"))
            } onCancel: {}
        }
        cancelledTask.cancel()
        do {
            _ = try await cancelledTask.value
            XCTFail("Expected CancellationError")
        } catch is CancellationError {
            // Expected
        }
    }

    /// 2 文字型式・1 文字車名別名での誤ヒット防止と日本語メーカー別名検索を検証します。
    ///
    /// 責務: `"ABCD"` での `"CD"` 誤一致防止、`"BRZ"` / `"Mazda3"` / `"CR-Z"` での `"Z"` 誤一致防止を確認します。
    func testBoundaryMatchesPreventFalseHitsOnShortAliasesAndModelCodes() async throws {
        let abcdResults = try await catalog.lookupSpecifications(
            matching: VehicleSpecificationQuery(modelCode: "ABCD")
        )
        XCTAssertTrue(abcdResults.isEmpty)

        let brzResults = try await catalog.lookupSpecifications(
            matching: VehicleSpecificationQuery(name: "BRZ")
        )
        XCTAssertEqual(Set(brzResults.map(\.name)), ["BRZ"])

        let mazda3Results = try await catalog.lookupSpecifications(
            matching: VehicleSpecificationQuery(name: "Mazda3")
        )
        XCTAssertTrue(mazda3Results.isEmpty)

        let crzResults = try await catalog.lookupSpecifications(
            matching: VehicleSpecificationQuery(name: "CR-Z")
        )
        XCTAssertTrue(crzResults.isEmpty)

        let exactZResults = try await catalog.lookupSpecifications(
            matching: VehicleSpecificationQuery(name: "Z")
        )
        XCTAssertEqual(exactZResults.map(\.modelCode), ["RZ34"])

        let fujiResults = try await catalog.lookupSpecifications(
            matching: VehicleSpecificationQuery(modelCode: "ZD8", manufacturer: "富士重工")
        )
        XCTAssertEqual(fujiResults.map(\.manufacturer), ["Subaru"])

        let singleCharManufacturer = try await catalog.lookupSpecifications(
            matching: VehicleSpecificationQuery(manufacturer: "S")
        )
        XCTAssertTrue(singleCharManufacturer.isEmpty)

        let vwResults = try await catalog.lookupSpecifications(
            matching: VehicleSpecificationQuery(manufacturer: "VW")
        )
        XCTAssertEqual(Set(vwResults.map(\.manufacturer)), ["Volkswagen"])
        XCTAssertTrue(vwResults.allSatisfy { $0.confidence == .low })

        let subaruOnlyResults = try await catalog.lookupSpecifications(
            matching: VehicleSpecificationQuery(manufacturer: "Subaru")
        )
        XCTAssertFalse(subaruOnlyResults.isEmpty)
        XCTAssertTrue(subaruOnlyResults.allSatisfy { $0.confidence == .low })

        let vinDenied = try await catalog.lookupSpecifications(
            matching: VehicleSpecificationQuery(vin: "JF1ZD8A10N9001234", allowVINTransmission: false)
        )
        let vinAllowed = try await catalog.lookupSpecifications(
            matching: VehicleSpecificationQuery(vin: "JF1ZD8A10N9001234", allowVINTransmission: true)
        )
        XCTAssertEqual(vinDenied, vinAllowed)
        XCTAssertEqual(vinDenied.map(\.sourceKind), [.vinDecoded])
        XCTAssertEqual(vinDenied.first?.manufacturer, "Subaru")
        XCTAssertEqual(vinDenied.first?.modelYear, 2022)
    }
}
