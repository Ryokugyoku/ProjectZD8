import Foundation
@testable import ProjectZD8
import ZD8Domain

/// 整備の Application 層テストで共有する、小さなカタログと記録の組み立て補助です。
///
/// 標準カタログへ依存しすぎないよう、領域2つ・部品5つだけの表を使います。
enum MaintenanceTestFixtures {
    /// 1台目の車両です。
    static let vehicleA = VehicleID()
    /// 2台目の車両です。
    static let vehicleB = VehicleID()

    /// エンジンオイルです(既定: 10000 km / 12か月)。
    static let oil = MaintenanceCatalogPartID(rawValue: "engine.lubrication.engine_oil")
    /// オイルフィルターです(既定の目安なし)。
    static let filter = MaintenanceCatalogPartID(rawValue: "engine.lubrication.oil_filter")
    /// スパークプラグです(既定: 距離のみ 30000 km)。
    static let plug = MaintenanceCatalogPartID(rawValue: "engine.ignition.spark_plugs")
    /// ブレーキパッドです(既定: 20000 km)。
    static let pads = MaintenanceCatalogPartID(rawValue: "brakes.friction.brake_pads")
    /// タイヤです(既定: 期間のみ 6か月)。
    static let tires = MaintenanceCatalogPartID(rawValue: "chassis.wheels.tires")

    /// 固定のタイムゾーン(UTC)を持つグレゴリオ暦です。
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    /// UTC の 0 時の日付を返します。
    ///
    /// 責務: テストの日付を読みやすい年月日で指定できるようにします。
    static func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    /// 5部品・3領域の小さなカタログを返します。
    ///
    /// 責務: 既定の目安の有無と、領域の絞り込み・項目の写しを検証できる最小の表を作ります。
    static func catalog() -> MaintenanceCatalog {
        let viscosity = MaintenanceFieldDefinition(
            id: MaintenanceFieldID(rawValue: "viscosity"),
            localizationKey: "field.viscosity",
            kind: .text,
            isRequired: false
        )
        return MaintenanceCatalog(areas: [
            area("engine", parts: [
                part(oil, fields: [viscosity], interval: MaintenanceInterval(kilometers: 10_000, months: 12)),
                part(filter, interval: nil),
                part(plug, interval: MaintenanceInterval(kilometers: 30_000, months: nil))
            ]),
            area("brakes", parts: [part(pads, interval: MaintenanceInterval(kilometers: 20_000, months: nil))]),
            area("chassis", parts: [part(tires, interval: MaintenanceInterval(kilometers: nil, months: 6))])
        ], commonFields: [], workTypeFields: [:])
    }

    /// 領域を1つ組み立てます。
    private static func area(_ id: String, parts: [MaintenanceCatalogPart]) -> MaintenanceCatalogArea {
        let section = MaintenanceCatalogSection(id: "\(id).section", localizationKey: "section.\(id)", parts: parts)
        return MaintenanceCatalogArea(id: id, localizationKey: "area.\(id)", sections: [section])
    }

    /// 部品を1つ組み立てます。表示名のキーは `part.<ID>` です。
    private static func part(
        _ id: MaintenanceCatalogPartID,
        fields: [MaintenanceFieldDefinition] = [],
        interval: MaintenanceInterval?
    ) -> MaintenanceCatalogPart {
        MaintenanceCatalogPart(
            id: id,
            localizationKey: "part.\(id.rawValue)",
            workTypes: [.periodicReplacement, .inspection],
            fields: fields,
            defaultInterval: interval
        )
    }

    /// 作業明細を組み立てます。
    ///
    /// 責務: 部品・作業の型・目安・項目値だけを指定して明細を作ります。
    static func item(
        _ partID: MaintenanceCatalogPartID?,
        _ workType: MaintenanceWorkType = .periodicReplacement,
        nextDue: MaintenanceInterval? = nil,
        fieldValues: [MaintenanceFieldID: MaintenanceFieldValue] = [:],
        customPartName: String = "",
        cost: Decimal? = nil
    ) -> MaintenanceWorkItem {
        MaintenanceWorkItem(
            workType: workType,
            partID: partID,
            customPartName: customPartName,
            fieldValues: fieldValues,
            nextDue: nextDue,
            cost: cost
        )
    }

    /// 整備記録を組み立てます。
    ///
    /// 責務: 車両・実施日時・走行距離・状態・削除の有無・明細だけを指定して記録を作ります。
    static func record(
        vehicle: VehicleID? = nil,
        at performedAt: Date,
        odometer: Double? = nil,
        status: MaintenanceRecordStatus = .completed,
        deleted: Bool = false,
        items: [MaintenanceWorkItem]
    ) -> MaintenanceRecord {
        MaintenanceRecord(
            vehicleID: vehicle ?? vehicleA,
            title: "",
            performedAt: performedAt,
            odometerKilometers: odometer,
            status: status,
            workItems: items,
            createdAt: performedAt,
            updatedAt: performedAt,
            deletedAt: deleted ? performedAt : nil
        )
    }
}
