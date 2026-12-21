import Foundation
import ZD8Domain

/// 入口の種類から、整備入力と明細の初期値を作ります。
nonisolated enum MaintenanceDraftFactory: Sendable {
    /// 旧形式の互換項目です。「前回と同じ」では写しません。
    private static let legacyFieldIDs: Set<MaintenanceFieldID> = [.legacyComponent, .legacyOperation]

    /// 入口に応じた新規入力を作ります。
    ///
    /// 責務: 共通欄の初期値と、入口の明細を組み立て、その時点を編集開始の内容として記憶します。
    /// - Parameters:
    ///   - request: 入口の種類。
    ///   - vehicleID: 対象の車両。
    ///   - records: 「前回と同じ」の元にする記録。
    ///   - catalog: 既定の次回目安を引くカタログ。
    ///   - odometerReading: 車両の最新の読み取り値。nil なら同じ車両の記録の最大値を使います。
    ///   - now: 実施日時と作成日時。
    /// - Returns: 新規の入力。
    static func makeDraft(
        request: MaintenanceEntryRequest,
        vehicleID: VehicleID,
        records: [MaintenanceRecord],
        catalog: MaintenanceCatalog,
        odometerReading: Double?,
        now: Date
    ) -> MaintenanceEditorDraft {
        var draft = MaintenanceEditorDraft(vehicleID: vehicleID, now: now)
        draft.odometerKilometers = odometerReading ?? maxOdometer(vehicleID: vehicleID, records: records)
        if request == .damage { draft.damage = MaintenanceDamageReport() }
        draft.workItems = workTargets(for: request).map {
            makeWorkItem(partID: $0.0, workType: $0.1, vehicleID: vehicleID, records: records, catalog: catalog)
        }
        draft.resetBaseline()
        return draft
    }

    /// 入口の種類から、明細にする (部品, 作業の型) を決めます。損傷の記録は明細を持ちません。
    ///
    /// 責務: 入口ごとの明細の元を1か所にまとめます。
    private static func workTargets(for request: MaintenanceEntryRequest) -> [(MaintenanceCatalogPartID?, MaintenanceWorkType)] {
        switch request {
        case let .shortcut(shortcut): shortcut.items.map { ($0.partID, $0.workType) }
        case let .part(partID, workType): [(partID, workType)]
        case .freeform: [(nil, .partReplacement)]
        case .damage: []
        }
    }

    /// 部品と作業の型から明細の初期値を作ります。
    ///
    /// 責務: 同じ車両の同じ部品の最新の明細を「前回と同じ」として写し、次回目安を決めます。
    /// - Parameters:
    ///   - partID: 部品。nil なら自由記録。
    ///   - workType: 作業の型。
    ///   - vehicleID: 対象の車両。
    ///   - records: 前回の明細を探す記録。
    ///   - catalog: 既定の次回目安を引くカタログ。
    /// - Returns: 新しい明細。
    static func makeWorkItem(
        partID: MaintenanceCatalogPartID?,
        workType: MaintenanceWorkType,
        vehicleID: VehicleID,
        records: [MaintenanceRecord],
        catalog: MaintenanceCatalog
    ) -> MaintenanceWorkItem {
        guard let partID else { return MaintenanceWorkItem(workType: workType) }
        let previous = latestItem(partID: partID, vehicleID: vehicleID, records: records)
        return MaintenanceWorkItem(
            workType: workType,
            partID: partID,
            fieldValues: (previous?.fieldValues ?? [:]).filter { !legacyFieldIDs.contains($0.key) },
            nextDue: previous?.nextDue ?? catalog.part(for: partID)?.defaultInterval
        )
    }

    /// 同じ車両の削除されていない記録の最大の走行距離を返します。
    ///
    /// 責務: 読み取り値がないときの走行距離の初期値を決めます。
    private static func maxOdometer(vehicleID: VehicleID, records: [MaintenanceRecord]) -> Double? {
        records
            .filter { $0.vehicleID == vehicleID && $0.deletedAt == nil }
            .compactMap(\.odometerKilometers)
            .max()
    }

    /// 同じ車両で同じ部品の一番新しい明細を探します。
    ///
    /// 責務: 削除されていない記録を実施日時の新しい順に見て、最初の該当明細を返します。
    private static func latestItem(
        partID: MaintenanceCatalogPartID,
        vehicleID: VehicleID,
        records: [MaintenanceRecord]
    ) -> MaintenanceWorkItem? {
        var best: (date: Date, item: MaintenanceWorkItem)?
        for record in records where record.vehicleID == vehicleID && record.deletedAt == nil && !record.isDamageReport {
            guard let item = record.workItems.first(where: { $0.partID == partID }) else { continue }
            if let current = best, current.date >= record.performedAt { continue }
            best = (record.performedAt, item)
        }
        return best?.item
    }
}
