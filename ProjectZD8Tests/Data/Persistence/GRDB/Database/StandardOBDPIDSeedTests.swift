import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `StandardOBDPIDSeed` と `ZD8OBDPIDSeed` の改訂・カテゴリ分類・期待単位契約・DB上書き更新を検証します。
@MainActor
final class StandardOBDPIDSeedTests: XCTestCase {
    /// `StandardOBDPIDSeed` 全167件の `revision == 5`、90件系統別内訳・77件未分類、および単位/ヘルプ整合を検証します。
    ///
    /// 責務: 数式確認済み87件＋`0x67, 0x78, 0x79`（`.thermalManagement`）が90件系統内訳を満たし、残り77件が `nil` と未確認ヘルプを持つことを確認します。
    func testStandardSeedMeetsRevisionUnitContractAndCategoryHelpKeys() throws {
        let policy = PIDDefinitionValidationPolicy()
        let definitions = StandardOBDPIDSeed.definitions
        XCTAssertEqual(definitions.count, 167)

        var countsByCategory: [OBDPIDCategory: Int] = [:]
        var unconfirmedCount = 0
        var formulaCount = 0
        var formulaLessCategorized: [UInt16: OBDPIDCategory] = [:]

        for definition in definitions {
            XCTAssertEqual(definition.revision, 5)
            XCTAssertNoThrow(try policy.validate(definition), "PID \(definition.pid)")
            try assertCanonicalKeyAndExpectedHelpKeys(definition)

            if definition.formula != nil {
                formulaCount += 1
            }
            if let category = definition.category {
                countsByCategory[category, default: 0] += 1
                if definition.formula == nil {
                    formulaLessCategorized[definition.pid] = category
                }
            } else {
                unconfirmedCount += 1
                XCTAssertNil(definition.formula)
            }
        }

        XCTAssertEqual(formulaCount, 87)
        XCTAssertEqual(
            formulaLessCategorized,
            [0x67: .thermalManagement, 0x78: .thermalManagement, 0x79: .thermalManagement]
        )
        XCTAssertEqual(
            countsByCategory,
            [.engine: 54, .thermalManagement: 11, .drivetrain: 12, .electrical: 13]
        )
        XCTAssertEqual(countsByCategory.values.reduce(0, +), 90)
        XCTAssertEqual(unconfirmedCount, 77)
        assertStandardCanonicalKeysAndElectricalBoundary(definitions)
    }

    /// 未確認 PID 用ヘルプキー 4 種が `Localizable.xcstrings` の ja / en / es 全 3 言語に実在することを検証します。
    ///
    /// 責務: `StandardOBDPIDSeed` の未分類定義が参照する `obd.pid.help.unconfirmed.*` の翻訳欠落・未訳・書式不一致がないことを確認します。
    func testUnconfirmedHelpKeysExistInAllThreeLanguages() throws {
        let sample = try XCTUnwrap(StandardOBDPIDSeed.definitions.first { $0.category == nil })
        let keys = [
            sample.summaryKey,
            sample.highValueKey,
            sample.lowValueKey,
            sample.correlationKey
        ]
        XCTAssertEqual(
            keys,
            [
                "obd.pid.help.unconfirmed.summary",
                "obd.pid.help.unconfirmed.high",
                "obd.pid.help.unconfirmed.low",
                "obd.pid.help.unconfirmed.correlation"
            ]
        )
        try LocalizableCatalogChecker().assertAll(keys)
    }

