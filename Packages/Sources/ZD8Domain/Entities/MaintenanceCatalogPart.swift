import Foundation

/// カタログ上の部品1つです。
nonisolated public struct MaintenanceCatalogPart: Equatable, Sendable {
    /// 部品IDです。
    public let id: MaintenanceCatalogPartID
    /// 表示名のローカライズキーです。
    public let localizationKey: String
    /// この部品に対して選べる作業の型です。
    public let workTypes: [MaintenanceWorkType]
    /// 部品固有の入力項目です。
    public let fields: [MaintenanceFieldDefinition]
    /// 既定の次回目安です。
    public let defaultInterval: MaintenanceInterval?

    /// 各項目を指定して `MaintenanceCatalogPart` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        id: MaintenanceCatalogPartID,
        localizationKey: String,
        workTypes: [MaintenanceWorkType],
        fields: [MaintenanceFieldDefinition],
        defaultInterval: MaintenanceInterval?
    ) {
        self.id = id
        self.localizationKey = localizationKey
        self.workTypes = workTypes
        self.fields = fields
        self.defaultInterval = defaultInterval
    }
}
