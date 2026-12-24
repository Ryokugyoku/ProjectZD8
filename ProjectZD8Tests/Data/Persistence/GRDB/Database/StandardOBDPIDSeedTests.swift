import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `StandardOBDPIDSeed` と `ZD8OBDPIDSeed` の改訂・共通指標キー・期待単位契約・ヘルプキー整合を検証します。
final class StandardOBDPIDSeedTests: XCTestCase {
    /// `StandardOBDPIDSeed` の全定義が `revision == 4`、5系統カテゴリ整合、および期待単位契約に合格することを検証します。
    ///
    /// 責務: 既存9キーの維持、37標準主要キーの `CanonicalMetricCatalog` 一致、および全167定義の `PIDDefinitionValidationPolicy` 通過を確認します。
    func testStandardSeedMeetsRevisionUnitContractAndCategoryHelpKeys() throws {
        let policy = PIDDefinitionValidationPolicy()
        let definitions = StandardOBDPIDSeed.definitions
        XCTAssertEqual(definitions.count, 167)

        for definition in definitions {
            XCTAssertEqual(definition.revision, 4)
            XCTAssertNoThrow(try policy.validate(definition), "PID \(definition.pid)")
            let expectedCategory = OBDPIDCategory.category(for: definition.request)
            XCTAssertEqual(definition.category, expectedCategory)
            XCTAssertEqual(definition.summaryKey, "obd.pid.help.\(expectedCategory.rawValue).summary")
            XCTAssertEqual(definition.highValueKey, "obd.pid.help.\(expectedCategory.rawValue).high")
            XCTAssertEqual(definition.lowValueKey, "obd.pid.help.\(expectedCategory.rawValue).low")
            XCTAssertEqual(definition.correlationKey, "obd.pid.help.\(expectedCategory.rawValue).correlation")
            if let key = definition.canonicalMetricKey {
                XCTAssertNotNil(CanonicalMetricCatalog.descriptor(for: key), "未知キー: \(key)")
            }
        }

        let keyedPIDs = Dictionary(
            uniqueKeysWithValues: definitions.compactMap { definition in
                definition.canonicalMetricKey.map { (UInt8(definition.pid), $0) }
            }
        )
        XCTAssertEqual(keyedPIDs.count, 37)
        XCTAssertEqual(keyedPIDs[0x05], "engine_coolant_temperature")
        XCTAssertEqual(keyedPIDs[0x0C], "engine_speed")
        XCTAssertEqual(keyedPIDs[0x0D], "vehicle_speed")
        XCTAssertEqual(keyedPIDs[0x0F], "intake_air_temperature")
        XCTAssertEqual(keyedPIDs[0x11], "absolute_throttle_position")
        XCTAssertEqual(keyedPIDs[0x42], "battery_voltage")
        XCTAssertEqual(keyedPIDs[0x5C], "engine_oil_temperature")
        XCTAssertEqual(keyedPIDs[0xA4], "current_gear")
        XCTAssertEqual(keyedPIDs[0xA6], "odometer")
    }

    /// `ZD8OBDPIDSeed` の検証済み5件と廃止定義の `canonicalMetricKey` および単位契約整合を検証します。
    ///
    /// 責務: 検証済み5件が `CanonicalMetricKey` と一致し、廃止定義（`21/02`, `21/17`）が `nil` かつ全件 `validate` 通過することを確認します。
    func testZD8SeedCanonicalMetricKeysAndDeprecatedExclusion() throws {
        let policy = PIDDefinitionValidationPolicy()
        let definitions = ZD8OBDPIDSeed.definitions

        for definition in definitions {
            XCTAssertNoThrow(try policy.validate(definition), "PID \(definition.service)/\(definition.pid)")
            if definition.isDeprecated {
                XCTAssertNil(definition.canonicalMetricKey)
            }
        }

        let deprecated = definitions.filter(\.isDeprecated)
        XCTAssertEqual(Set(deprecated.map { "\($0.service)-\($0.pid)" }), ["33-2", "33-23"])

        let verifiedKeys = Dictionary(
            uniqueKeysWithValues: definitions
                .filter { $0.verificationStatus == .verified && !$0.isDeprecated }
                .compactMap { def in def.canonicalMetricKey.map { (def.pid, $0) } }
        )
        XCTAssertEqual(
            verifiedKeys,
            [
                0x1029: CanonicalMetricKey.steeringAngle.rawValue,
                0x1233: CanonicalMetricKey.brakeSwitch.rawValue,
                0x10D2: CanonicalMetricKey.atFluidTemperature.rawValue,
                0x10E5: CanonicalMetricKey.odometer.rawValue,
                0x1298: CanonicalMetricKey.turbineSpeed.rawValue
            ]
        )

        // 従来標準9項目 + ZD8確認済み5件 = 14定義で odometer を共有しユニーク13キーになること
        let legacyStandardPIDs: Set<UInt16> = [0x05, 0x0C, 0x0D, 0x0F, 0x11, 0x42, 0x5C, 0xA4, 0xA6]
        let legacyStandardKeys = StandardOBDPIDSeed.definitions
            .filter { legacyStandardPIDs.contains($0.pid) }
            .compactMap(\.canonicalMetricKey)
        XCTAssertEqual(legacyStandardKeys.count, 9)
        XCTAssertEqual(legacyStandardKeys.count + verifiedKeys.count, 14)
        XCTAssertEqual(Set(legacyStandardKeys + Array(verifiedKeys.values)).count, 13)

        // 全標準37項目 + ZD8確認済み5件 = 42定義でユニーク41キーになること
        let allStandardKeys = StandardOBDPIDSeed.definitions.compactMap(\.canonicalMetricKey)
        XCTAssertEqual(allStandardKeys.count, 37)
        XCTAssertEqual(allStandardKeys.count + verifiedKeys.count, 42)
        XCTAssertEqual(Set(allStandardKeys + Array(verifiedKeys.values)).count, 41)
    }
}
