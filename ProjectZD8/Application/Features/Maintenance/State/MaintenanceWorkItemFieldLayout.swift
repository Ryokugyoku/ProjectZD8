import Foundation
import ZD8Domain

/// 明細の入力項目を区分ごとの並びへ組み立てます。
nonisolated enum MaintenanceWorkItemFieldLayout {
    /// 明細に表示する入力項目を区分ごとに返します。
    ///
    /// 責務: 部品・作業の型・共通・その他の順に並べ、中身のない区分を省きます。
    /// - Parameters:
    ///   - item: 対象の明細。
    ///   - catalog: 項目定義を引くカタログ。
    /// - Returns: 空でない区分の配列。
    static func groups(for item: MaintenanceWorkItem, catalog: MaintenanceCatalog) -> [MaintenanceFieldGroup] {
        let partFields = item.partID.flatMap { catalog.part(for: $0)?.fields } ?? []
        let workTypeFields = catalog.workTypeFields(for: item.workType)
        let known = Set((partFields + workTypeFields + catalog.commonFields).map(\.id))
        return [
            MaintenanceFieldGroup(kind: .part, fields: partFields),
            MaintenanceFieldGroup(kind: .workType, fields: workTypeFields),
            MaintenanceFieldGroup(kind: .common, fields: catalog.commonFields),
            MaintenanceFieldGroup(kind: .other, fields: otherFields(of: item, excluding: known))
        ].filter { !$0.fields.isEmpty }
    }

    /// カタログにない値から入力項目の定義を作ります。
    ///
    /// 責務: 旧形式から移した値を id の昇順の項目として残します。
    private static func otherFields(
        of item: MaintenanceWorkItem,
        excluding known: Set<MaintenanceFieldID>
    ) -> [MaintenanceFieldDefinition] {
        let hidden: Set<MaintenanceFieldID> = [.legacyComponent, .legacyOperation]
        return item.fieldValues
            .filter { !known.contains($0.key) && !hidden.contains($0.key) }
            .sorted { $0.key.rawValue < $1.key.rawValue }
            .map { id, value in
                MaintenanceFieldDefinition(
                    id: id,
                    localizationKey: "maintenance.catalog.field.\(id.rawValue)",
                    kind: kind(for: value),
                    isRequired: false
                )
            }
    }

    /// 値の種類から入力形式を決めます。
    ///
    /// 責務: 数値は単位なしの number、それ以外は text にします。
    private static func kind(for value: MaintenanceFieldValue) -> MaintenanceFieldKind {
        if case .number = value { return .number(unitSymbol: nil) }
        return .text
    }
}
