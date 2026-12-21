import Foundation

/// アプリが標準で持つ整備カタログです。領域ごとのデータ表を並べて組み立てます。
nonisolated public enum MaintenanceStandardCatalog {
    /// 標準カタログです。
    public static let catalog = MaintenanceCatalog(
        areas: [
            MaintenanceStandardCatalogEngineArea.area,
            MaintenanceStandardCatalogDrivetrainArea.area,
            MaintenanceStandardCatalogChassisArea.area,
            MaintenanceStandardCatalogBrakesArea.area,
            MaintenanceStandardCatalogSteeringArea.area,
            MaintenanceStandardCatalogElectricalArea.area,
            MaintenanceStandardCatalogAirConditioningArea.area,
            MaintenanceStandardCatalogExhaustArea.area,
            MaintenanceStandardCatalogBodyArea.area,
            MaintenanceStandardCatalogElectrifiedArea.area
        ],
        commonFields: MaintenanceStandardFields.commonFields,
        workTypeFields: MaintenanceStandardWorkTypeFields.table
    )
}
