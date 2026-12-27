import Foundation

/// `CanonicalMetricKey` の5系統カテゴリ・標準名キー・期待単位契約をO(1)で提供する正本カタログです。
nonisolated public enum CanonicalMetricCatalog: Sendable {
    /// 全共通指標キーを網羅した記述子一覧です。
    public static let allDescriptors: [CanonicalMetricDescriptor] =
        engineDescriptors
        + thermalManagementDescriptors
        + drivetrainDescriptors
        + drivingBehaviorDescriptors
        + electricalDescriptors

    /// 文字列キーからO(1)で記述子を引くための内部辞書です。
    private static let descriptorsByRawValue: [String: CanonicalMetricDescriptor] = Dictionary(
        uniqueKeysWithValues: allDescriptors.map { ($0.key.rawValue, $0) }
    )

    /// 共通指標キーに対応する記述子を返します。
    ///
    /// 責務: 型安全な `CanonicalMetricKey` から正本メタデータをO(1)で取得します。
    /// - Parameter key: 照会する共通指標キー。
    /// - Returns: 対応する `CanonicalMetricDescriptor`。
    public static func descriptor(for key: CanonicalMetricKey) -> CanonicalMetricDescriptor {
        descriptorsByRawValue[key.rawValue] ?? CanonicalMetricDescriptor(
            key: key,
            category: .electrical,
            expectedUnit: ""
        )
    }

    /// 文字列の共通指標キーから記述子を安全に解決します。
    ///
    /// 責務: 前後空白を除去した上でカタログ登録済みの記述子をO(1)で返し、未知キーは `nil` とします。
    /// - Parameter keyString: `OBDPIDDefinition.canonicalMetricKey` 等の任意文字列。
    /// - Returns: 一致する記述子。`nil`・空文字・未知キーの場合は `nil`。
    public static func descriptor(for keyString: String?) -> CanonicalMetricDescriptor? {
        guard let trimmed = keyString?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return descriptorsByRawValue[trimmed]
    }

    /// ① エンジン系統の指標記述子を生成します。
    ///
    /// 責務: エンジン系統に属する全共通指標の単位契約とカテゴリを定義します。
    private static let engineDescriptors: [CanonicalMetricDescriptor] =
        engineStandardDescriptors + engineExtendedDescriptors

    /// エンジン系統の標準主要指標一覧です。
    private static let engineStandardDescriptors: [CanonicalMetricDescriptor] = [
        entry(.engineSpeed, .engine, CanonicalMetricUnit.rpm),
        entry(.calculatedEngineLoad, .engine, CanonicalMetricUnit.percent),
        entry(.timingAdvance, .engine, CanonicalMetricUnit.degrees),
        entry(.massAirFlowRate, .engine, CanonicalMetricUnit.gramsPerSecond),
        entry(.intakeManifoldPressure, .engine, CanonicalMetricUnit.kilopascals),
        entry(.shortTermFuelTrimBank1, .engine, CanonicalMetricUnit.percent),
        entry(.longTermFuelTrimBank1, .engine, CanonicalMetricUnit.percent),
        entry(.shortTermFuelTrimBank2, .engine, CanonicalMetricUnit.percent),
        entry(.longTermFuelTrimBank2, .engine, CanonicalMetricUnit.percent),
        entry(.fuelRailPressureRelative, .engine, CanonicalMetricUnit.kilopascals),
        entry(.fuelRailGaugePressure, .engine, CanonicalMetricUnit.kilopascals),
        entry(.fuelRailAbsolutePressure, .engine, CanonicalMetricUnit.kilopascals),
        entry(.commandedEGR, .engine, CanonicalMetricUnit.percent),
        entry(.engineFuelRate, .engine, CanonicalMetricUnit.litersPerHour),
        entry(.actualEngineTorque, .engine, CanonicalMetricUnit.percent),
        entry(.engineReferenceTorque, .engine, CanonicalMetricUnit.newtonMeters)
    ]

    /// エンジン系統の将来拡張指標一覧です。
    private static let engineExtendedDescriptors: [CanonicalMetricDescriptor] = [
        entry(.vvtIntakeAngleBank1, .engine, CanonicalMetricUnit.degrees),
        entry(.vvtIntakeTargetBank1, .engine, CanonicalMetricUnit.degrees),
        entry(.vvtExhaustAngleBank1, .engine, CanonicalMetricUnit.degrees),
        entry(.vvtExhaustTargetBank1, .engine, CanonicalMetricUnit.degrees),
        entry(.vvtIntakeAngleBank2, .engine, CanonicalMetricUnit.degrees),
        entry(.vvtExhaustAngleBank2, .engine, CanonicalMetricUnit.degrees),
        entry(.knockCorrection, .engine, CanonicalMetricUnit.degrees),
        entry(.knockRetard, .engine, CanonicalMetricUnit.degrees),
        entry(.misfireCountCyl1, .engine, CanonicalMetricUnit.count),
        entry(.misfireCountCyl2, .engine, CanonicalMetricUnit.count),
        entry(.misfireCountCyl3, .engine, CanonicalMetricUnit.count),
        entry(.misfireCountCyl4, .engine, CanonicalMetricUnit.count),
        entry(.cylinderRoughnessCyl1, .engine, CanonicalMetricUnit.count),
        entry(.cylinderRoughnessCyl2, .engine, CanonicalMetricUnit.count),
        entry(.cylinderRoughnessCyl3, .engine, CanonicalMetricUnit.count),
        entry(.cylinderRoughnessCyl4, .engine, CanonicalMetricUnit.count)
    ]

    /// ② 熱マネジメント系統の指標記述子一覧です。
    private static let thermalManagementDescriptors: [CanonicalMetricDescriptor] = [
        entry(.engineCoolantTemperature, .thermalManagement, CanonicalMetricUnit.celsius),
        entry(.intakeAirTemperature, .thermalManagement, CanonicalMetricUnit.celsius),
        entry(.engineOilTemperature, .thermalManagement, CanonicalMetricUnit.celsius),
        entry(.atFluidTemperature, .thermalManagement, CanonicalMetricUnit.celsius),
        entry(.catalystTemperatureB1S1, .thermalManagement, CanonicalMetricUnit.celsius),
        entry(.dieselParticulateFilterTemperature, .thermalManagement, CanonicalMetricUnit.celsius),
        entry(.mtDifferentialOilTemperature, .thermalManagement, CanonicalMetricUnit.celsius),
        entry(.coolingFanDuty, .thermalManagement, CanonicalMetricUnit.percent),
        entry(.intercoolerOutletTemperature, .thermalManagement, CanonicalMetricUnit.celsius)
    ]

    /// ③ 駆動・ミッション系統の指標記述子一覧です。
    private static let drivetrainDescriptors: [CanonicalMetricDescriptor] = [
        entry(.vehicleSpeed, .drivetrain, CanonicalMetricUnit.kilometersPerHour),
        entry(.absoluteThrottlePosition, .drivetrain, CanonicalMetricUnit.percent),
        entry(.currentGear, .drivetrain, CanonicalMetricUnit.ratio),
        entry(.turbineSpeed, .drivetrain, CanonicalMetricUnit.rpm),
        entry(.relativeThrottlePosition, .drivetrain, CanonicalMetricUnit.percent),
        entry(.acceleratorPedalPositionD, .drivetrain, CanonicalMetricUnit.percent),
        entry(.acceleratorPedalPositionE, .drivetrain, CanonicalMetricUnit.percent),
        entry(.acceleratorPedalPositionF, .drivetrain, CanonicalMetricUnit.percent),
        entry(.relativeAcceleratorPedalPosition, .drivetrain, CanonicalMetricUnit.percent),
        entry(.gearPosition, .drivetrain, CanonicalMetricUnit.gear),
        entry(.shiftPosition, .drivetrain, CanonicalMetricUnit.state),
        entry(.clutchSwitch, .drivetrain, CanonicalMetricUnit.state),
        entry(.lockupClutchState, .drivetrain, CanonicalMetricUnit.state),
        entry(.linePressure, .drivetrain, CanonicalMetricUnit.kilopascals)
    ]

    /// ④ 走行・ドライビング系統の指標記述子一覧です。
    private static let drivingBehaviorDescriptors: [CanonicalMetricDescriptor] = [
        entry(.steeringAngle, .drivingBehavior, CanonicalMetricUnit.degrees),
        entry(.brakeSwitch, .drivingBehavior, CanonicalMetricUnit.state),
        entry(.brakePressure, .drivingBehavior, CanonicalMetricUnit.kilopascals),
        entry(.lateralAcceleration, .drivingBehavior, CanonicalMetricUnit.metersPerSecondSquared),
        entry(.longitudinalAcceleration, .drivingBehavior, CanonicalMetricUnit.metersPerSecondSquared),
        entry(.yawRate, .drivingBehavior, CanonicalMetricUnit.degreesPerSecond),
        entry(.wheelSpeedFL, .drivingBehavior, CanonicalMetricUnit.kilometersPerHour),
        entry(.wheelSpeedFR, .drivingBehavior, CanonicalMetricUnit.kilometersPerHour),
        entry(.wheelSpeedRL, .drivingBehavior, CanonicalMetricUnit.kilometersPerHour),
        entry(.wheelSpeedRR, .drivingBehavior, CanonicalMetricUnit.kilometersPerHour)
    ]

    /// ⑤ 電装・ヘルス系統の指標記述子一覧です。
    private static let electricalDescriptors: [CanonicalMetricDescriptor] = [
        entry(.batteryVoltage, .electrical, CanonicalMetricUnit.volts),
        entry(.odometer, .electrical, CanonicalMetricUnit.kilometers),
        entry(.ambientAirTemperature, .electrical, CanonicalMetricUnit.celsius),
        entry(.absoluteBarometricPressure, .electrical, CanonicalMetricUnit.kilopascals),
        entry(.fuelTankLevel, .electrical, CanonicalMetricUnit.percent),
        entry(.runTimeSinceEngineStart, .electrical, CanonicalMetricUnit.seconds),
        entry(.distanceWithMILOn, .electrical, CanonicalMetricUnit.kilometers),
        entry(.distanceSinceCodesCleared, .electrical, CanonicalMetricUnit.kilometers),
        entry(.batteryCurrent, .electrical, CanonicalMetricUnit.amperes),
        entry(.batteryTemperature, .electrical, CanonicalMetricUnit.celsius),
        entry(.batterySOC, .electrical, CanonicalMetricUnit.percent),
        entry(.alternatorDuty, .electrical, CanonicalMetricUnit.percent),
        entry(.tripDistance, .electrical, CanonicalMetricUnit.kilometers),
        entry(.tripCount, .electrical, CanonicalMetricUnit.count)
    ]

    /// カタログ登録用の記述子を簡潔に組み立てます。
    ///
    /// 責務: 共通指標キー・カテゴリ・期待単位から標準記述子を生成します。
    private static func entry(
        _ key: CanonicalMetricKey,
        _ category: OBDPIDCategory,
        _ unit: String,
        alternatives: Set<String> = []
    ) -> CanonicalMetricDescriptor {
        CanonicalMetricDescriptor(
            key: key,
            category: category,
            expectedUnit: unit,
            allowedAlternativeUnits: alternatives
        )
    }
}
