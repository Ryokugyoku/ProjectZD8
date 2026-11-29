import Foundation

/// カタログ上の部位1つです。
nonisolated struct MaintenanceCatalogSection: Equatable, Sendable {
    /// 部位IDです。
    let id: String
    /// 表示名のローカライズキーです。
    let localizationKey: String
    /// 部位に属する部品です。
    let parts: [MaintenanceCatalogPart]
}
