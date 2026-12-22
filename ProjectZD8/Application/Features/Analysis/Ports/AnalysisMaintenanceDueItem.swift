import Foundation
import ZD8Domain

/// `Analysis` 層で参照する部品 1 件分の次回交換目安 DTO です（`MaintenanceDueStatusCalculator` 非依存）。
nonisolated struct AnalysisMaintenanceDueItem: Equatable, Identifiable, Sendable {
    /// 対象の標準部品 ID です。
    let partID: MaintenanceCatalogPartID
    /// この部品が所属する解析 4 ドメインの集合です。
    let domains: Set<AnalysisMaintenanceDomain>
    /// 前回実施日時です。
    let lastPerformedAt: Date
    /// 前回実施時の走行距離（km）です。
    let lastOdometerKilometers: Double?
    /// 期間基準の次回目安日です。
    let dueDate: Date?
    /// 距離基準の次回目安走行距離（km）です。
    let dueOdometerKilometers: Double?
    /// 設定目安までの残り走行距離（km）です。負値は目安超過を示します。
    let remainingKilometers: Double?
    /// 設定目安までの残り日数です。負値は目安超過を示します。
    let remainingDays: Int?
    /// 設定目安に対する余裕段階です。
    let level: AnalysisMaintenanceDueLevel

    /// `Identifiable` が使用する安定識別子です。
    var id: String { partID.rawValue }
}
