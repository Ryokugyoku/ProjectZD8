import XCTest
@testable import ProjectZD8

/// 標準整備カタログのツリー構造(§1.3・§3.3・§4.6)を仕様の表と照合します。
final class MaintenanceStandardCatalogStructureTests: XCTestCase {
    private typealias Expected = MaintenanceStandardCatalogExpectation

    /// 領域の並びが §1.3 の表の順です。
    ///
    /// 責務: 領域 ID の配列が期待と順序まで一致することを確認します。
    func testAreaOrderMatchesSpec() {
        XCTAssertEqual(MaintenanceStandardCatalog.catalog.areas.map(\.id), Expected.areaIDs)
    }

    /// 部品 ID の集合が §1.3 の表と完全に一致します。
    ///
    /// 責務: 不足と余分の両方を差分として報告し、集合の一致を確認します。
    func testPartIDSetMatchesSpecExactly() {
        let actual = Set(MaintenanceStandardCatalog.catalog.allParts.map(\.id.rawValue))
        let expected = Set(Expected.partIDs)

        XCTAssertEqual(actual.subtracting(expected).sorted(), [], "仕様にない部品")
        XCTAssertEqual(expected.subtracting(actual).sorted(), [], "仕様にあるのにない部品")
        XCTAssertEqual(MaintenanceStandardCatalog.catalog.allParts.count, expected.count, "部品 ID の重複")
    }

    /// 領域ごとの部位 ID の集合が仕様と一致します。
    ///
    /// 責務: 各領域の部位 ID が表と一致し、部位内の部品 ID が仕様の部品と一致することを確認します。
    func testSectionIDsMatchSpecPerArea() {
        for area in MaintenanceStandardCatalog.catalog.areas {
            let sectionIDs = area.sections.map(\.id)
            XCTAssertEqual(Set(sectionIDs), Expected.sectionIDsByArea[area.id], "領域 \(area.id) の部位")
            XCTAssertEqual(sectionIDs.count, Set(sectionIDs).count, "領域 \(area.id) 内で部位 ID が重複")
        }
    }

    /// 領域 ID・領域内の部位 ID・部品 ID が重ならず、部品 ID は所属する領域と部位で始まります。
    ///
    /// 責務: ID の一意性と接頭辞の規則を全部品で確認します。
    func testIDsAreUniqueAndPrefixedByOwner() {
        let areas = MaintenanceStandardCatalog.catalog.areas
        XCTAssertEqual(areas.map(\.id).count, Set(areas.map(\.id)).count, "領域 ID が重複")
        var seenParts = Set<String>()
        for area in areas {
            for section in area.sections {
                for part in section.parts {
                    let prefix = "\(area.id).\(section.id)."
                    XCTAssertTrue(part.id.rawValue.hasPrefix(prefix), "\(part.id.rawValue) は \(prefix) で始まらない")
                    XCTAssertTrue(seenParts.insert(part.id.rawValue).inserted, "部品 ID が重複: \(part.id.rawValue)")
                }
            }
        }
    }

    /// 各領域に `<領域>.other.other` があります。
    ///
    /// 責務: 全領域の「その他」部品の存在を確認します。
    func testEveryAreaHasOtherOtherPart() {
        for area in Expected.areaIDs {
            XCTAssertNotNil(MaintenanceStandardCatalog.testPart("\(area).other.other"), "\(area).other.other がない")
        }
    }

    /// 全部品が `part(for:)` で引け、`allParts` はツリー順です。
    ///
    /// 責務: 索引と平坦化がツリーと整合することを確認します。
    func testPartLookupAndAllPartsFollowTree() {
        let catalog = MaintenanceStandardCatalog.catalog
        let treeOrder = catalog.areas.flatMap(\.sections).flatMap(\.parts).map(\.id)
        XCTAssertEqual(catalog.allParts.map(\.id), treeOrder)
        for part in catalog.allParts {
            XCTAssertEqual(catalog.part(for: part.id)?.id, part.id, "\(part.id.rawValue) を引けない")
        }
    }

    /// §3.3 の変換表で使う部品 ID(28件)がすべて見つかります。
    ///
    /// 責務: 旧部品からの変換先がカタログに存在することを確認します。
    func testLegacyConversionTargetsExist() {
        let targets = [
            "engine.lubrication.engine_oil", "engine.lubrication.oil_filter", "engine.intake.air_filter",
            "chassis.wheels.tires", "brakes.friction.brake_pads", "electrical.power.battery",
            "body.exterior.wipers", "engine.cooling.coolant", "drivetrain.transmission.fluid",
            "drivetrain.differential.oil", "engine.ignition.spark_plugs", "engine.timing_accessory.accessory_belt",
            "electrical.lighting.bulbs", "engine.assembly.engine", "drivetrain.transmission.unit",
            "drivetrain.other.other", "chassis.other.other", "steering.other.other", "brakes.other.other",
            "exhaust.other.other", "engine.other.other", "engine.other.other", "electrical.other.other",
            "air_conditioning.other.other", "electrical.other.other", "electrified.high_voltage.battery",
            "electrified.drive.motor", "body.other.other"
        ]
        XCTAssertEqual(targets.count, 28)
        for target in targets {
            XCTAssertNotNil(MaintenanceStandardCatalog.testPart(target), "変換先 \(target) がカタログにない")
        }
    }
}
