import Foundation

/// 版番号のない旧形式の整備明細です。復号専用で、新形式へは変換して使います。
nonisolated struct MaintenanceLegacyWorkItemV1: Identifiable, Equatable, Decodable, Sendable {
    /// 作業項目の安定IDです。
    let id: UUID
    /// 旧形式の部品の区分です。
    var component: MaintenanceLegacyComponent
    /// 旧形式の作業種別です。
    var operation: MaintenanceLegacyOperation
    /// 使用または交換した部品名です。
    var partName: String
    /// 製品名です。
    var productName: String
    /// 製品メーカーです。
    var manufacturer: String
    /// 粘度、認証、型番などの仕様です。
    var specification: String
    /// 使用数量です。
    var quantity: Double?
    /// 数量の単位です。
    var unit: String
    /// 項目固有の作業記録です。
    var notes: String
}
