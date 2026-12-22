import Foundation
import ZD8Domain

/// `Analysis` 層の各部位画面へ表示する完了済み整備作業明細 DTO です。
nonisolated struct AnalysisMaintenanceRecordItem: Equatable, Identifiable, Sendable {
    /// 元となった整備記録 ID です。
    let recordID: MaintenanceRecordID
    /// 明細行の安定識別子です。
    let workItemID: UUID
    /// 実施日時です。
    let performedAt: Date
    /// 実施時の走行距離（km）です。
    let odometerKilometers: Double?
    /// カタログ標準部品 ID です。自由入力部品の場合は `nil`。
    let partID: MaintenanceCatalogPartID?
    /// 自由入力の部品名称です。
    let customPartName: String
    /// 解析 4 ドメインへの所属集合です（`MaintenancePartAnalysisDomainMapper` により分類）。
    let domains: Set<AnalysisMaintenanceDomain>
    /// 実施した作業種別です。
    let workType: MaintenanceWorkType
    /// 粘度・規格・品番などの仕様サマリー文字列です。
    let specificationSummary: String?
    /// 記録メモです。
    let notes: String

    /// `Identifiable` が使用する一意識別子です。
    var id: UUID { workItemID }
}
