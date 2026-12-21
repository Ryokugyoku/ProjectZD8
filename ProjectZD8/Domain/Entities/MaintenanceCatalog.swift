import Foundation

/// 領域、部位、部品と作業の型ごとの入力項目を持つ整備カタログです。
nonisolated public struct MaintenanceCatalog: Equatable, Sendable {
    /// 領域のツリーです。
    public let areas: [MaintenanceCatalogArea]
    /// ツリー順に並べた全部品です。
    public let allParts: [MaintenanceCatalogPart]
    /// 全部品に共通の入力項目です。
    public let commonFields: [MaintenanceFieldDefinition]
    /// 作業の型ごとの共通入力項目です。
    private let workTypeFieldTable: [MaintenanceWorkType: [MaintenanceFieldDefinition]]
    /// 部品IDから部品を引く索引です。
    private let partsByID: [MaintenanceCatalogPartID: MaintenanceCatalogPart]

    /// 領域ツリーと作業の型ごとの項目からカタログを生成します。
    ///
    /// 責務: ツリーの平坦化と部品の索引を初期化時に1回だけ作ります。
    /// - Parameters:
    ///   - areas: 領域のツリー。
    ///   - commonFields: 全部品に共通の入力項目。
    ///   - workTypeFields: 作業の型ごとの共通入力項目。
    public init(
        areas: [MaintenanceCatalogArea],
        commonFields: [MaintenanceFieldDefinition] = [],
        workTypeFields: [MaintenanceWorkType: [MaintenanceFieldDefinition]] = [:]
    ) {
        self.areas = areas
        self.commonFields = commonFields
        let parts = areas.flatMap(\.sections).flatMap(\.parts)
        allParts = parts
        workTypeFieldTable = workTypeFields
        partsByID = Dictionary(parts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// 部品IDに対応する部品を返します。
    ///
    /// 責務: 部品IDからカタログ上の部品を1件引きます。
    /// - Parameter id: 探す部品ID。
    /// - Returns: 見つかった部品。なければ nil。
    public func part(for id: MaintenanceCatalogPartID) -> MaintenanceCatalogPart? {
        partsByID[id]
    }

    /// 作業の型が足す入力項目を返します。
    ///
    /// 責務: 作業の型1件に対応する共通入力項目を引きます。
    /// - Parameter type: 作業の型。
    /// - Returns: 入力項目。定義がなければ空配列。
    public func workTypeFields(for type: MaintenanceWorkType) -> [MaintenanceFieldDefinition] {
        workTypeFieldTable[type] ?? []
    }
}