    /// `ZD8OBDPIDSeed` の非廃止54件（4輪車輪速4件 `revision == 4`・他50件 `revision == 3`・5系統内訳）と廃止2件（`revision == 2`）を検証します。
    ///
    /// 責務: 非廃止54件が `resolveOptional(for:)` で非 `nil` の5系統（案Aにより4輪車輪速は `.drivingBehavior`）に分類され、廃止2件が `revision == 2` を維持することを確認します。
    func testZD8SeedCanonicalMetricKeysAndDeprecatedExclusion() throws {
        let policy = PIDDefinitionValidationPolicy()
        let definitions = ZD8OBDPIDSeed.definitions
        XCTAssertEqual(definitions.count, 56)

        for definition in definitions {
            XCTAssertNoThrow(try policy.validate(definition), "PID \(definition.service)/\(definition.pid)")
        }

        let deprecated = definitions.filter(\.isDeprecated)
        XCTAssertEqual(Set(deprecated.map { "\($0.service)-\($0.pid)" }), ["33-2", "33-23"])
        for item in deprecated {
            XCTAssertEqual(item.revision, 2)
            XCTAssertNil(item.canonicalMetricKey)
            XCTAssertNil(item.category)
        }

        let active = definitions.filter { !$0.isDeprecated }
        XCTAssertEqual(active.count, 54)
        XCTAssertEqual(active.filter { $0.verificationStatus == .verified }.count, 5)
        XCTAssertEqual(active.filter { $0.verificationStatus == .experimental }.count, 49)

        let wheelSpeedPIDs: Set<UInt16> = [0x1024, 0x1025, 0x1026, 0x1027]
        var countsByCategory: [OBDPIDCategory: Int] = [:]
        for item in active {
            let expectedRevision = wheelSpeedPIDs.contains(item.pid) ? 4 : 3
            XCTAssertEqual(item.revision, expectedRevision, "PID \(item.pid)")
            let resolved = try XCTUnwrap(OBDPIDCategoryResolver.resolveOptional(for: item))
            if wheelSpeedPIDs.contains(item.pid) {
                XCTAssertEqual(item.category, .drivingBehavior)
                XCTAssertEqual(resolved, .drivingBehavior)
            }
            countsByCategory[resolved, default: 0] += 1
        }
        XCTAssertEqual(
            countsByCategory,
            [
                .engine: 31,
                .thermalManagement: 2,
                .drivetrain: 3,
                .drivingBehavior: 11,
                .electrical: 7
            ]
        )

        assertZD8VerifiedKeysAndUniqueCount(active)
    }

    /// 旧 revision（標準 `4`、ZD8 `2` および 4輪車輪速 `3`）で別カテゴリ登録済みの DB へ新シードを `install` し上書き更新されることを検証します。
    ///
    /// 責務: 新 revision（標準 `5`、ZD8 `3` / 4輪車輪速 `4`）の適用で標準・ZD8の全カテゴリと未確認ヘルプキーが期待通りに更新されることを確認します。
    func testInstallUpdatesCategoryAndRevisionFromLegacyRevisions() throws {
        let repository = try GRDBOBDPIDDefinitionRepository(databaseQueue: DatabaseQueue())
        let wheelSpeedPIDs: Set<UInt16> = [0x1024, 0x1025, 0x1026, 0x1027]
        let legacyStandard = StandardOBDPIDSeed.definitions.map { makeLegacyDefinition($0, revision: 4, category: .drivingBehavior) }
        let legacyZD8 = ZD8OBDPIDSeed.definitions.map { def in
            let wrongCategory: OBDPIDCategory = def.category == .electrical ? .drivingBehavior : .electrical
            let legacyRevision = wheelSpeedPIDs.contains(def.pid) ? 3 : 2
            return def.isDeprecated ? def : makeLegacyDefinition(def, revision: legacyRevision, category: wrongCategory)
        }

        try repository.upsertAll(legacyStandard)
        try repository.upsertAll(legacyZD8)

        try StandardOBDPIDSeed.install(into: repository)
        try ZD8OBDPIDSeed.install(into: repository)

        for expected in StandardOBDPIDSeed.definitions {
            let stored = try XCTUnwrap(repository.definition(service: expected.service, pid: expected.pid, header: expected.header))
            XCTAssertEqual(stored.revision, 5)
            XCTAssertEqual(stored.category, expected.category)
            XCTAssertEqual(stored.summaryKey, expected.summaryKey)
            XCTAssertEqual(stored.highValueKey, expected.highValueKey)
            XCTAssertEqual(stored.lowValueKey, expected.lowValueKey)
            XCTAssertEqual(stored.correlationKey, expected.correlationKey)
        }

        for expected in ZD8OBDPIDSeed.definitions {
            let stored = try XCTUnwrap(repository.definition(service: expected.service, pid: expected.pid, header: expected.header))
            let expectedRevision = expected.isDeprecated ? 2 : (wheelSpeedPIDs.contains(expected.pid) ? 4 : 3)
            XCTAssertEqual(stored.revision, expectedRevision)
            XCTAssertEqual(stored.category, expected.category)
            XCTAssertEqual(stored.isDeprecated, expected.isDeprecated)
        }
    }

