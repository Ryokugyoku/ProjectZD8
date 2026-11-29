import Foundation

/// カタログ上の領域1つです。
nonisolated struct MaintenanceCatalogArea: Equatable, Sendable {
    /// 領域IDです。
    let id: String
    /// 表示名のローカライズキーです。
    let localizationKey: String
    /// 領域に属する部位です。
    let sections: [MaintenanceCatalogSection]
}
