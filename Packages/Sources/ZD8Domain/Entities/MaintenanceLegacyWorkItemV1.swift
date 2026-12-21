import Foundation

/// 版番号のない旧形式の整備明細です。復号専用で、新形式へは変換して使います。
nonisolated public struct MaintenanceLegacyWorkItemV1: Identifiable, Equatable, Decodable, Sendable {
    /// 作業項目の安定IDです。
    public let id: UUID
    /// 旧形式の部品の区分です。
    public var component: MaintenanceLegacyComponent
    /// 旧形式の作業種別です。
    public var operation: MaintenanceLegacyOperation
    /// 使用または交換した部品名です。
    public var partName: String
    /// 製品名です。
    public var productName: String
    /// 製品メーカーです。
    public var manufacturer: String
    /// 粘度、認証、型番などの仕様です。
    public var specification: String
    /// 使用数量です。
    public var quantity: Double?
    /// 数量の単位です。
    public var unit: String
    /// 項目固有の作業記録です。
    public var notes: String

    /// 各項目を指定して `MaintenanceLegacyWorkItemV1` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        id: UUID,
        component: MaintenanceLegacyComponent,
        operation: MaintenanceLegacyOperation,
        partName: String,
        productName: String,
        manufacturer: String,
        specification: String,
        quantity: Double?,
        unit: String,
        notes: String
    ) {
        self.id = id
        self.component = component
        self.operation = operation
        self.partName = partName
        self.productName = productName
        self.manufacturer = manufacturer
        self.specification = specification
        self.quantity = quantity
        self.unit = unit
        self.notes = notes
    }
}
