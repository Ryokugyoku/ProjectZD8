import Foundation
import XCTest
@testable import ZD8Domain

/// `MaintenancePartAnalysisDomainMapper` による標準カタログ全 89 部品のドメイン分類を検証します。
final class MaintenancePartAnalysisDomainMapperTests: XCTestCase {
    private static let expectedEngineIDs: Set<String> = [
        "engine.assembly.engine", "engine.bottom_end.crankshaft",
        "engine.bottom_end.connecting_rods", "engine.bottom_end.pistons_rings",
        "engine.bottom_end.bearings", "engine.top_end.cylinder_head",
        "engine.top_end.camshafts", "engine.top_end.valves",
        "engine.top_end.head_gasket", "engine.ignition.spark_plugs",
        "engine.ignition.ignition_coils", "engine.intake.air_filter",
        "engine.intake.throttle", "engine.fuel.fuel_filter",
        "engine.fuel.injectors", "engine.fuel.fuel_pump",
        "engine.lubrication.engine_oil", "engine.lubrication.oil_filter",
        "engine.lubrication.oil_pump", "engine.timing_accessory.timing_belt_chain",
        "engine.timing_accessory.accessory_belt", "engine.timing_accessory.tensioner",
        "engine.forced_induction.turbocharger", "exhaust.system.muffler",
        "exhaust.system.catalytic_converter", "exhaust.system.oxygen_sensors",
        "exhaust.system.gaskets"
    ]

    private static let expectedThermalIDs: Set<String> = [
        "engine.lubrication.engine_oil", "engine.cooling.coolant",
        "engine.cooling.radiator", "engine.cooling.water_pump",
        "engine.cooling.thermostat", "engine.cooling.hoses",
        "engine.forced_induction.intercooler"
    ]

    private static let expectedDrivetrainIDs: Set<String> = [
        "drivetrain.clutch.disc", "drivetrain.clutch.cover",
        "drivetrain.clutch.release_bearing", "drivetrain.clutch.fluid",
        "drivetrain.transmission.fluid", "drivetrain.transmission.unit",
        "drivetrain.differential.oil", "drivetrain.differential.lsd",
        "drivetrain.differential.unit", "drivetrain.shafts.drive_shafts",
        "drivetrain.shafts.cv_boots", "drivetrain.shafts.propeller_shaft"
    ]

    private static let expectedElectricalIDs: Set<String> = [
        "electrical.power.battery", "electrical.lighting.bulbs",
        "electrical.control.sensors", "electrical.control.ecu",
        "electrical.wiring.fuses_wiring", "electrical.accessories.aftermarket_electronics",
        "engine.timing_accessory.alternator", "electrified.high_voltage.battery",
        "electrified.drive.motor", "electrified.drive.inverter"
    ]

    /// 標準カタログ全 89 部品を走査し、4 解析ドメインの件数および全 ID 一致を検証します。
    ///
    /// 責務: `.engine` 27 件・`.thermalManagement` 7 件・`.drivetrain` 12 件・`.electrical` 10 件の完全一致を確認します。
    func testMapsAll89CatalogPartsAcrossFourDomainsWithExactCountsAndIDs() {
        let allParts = MaintenanceStandardCatalog.catalog.allParts
        XCTAssertEqual(allParts.count, 89)

        let allCatalogIDs = Set(allParts.map(\.id.rawValue))
        XCTAssertEqual(allCatalogIDs.count, 89)

        var collectedByDomain: [AnalysisMaintenanceDomain: Set<String>] = [
            .engine: [],
            .thermalManagement: [],
            .drivetrain: [],
            .electrical: []
        ]
        var unmappedIDs: Set<String> = []

        for part in allParts {
            let domainsFromString = MaintenancePartAnalysisDomainMapper.domains(for: part.id.rawValue)
            let domainsFromTyped = MaintenancePartAnalysisDomainMapper.domains(for: part.id)
            XCTAssertEqual(domainsFromString, domainsFromTyped)

            if domainsFromString.isEmpty {
                unmappedIDs.insert(part.id.rawValue)
            }
            for domain in domainsFromString {
                collectedByDomain[domain, default: []].insert(part.id.rawValue)
                XCTAssertTrue(MaintenancePartAnalysisDomainMapper.belongs(part.id.rawValue, to: domain))
            }
        }

        XCTAssertEqual(collectedByDomain[.engine]?.count, 27)
        XCTAssertEqual(collectedByDomain[.engine], Self.expectedEngineIDs)
        XCTAssertEqual(MaintenancePartAnalysisDomainMapper.partIDs(in: .engine), Self.expectedEngineIDs)

        XCTAssertEqual(collectedByDomain[.thermalManagement]?.count, 7)
        XCTAssertEqual(collectedByDomain[.thermalManagement], Self.expectedThermalIDs)
        XCTAssertEqual(MaintenancePartAnalysisDomainMapper.partIDs(in: .thermalManagement), Self.expectedThermalIDs)

        XCTAssertEqual(collectedByDomain[.drivetrain]?.count, 12)
        XCTAssertEqual(collectedByDomain[.drivetrain], Self.expectedDrivetrainIDs)
        XCTAssertEqual(MaintenancePartAnalysisDomainMapper.partIDs(in: .drivetrain), Self.expectedDrivetrainIDs)

        XCTAssertEqual(collectedByDomain[.electrical]?.count, 10)
        XCTAssertEqual(collectedByDomain[.electrical], Self.expectedElectricalIDs)
        XCTAssertEqual(MaintenancePartAnalysisDomainMapper.partIDs(in: .electrical), Self.expectedElectricalIDs)

        XCTAssertEqual(unmappedIDs.count, 34)
    }

