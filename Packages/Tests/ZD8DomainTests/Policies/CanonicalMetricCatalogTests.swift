import XCTest
@testable import ZD8Domain

/// `CanonicalMetricCatalog`、`CanonicalMetricDescriptor`、`CanonicalMetricKey`、`CanonicalMetricUnit` の正本契約を検証します。
final class CanonicalMetricCatalogTests: XCTestCase {
    /// `CanonicalMetricKey.allCases` 全件がカタログに登録され、カテゴリ・単位が有効であることを検証します。
    ///
    /// 責務: 全共通指標キーが欠落や重複なく `CanonicalMetricCatalog` から解決できることを確認します。
    func testAllCanonicalMetricKeysAreRegisteredWithValidMetadata() {
        XCTAssertEqual(CanonicalMetricCatalog.allDescriptors.count, CanonicalMetricKey.allCases.count)

        for key in CanonicalMetricKey.allCases {
            let descriptor = CanonicalMetricCatalog.descriptor(for: key)
            XCTAssertEqual(descriptor.key, key)
            XCTAssertFalse(descriptor.expectedUnit.isEmpty, "期待単位が空です: \(key.rawValue)")
            XCTAssertEqual(descriptor.defaultNameKey, "canonical_metric.\(key.rawValue).name")
            XCTAssertEqual(CanonicalMetricCatalog.descriptor(for: key.rawValue), descriptor)
        }
    }

    /// 既存シード互換のユニーク 13 キーが仕様通りのカテゴリ・期待単位で登録されていることを検証します。
    ///
    /// 責務: 標準および既存車種専用シードと対応する 13 指標の契約値が一致することを確認します。
    func testExistingSeedCompatibleThirteenKeysMatchExpectedCategoryAndUnit() {
        let expected: [(CanonicalMetricKey, OBDPIDCategory, String)] = [
            (.engineCoolantTemperature, .thermalManagement, CanonicalMetricUnit.celsius),
            (.engineSpeed, .engine, CanonicalMetricUnit.rpm),
            (.vehicleSpeed, .drivetrain, CanonicalMetricUnit.kilometersPerHour),
            (.intakeAirTemperature, .thermalManagement, CanonicalMetricUnit.celsius),
            (.absoluteThrottlePosition, .drivetrain, CanonicalMetricUnit.percent),
            (.batteryVoltage, .electrical, CanonicalMetricUnit.volts),
            (.engineOilTemperature, .thermalManagement, CanonicalMetricUnit.celsius),
            (.currentGear, .drivetrain, CanonicalMetricUnit.ratio),
            (.odometer, .electrical, CanonicalMetricUnit.kilometers),
            (.steeringAngle, .drivingBehavior, CanonicalMetricUnit.degrees),
            (.brakeSwitch, .drivingBehavior, CanonicalMetricUnit.state),
            (.atFluidTemperature, .thermalManagement, CanonicalMetricUnit.celsius),
            (.turbineSpeed, .drivetrain, CanonicalMetricUnit.rpm)
        ]

        XCTAssertEqual(expected.count, 13)
        XCTAssertEqual(Set(expected.map(\.0)).count, 13)
        for (key, category, unit) in expected {
            let descriptor = CanonicalMetricCatalog.descriptor(for: key)
            XCTAssertEqual(descriptor.category, category, "カテゴリ不一致: \(key.rawValue)")
            XCTAssertEqual(descriptor.expectedUnit, unit, "期待単位不一致: \(key.rawValue)")
        }
    }

    /// 文字列キー解決で空白トリム・未知キー・空文字・空白のみ・`nil` を正しく処理することを検証します。
    ///
    /// 責務: 不正キーが誤って登録済み指標へ一致せず `nil` になることを確認します。
    func testDescriptorLookupByOptionalStringHandlesTrimmingAndUnknownKeys() {
        XCTAssertEqual(
            CanonicalMetricCatalog.descriptor(for: "  at_fluid_temperature \n")?.key,
            .atFluidTemperature
        )
        XCTAssertNil(CanonicalMetricCatalog.descriptor(for: nil))
        XCTAssertNil(CanonicalMetricCatalog.descriptor(for: ""))
        XCTAssertNil(CanonicalMetricCatalog.descriptor(for: "   \t\n"))
        XCTAssertNil(CanonicalMetricCatalog.descriptor(for: "unknown_metric_key"))
    }

    /// `CanonicalMetricDescriptor.acceptsUnit(_:)` の期待単位・代替単位・不一致判定を検証します。
    ///
    /// 責務: 期待単位と許可代替単位のみ `true` を返し、異なる単位は `false` で拒否することを確認します。
    func testDescriptorAcceptsExpectedAndAlternativeUnitsOnly() {
        let descriptor = CanonicalMetricDescriptor(
            key: .steeringAngle,
            category: .drivingBehavior,
            defaultNameKey: "custom.steering.name",
            expectedUnit: CanonicalMetricUnit.degrees,
            allowedAlternativeUnits: ["deg"]
        )

        XCTAssertEqual(descriptor.defaultNameKey, "custom.steering.name")
        XCTAssertTrue(descriptor.acceptsUnit("°"))
        XCTAssertTrue(descriptor.acceptsUnit("deg"))
        XCTAssertFalse(descriptor.acceptsUnit("rad"))
        XCTAssertFalse(descriptor.acceptsUnit(""))

        let catalogDescriptor = CanonicalMetricCatalog.descriptor(for: .engineCoolantTemperature)
        XCTAssertTrue(catalogDescriptor.acceptsUnit(CanonicalMetricUnit.celsius))
        XCTAssertFalse(catalogDescriptor.acceptsUnit("°F"))
    }

    /// 案 A 回帰: 4 輪車輪速（`wheel_speed_fl/fr/rl/rr`）およびシャシー指標が `.drivingBehavior` 系統であることを検証します。
    ///
    /// 責務: 4 輪車輪速 4 キーのカテゴリが `.drivingBehavior`、期待単位が `km/h` であることを確認します。
    func testWheelSpeedKeysBelongToDrivingBehaviorCategory() {
        let drivingKeys: [(CanonicalMetricKey, String)] = [
            (.steeringAngle, CanonicalMetricUnit.degrees),
            (.brakeSwitch, CanonicalMetricUnit.state),
            (.brakePressure, CanonicalMetricUnit.kilopascals),
            (.lateralAcceleration, CanonicalMetricUnit.metersPerSecondSquared),
            (.longitudinalAcceleration, CanonicalMetricUnit.metersPerSecondSquared),
            (.yawRate, CanonicalMetricUnit.degreesPerSecond),
            (.wheelSpeedFL, CanonicalMetricUnit.kilometersPerHour),
            (.wheelSpeedFR, CanonicalMetricUnit.kilometersPerHour),
            (.wheelSpeedRL, CanonicalMetricUnit.kilometersPerHour),
            (.wheelSpeedRR, CanonicalMetricUnit.kilometersPerHour)
        ]

        for (key, expectedUnit) in drivingKeys {
            let descriptor = CanonicalMetricCatalog.descriptor(for: key)
            XCTAssertEqual(descriptor.category, .drivingBehavior, "カテゴリ不一致: \(key.rawValue)")
            XCTAssertEqual(descriptor.expectedUnit, expectedUnit, "期待単位不一致: \(key.rawValue)")
            XCTAssertEqual(CanonicalMetricCatalog.descriptor(for: key.rawValue)?.category, .drivingBehavior)
        }
    }
}
