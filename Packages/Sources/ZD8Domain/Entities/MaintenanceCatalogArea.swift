import Foundation

/// カタログ上の領域1つです。
nonisolated public struct MaintenanceCatalogArea: Equatable, Sendable {
    /// 領域IDです。
    public let id: String
    /// 表示名のローカライズキーです。
    public let localizationKey: String
    /// 領域に属する部位です。
    public let sections: [MaintenanceCatalogSection]

    /// 各項目を指定して `MaintenanceCatalogArea` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        id: String,
        localizationKey: String,
        sections: [MaintenanceCatalogSection]
    ) {
        self.id = id
        self.localizationKey = localizationKey
        self.sections = sections
    }
}
