import Foundation
import ZD8Domain

/// `Analysis` 層から `MaintenanceDueStatusCalculator` 具象型へ依存せず整備サマリーを取得するポートです。
nonisolated protocol AnalysisMaintenanceReadPort: Sendable {
    /// 指定車両・アカウントの整備次回目安・4ドメイン別記録・最新オイルメタデータを読み込みます。
    ///
    /// 責務: 削除済み記録（`deletedAt != nil`）および損傷記録を除外し、4 ドメイン分類済みの DTO を返します。
    /// - Parameters:
    ///   - vehicleID: 対象車両識別子。
    ///   - accountIdentifier: 所有アカウント識別子。
    ///   - currentOdometerKilometers: OBD 等から判明している現在走行距離（km）。
    ///   - referenceDate: 次回目安の日数残量計算に用いる基準日時。
    /// - Returns: 算出済み DTO を含む整備統合サマリー。
    func loadSummary(
        vehicleID: VehicleID,
        accountIdentifier: String,
        currentOdometerKilometers: Double?,
        referenceDate: Date
    ) async throws -> AnalysisMaintenanceSummary
}
