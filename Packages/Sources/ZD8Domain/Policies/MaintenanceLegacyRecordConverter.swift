import Foundation

/// 版番号のない旧形式の整備記録を現在の形式へ変換します。
nonisolated public enum MaintenanceLegacyRecordConverter {
    /// 旧部品から部品IDへの変換表です。表にない部品(`other`)は自由記録になります。
    private static let partIDTable: [MaintenanceLegacyComponent: String] = [
        .engineOil: "engine.lubrication.engine_oil",
        .oilFilter: "engine.lubrication.oil_filter",
        .airFilter: "engine.intake.air_filter",
        .tires: "chassis.wheels.tires",
        .brakePads: "brakes.friction.brake_pads",
        .auxiliaryBattery: "electrical.power.battery",
        .wipers: "body.exterior.wipers",
        .coolant: "engine.cooling.coolant",
        .transmissionFluid: "drivetrain.transmission.fluid",
        .differentialFluid: "drivetrain.differential.oil",
        .sparkPlugs: "engine.ignition.spark_plugs",
        .belts: "engine.timing_accessory.accessory_belt",
        .bulbs: "electrical.lighting.bulbs",
        .engineAssembly: "engine.assembly.engine",
        .transmission: "drivetrain.transmission.unit",
        .driveline: "drivetrain.other.other",
        .suspension: "chassis.other.other",
        .steering: "steering.other.other",
        .brakingSystem: "brakes.other.other",
        .exhaust: "exhaust.other.other",
        .fuelSystem: "engine.other.other",
        .coolingSystem: "engine.other.other",
        .electrical: "electrical.other.other",
        .airConditioning: "air_conditioning.other.other",
        .safetySystem: "electrical.other.other",
        .highVoltageBattery: "electrified.high_voltage.battery",
        .tractionMotor: "electrified.drive.motor",
        .bodyFrame: "body.other.other"
    ]

    /// 交換以外の旧作業種別から作業の型への変換表です。交換は部品と旧区分で決めます。
    private static let workTypeTable: [MaintenanceLegacyOperation: MaintenanceWorkType] = [
        .inspection: .inspection,
        .adjustment: .inspection,
        .cleaning: .inspection,
        .diagnosis: .troubleshooting,
        .repair: .partReplacement,
        .overhaul: .overhaul,
        .fabrication: .installation
    ]

    /// 交換でも丸ごと載せ替えとして扱う旧部品です。
    private static let unitSwapComponents: Set<MaintenanceLegacyComponent> = [.engineAssembly, .transmission]

    /// 旧形式の記録1件を現在の形式へ変換します。
    ///
    /// 責務: 旧記録の表題・写真・日時を保ったまま、明細を新しい形式へ写します。
    /// - Parameter legacy: 旧形式の記録。
    /// - Returns: 変換後の記録。
    public static func convert(_ legacy: MaintenanceLegacyRecordV1) -> MaintenanceRecord {
        MaintenanceRecord(
            id: legacy.id,
            vehicleID: legacy.vehicleID,
            title: legacy.title,
            isTitleCustomized: true,
            performedAt: legacy.performedAt,
            odometerKilometers: legacy.odometerKilometers,
            performer: .selfService,
            totalCost: nil,
            notes: legacy.notes,
            status: .completed,
            workItems: legacy.workItems.map { convert($0, recordKind: legacy.kind) },
            photos: legacy.photos,
            fastenerGroups: legacy.fastenerGroups,
            createdAt: legacy.createdAt,
            updatedAt: legacy.updatedAt,
            deletedAt: legacy.deletedAt
        )
    }

    /// 旧明細1件を現在の明細へ変換します。
    ///
    /// 責務: 部品ID、作業の型、入力値を変換表から決めます。
    /// - Parameters:
    ///   - item: 旧形式の明細。
    ///   - recordKind: 旧記録の軽整備/重整備の区分。
    /// - Returns: 変換後の明細。
    private static func convert(_ item: MaintenanceLegacyWorkItemV1, recordKind: MaintenanceKind) -> MaintenanceWorkItem {
        let partID = partIDTable[item.component].map { MaintenanceCatalogPartID(rawValue: $0) }
        return MaintenanceWorkItem(
            id: item.id,
            workType: workType(for: item, recordKind: recordKind),
            partID: partID,
            customPartName: partID == nil ? item.partName : "",
            fieldValues: fieldValues(for: item),
            notes: item.notes
        )
    }

    /// 旧明細の作業の型を決めます。
    ///
    /// 責務: 交換は部品と旧区分で、それ以外は変換表で作業の型を選びます。
    /// - Parameters:
    ///   - item: 旧形式の明細。
    ///   - recordKind: 旧記録の軽整備/重整備の区分。
    /// - Returns: 新しい作業の型。
    private static func workType(for item: MaintenanceLegacyWorkItemV1, recordKind: MaintenanceKind) -> MaintenanceWorkType {
        guard item.operation == .replacement else { return workTypeTable[item.operation] ?? .partReplacement }
        if unitSwapComponents.contains(item.component) { return .unitSwap }
        return recordKind == .light ? .periodicReplacement : .partReplacement
    }

    /// 旧明細の項目を入力値へ変換します。
    ///
    /// 責務: 空でない文字列と数量を移し、旧の部品・作業種別を必ず残します。
    /// - Parameter item: 旧形式の明細。
    /// - Returns: 項目IDごとの入力値。
    private static func fieldValues(for item: MaintenanceLegacyWorkItemV1) -> [MaintenanceFieldID: MaintenanceFieldValue] {
        var values: [MaintenanceFieldID: MaintenanceFieldValue] = [
            .legacyComponent: .choice(item.component.rawValue),
            .legacyOperation: .choice(item.operation.rawValue)
        ]
        let texts: [(MaintenanceFieldID, String)] = [
            (.partName, item.partName), (.productName, item.productName), (.manufacturer, item.manufacturer),
            (.specification, item.specification), (.quantityUnit, item.unit)
        ]
        for (id, text) in texts where !text.isEmpty { values[id] = .text(text) }
        if let quantity = item.quantity { values[.quantity] = .number(quantity) }
        return values
    }
}