    private func assertCanonicalKeyAndExpectedHelpKeys(_ definition: OBDPIDDefinition) throws {
        let helpKey = definition.category?.rawValue ?? "unconfirmed"
        XCTAssertEqual(definition.summaryKey, "obd.pid.help.\(helpKey).summary")
        XCTAssertEqual(definition.highValueKey, "obd.pid.help.\(helpKey).high")
        XCTAssertEqual(definition.lowValueKey, "obd.pid.help.\(helpKey).low")
        XCTAssertEqual(definition.correlationKey, "obd.pid.help.\(helpKey).correlation")
        if let key = definition.canonicalMetricKey {
            let descriptor = try XCTUnwrap(CanonicalMetricCatalog.descriptor(for: key), "未知キー: \(key)")
            XCTAssertEqual(descriptor.category, definition.category, "PID \(definition.pid) key=\(key)")
        }
    }

    private func assertStandardCanonicalKeysAndElectricalBoundary(_ definitions: [OBDPIDDefinition]) {
        let keyedPIDs = Dictionary(
            uniqueKeysWithValues: definitions.compactMap { def in def.canonicalMetricKey.map { (UInt8(def.pid), $0) } }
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

        let byPID = Dictionary(uniqueKeysWithValues: definitions.map { ($0.pid, $0) })
        let electrical13: [UInt16] = [0x1F, 0x21, 0x2F, 0x30, 0x31, 0x33, 0x42, 0x46, 0x4D, 0x4E, 0x52, 0x5B, 0xA6]
        for pid in electrical13 {
            XCTAssertEqual(byPID[pid]?.category, .electrical)
        }
        for unconfirmedPID: UInt16 in [0x00, 0x01, 0x20, 0x64, 0xC0] {
            XCTAssertNil(byPID[unconfirmedPID]?.category)
        }
    }

    private func assertZD8VerifiedKeysAndUniqueCount(_ activeDefinitions: [OBDPIDDefinition]) {
        let verifiedKeys = Dictionary(
            uniqueKeysWithValues: activeDefinitions
                .filter { $0.verificationStatus == .verified }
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

        let legacyStandardPIDs: Set<UInt16> = [0x05, 0x0C, 0x0D, 0x0F, 0x11, 0x42, 0x5C, 0xA4, 0xA6]
        let legacyStandardKeys = StandardOBDPIDSeed.definitions
            .filter { legacyStandardPIDs.contains($0.pid) }
            .compactMap(\.canonicalMetricKey)
        XCTAssertEqual(legacyStandardKeys.count, 9)
        XCTAssertEqual(Set(legacyStandardKeys + Array(verifiedKeys.values)).count, 13)

        let allStandardKeys = StandardOBDPIDSeed.definitions.compactMap(\.canonicalMetricKey)
        XCTAssertEqual(allStandardKeys.count, 37)
        XCTAssertEqual(allStandardKeys.count + verifiedKeys.count, 42)
        XCTAssertEqual(Set(allStandardKeys + Array(verifiedKeys.values)).count, 41)
    }

    private func makeLegacyDefinition(
        _ base: OBDPIDDefinition,
        revision: Int,
        category: OBDPIDCategory?
    ) -> OBDPIDDefinition {
        let helpKey = category?.rawValue ?? "unconfirmed"
        return OBDPIDDefinition(
            service: base.service,
            pid: base.pid,
            header: base.header,
            responseHeader: base.responseHeader,
            vehicleModelCode: base.vehicleModelCode,
            canonicalMetricKey: base.canonicalMetricKey,
            category: category,
            transmissionType: base.transmissionType,
            modelYearFrom: base.modelYearFrom,
            modelYearTo: base.modelYearTo,
            vinPrefix: base.vinPrefix,
            nameKey: base.nameKey,
            requiredByteCount: base.requiredByteCount,
            formula: base.formula,
            unit: base.unit,
            minimumValue: base.minimumValue,
            maximumValue: base.maximumValue,
            priority: base.priority,
            pollingTier: base.pollingTier,
            verificationStatus: base.verificationStatus,
            isDeprecated: base.isDeprecated,
            masterSource: base.masterSource,
            sourceURI: base.sourceURI,
            revision: revision,
            summaryKey: "obd.pid.help.\(helpKey).summary",
            highValueKey: "obd.pid.help.\(helpKey).high",
            lowValueKey: "obd.pid.help.\(helpKey).low",
            correlationKey: "obd.pid.help.\(helpKey).correlation",
            originKind: base.originKind
        )
    }
}
