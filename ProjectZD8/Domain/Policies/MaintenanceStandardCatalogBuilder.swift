import Foundation

/// 標準カタログのデータ表を組み立てるときに、ローカライズキーの規則を1か所にまとめる補助です。
nonisolated enum MaintenanceStandardCatalogBuilder {
    /// 領域を作ります。
    ///
    /// 責務: 領域IDからローカライズキーを決めて領域を生成します。
    /// - Parameters:
    ///   - id: 領域ID。
    ///   - sections: 部位の配列。
    /// - Returns: 領域。
    static func area(_ id: String, sections: [MaintenanceCatalogSection]) -> MaintenanceCatalogArea {
        MaintenanceCatalogArea(id: id, localizationKey: "maintenance.catalog.area.\(id)", sections: sections)
    }

    /// 部位を作ります。
    ///
    /// 責務: 領域IDと部位IDからローカライズキーを決めて部位を生成します。
    /// - Parameters:
    ///   - areaID: 所属する領域ID。
    ///   - id: 部位ID。
    ///   - parts: 部品の配列。
    /// - Returns: 部位。
    static func section(_ areaID: String, _ id: String, parts: [MaintenanceCatalogPart]) -> MaintenanceCatalogSection {
        MaintenanceCatalogSection(id: id, localizationKey: "maintenance.catalog.section.\(areaID).\(id)", parts: parts)
    }

    /// 部品を作ります。
    ///
    /// 責務: 部品IDからローカライズキーを決め、分類の作業の型を付けて部品を生成します。
    /// - Parameters:
    ///   - id: `<領域>.<部位>.<部品>` 形式の部品ID。
    ///   - category: 作業の型の分類。
    ///   - fields: 部品固有の入力項目。
    ///   - interval: 既定の次回目安。
    /// - Returns: 部品。
    static func part(
        _ id: String,
        _ category: MaintenanceStandardPartCategory,
        fields: [MaintenanceFieldDefinition] = [],
        interval: MaintenanceInterval? = nil
    ) -> MaintenanceCatalogPart {
        MaintenanceCatalogPart(
            id: MaintenanceCatalogPartID(rawValue: id),
            localizationKey: "maintenance.catalog.part.\(id)",
            workTypes: category.workTypes,
            fields: fields,
            defaultInterval: interval
        )
    }

    /// 領域ごとの「その他」部位を作ります。
    ///
    /// 責務: 領域に `other.other` の部品を1つだけ持つ部位を生成します。
    /// - Parameter areaID: 所属する領域ID。
    /// - Returns: 「その他」部位。
    static func otherSection(_ areaID: String) -> MaintenanceCatalogSection {
        section(areaID, "other", parts: [part("\(areaID).other.other", .other)])
    }
}
