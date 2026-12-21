import Foundation
import ZD8Domain

/// 保存前に整備入力の必須項目と値の範囲を確かめます。
nonisolated enum MaintenanceDraftValidator: Sendable {
    /// 入力の問題を決まった順序で返します。
    ///
    /// 責務: 明細なし・部品なし(損傷の記録では場所なし・種類なし)、走行距離の負、費用の負を順に調べます。空なら保存できます。
    /// - Parameter draft: 確かめる入力。
    /// - Returns: 問題の一覧。
    static func issues(for draft: MaintenanceEditorDraft) -> [MaintenanceDraftIssue] {
        var result = draft.damage.map(damageIssues) ?? workItemIssues(for: draft)
        if let odometer = draft.odometerKilometers, odometer < 0 { result.append(.negativeOdometer) }
        let costs = [draft.totalCost] + draft.workItems.map(\.cost)
        if costs.contains(where: { ($0 ?? 0) < 0 }) { result.append(.negativeCost) }
        return result
    }

    /// 通常の記録の明細の問題を返します。
    ///
    /// 責務: 明細なしと、部品も部品名もない明細を調べます。
    private static func workItemIssues(for draft: MaintenanceEditorDraft) -> [MaintenanceDraftIssue] {
        var result: [MaintenanceDraftIssue] = []
        if draft.workItems.isEmpty { result.append(.noWorkItems) }
        for item in draft.workItems where item.partID == nil && isBlank(item.customPartName) {
            result.append(.missingPart(item.id))
        }
        return result
    }

    /// 損傷の記録の問題を返します。
    ///
    /// 責務: 場所と種類の未入力を調べます。
    private static func damageIssues(for damage: MaintenanceDamageReport) -> [MaintenanceDraftIssue] {
        var result: [MaintenanceDraftIssue] = []
        if damage.locations.isEmpty { result.append(.missingDamageLocation) }
        if damage.kind == nil { result.append(.missingDamageKind) }
        return result
    }

    /// 空白と改行だけの文字列かを返します。
    ///
    /// 責務: 部品名の空判定を1か所にまとめます。
    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
