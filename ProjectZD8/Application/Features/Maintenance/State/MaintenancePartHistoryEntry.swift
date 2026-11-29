import Foundation

/// 部品別履歴の1行です。
nonisolated struct MaintenancePartHistoryEntry: Equatable, Sendable {
    /// 元の記録のIDです。
    let recordID: MaintenanceRecordID
    /// 実施日時です。
    let performedAt: Date
    /// 実施時の走行距離です。
    let odometerKilometers: Double?
    /// 作業の型です。
    let workType: MaintenanceWorkType
    /// 明細の入力値です。
    let fieldValues: [MaintenanceFieldID: MaintenanceFieldValue]
}
