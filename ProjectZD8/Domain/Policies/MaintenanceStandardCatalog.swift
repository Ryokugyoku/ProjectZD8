import Foundation

/// アプリが標準で持つ整備カタログです。段階2でデータを入れるまでは空の仮置きです。
nonisolated enum MaintenanceStandardCatalog {
    /// 標準カタログです。
    static let catalog = MaintenanceCatalog(areas: [])
}
