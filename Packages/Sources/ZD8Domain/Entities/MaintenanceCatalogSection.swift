import Foundation

/// カタログ上の部位1つです。
nonisolated public struct MaintenanceCatalogSection: Equatable, Sendable {
    /// 部位IDです。
    public let id: String
    /// 表示名のローカライズキーです。
    public let localizationKey: String
    /// 部位に属する部品です。
    public let parts: [MaintenanceCatalogPart]

    /// 各項目を指定して `MaintenanceCatalogSection` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        id: String,
        localizationKey: String,
        parts: [MaintenanceCatalogPart]
    ) {
        self.id = id
        self.localizationKey = localizationKey
        self.parts = parts
    }
}
