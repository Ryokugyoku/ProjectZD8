import Foundation

/// カタログ上の部品1つです。
nonisolated struct MaintenanceCatalogPart: Equatable, Sendable {
    /// 部品IDです。
    let id: MaintenanceCatalogPartID
    /// 表示名のローカライズキーです。
    let localizationKey: String
    /// この部品に対して選べる作業の型です。
    let workTypes: [MaintenanceWorkType]
    /// 部品固有の入力項目です。
    let fields: [MaintenanceFieldDefinition]
    /// 既定の次回目安です。
    let defaultInterval: MaintenanceInterval?
}