    /// エンジンオイルが `.engine` と `.thermalManagement` の両ドメインに所属することを検証します。
    ///
    /// 責務: 共通消耗品 `engine.lubrication.engine_oil` の 2 ドメイン横断マッピングと他ドメイン非所属を確認します。
    func testEngineOilBelongsToBothEngineAndThermalManagement() {
        let oilID = "engine.lubrication.engine_oil"
        let domains = MaintenancePartAnalysisDomainMapper.domains(for: oilID)

        XCTAssertEqual(domains, [.engine, .thermalManagement])
        XCTAssertTrue(MaintenancePartAnalysisDomainMapper.belongs(oilID, to: .engine))
        XCTAssertTrue(MaintenancePartAnalysisDomainMapper.belongs(oilID, to: .thermalManagement))
        XCTAssertFalse(MaintenancePartAnalysisDomainMapper.belongs(oilID, to: .drivetrain))
        XCTAssertFalse(MaintenancePartAnalysisDomainMapper.belongs(oilID, to: .electrical))
    }

    /// 対象外 34 部品（足回り・ブレーキ・操舵・空調・車体・`*.other.other`）が空集合を返すことを検証します。
    ///
    /// 責務: 対象外領域と全領域の `other.other` が 4 ドメインのどれにも混入しないことを確認します。
    func testExcluded34PartsReturnEmptyDomainSet() {
        let allIDs = Set(MaintenanceStandardCatalog.catalog.allParts.map(\.id.rawValue))
        let mappedUnion = Self.expectedEngineIDs
            .union(Self.expectedThermalIDs)
            .union(Self.expectedDrivetrainIDs)
            .union(Self.expectedElectricalIDs)
        let excludedIDs = allIDs.subtracting(mappedUnion)

        XCTAssertEqual(excludedIDs.count, 34)

        let expectedExcludedPrefixes = ["chassis.", "brakes.", "steering.", "air_conditioning.", "body."]
        for prefix in expectedExcludedPrefixes {
            XCTAssertTrue(
                excludedIDs.contains { $0.hasPrefix(prefix) },
                "Expected excluded parts for prefix \(prefix)"
            )
        }
        XCTAssertTrue(excludedIDs.contains("engine.other.other"))
        XCTAssertTrue(excludedIDs.contains("drivetrain.other.other"))
        XCTAssertTrue(excludedIDs.contains("exhaust.other.other"))
        XCTAssertTrue(excludedIDs.contains("electrical.other.other"))
        XCTAssertTrue(excludedIDs.contains("electrified.other.other"))

        for excludedID in excludedIDs {
            XCTAssertTrue(
                MaintenancePartAnalysisDomainMapper.domains(for: excludedID).isEmpty,
                "Excluded part \(excludedID) unexpectedly mapped"
            )
        }
    }

    /// 未知・空の部品 ID に対して空集合と `false` を返し、ドメインローカライズキーが整合することを検証します。
    ///
    /// 責務: カタログ外の不正・未知識別子の安全無視と `AnalysisMaintenanceDomain` メタデータを確認します。
    func testUnknownPartIDsReturnEmptyAndDomainLocalizationKeysMatch() {
        for unknown in ["", "unknown.part.id", "engine.lubrication.unknown", "engine.lubrication.engine_oil "] {
            XCTAssertTrue(MaintenancePartAnalysisDomainMapper.domains(for: unknown).isEmpty)
            XCTAssertTrue(
                MaintenancePartAnalysisDomainMapper.domains(for: MaintenanceCatalogPartID(rawValue: unknown)).isEmpty
            )
            for domain in AnalysisMaintenanceDomain.allCases {
                XCTAssertFalse(MaintenancePartAnalysisDomainMapper.belongs(unknown, to: domain))
            }
        }

        for domain in AnalysisMaintenanceDomain.allCases {
            XCTAssertEqual(domain.localizationKey, "analysis.maintenance_domain.\(domain.rawValue)")
        }
    }
}
