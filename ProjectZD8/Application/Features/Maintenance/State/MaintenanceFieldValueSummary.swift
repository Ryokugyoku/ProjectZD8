import Foundation
import ZD8Domain

/// 明細の入力値を表示用の要約へ変えます。
nonisolated enum MaintenanceFieldValueSummary {
    /// 値のある項目を表示順に返します。
    ///
    /// 責務: 入力項目の並びで、値のある項目だけを選択肢のキーつきで返します。
    /// - Parameters:
    ///   - item: 対象の明細。
    ///   - catalog: 項目定義を引くカタログ。
    /// - Returns: 要約の配列。
    static func entries(item: MaintenanceWorkItem, catalog: MaintenanceCatalog) -> [MaintenanceFieldValueSummaryEntry] {
        entries(partID: item.partID, workType: item.workType, fieldValues: item.fieldValues, catalog: catalog)
    }

    /// 部品・作業の型・入力値から、値のある項目を表示順に返します。
    ///
    /// 責務: 履歴の行のように明細そのものを持たない入力値も同じ並びで要約します。
    /// - Parameters:
    ///   - partID: 部品ID。部品なしなら nil。
    ///   - workType: 作業の型。
    ///   - fieldValues: 入力値。
    ///   - catalog: 項目定義を引くカタログ。
    /// - Returns: 要約の配列。
    static func entries(
        partID: MaintenanceCatalogPartID?,
        workType: MaintenanceWorkType,
        fieldValues: [MaintenanceFieldID: MaintenanceFieldValue],
        catalog: MaintenanceCatalog
    ) -> [MaintenanceFieldValueSummaryEntry] {
        let item = MaintenanceWorkItem(workType: workType, partID: partID, fieldValues: fieldValues)
        return MaintenanceWorkItemFieldLayout.groups(for: item, catalog: catalog)
            .flatMap(\.fields)
            .compactMap { field in
                fieldValues[field.id].map { entry(field: field, value: $0) }
            }
    }

    /// 1項目の要約を作ります。
    ///
    /// 責務: 単位記号と選択肢のキーを定義から引きます。
    private static func entry(
        field: MaintenanceFieldDefinition,
        value: MaintenanceFieldValue
    ) -> MaintenanceFieldValueSummaryEntry {
        MaintenanceFieldValueSummaryEntry(
            fieldID: field.id,
            fieldLocalizationKey: field.localizationKey,
            value: value,
            unitSymbol: unitSymbol(of: field.kind),
            optionLocalizationKeys: optionKeys(for: value, kind: field.kind)
        )
    }

    /// 数値項目の単位記号を返します。
    private static func unitSymbol(of kind: MaintenanceFieldKind) -> String? {
        if case let .number(unitSymbol) = kind { return unitSymbol }
        return nil
    }

    /// 選ばれた選択肢のキーを値の順に返します。カタログにない ID は除きます。
    private static func optionKeys(for value: MaintenanceFieldValue, kind: MaintenanceFieldKind) -> [String] {
        let options: [MaintenanceFieldOption]
        switch kind {
        case let .choice(list), let .multiChoice(list): options = list
        default: return []
        }
        let selected: [String]
        switch value {
        case let .choice(id): selected = [id]
        case let .choices(ids): selected = ids
        default: return []
        }
        return selected.compactMap { id in options.first { $0.id == id }?.localizationKey }
    }
}
