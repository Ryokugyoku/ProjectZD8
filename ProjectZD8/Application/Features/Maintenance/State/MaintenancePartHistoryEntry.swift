import Foundation
import ZD8Domain

/// 部品別履歴の1行です。
nonisolated struct MaintenancePartHistoryEntry: Equatable, Identifiable, Sendable {
    /// 記録と明細の組で一意な識別子です。
    var id: String { "\(recordID.rawValue.uuidString)-\(itemID.uuidString)" }

    /// 元の記録のIDです。
    let recordID: MaintenanceRecordID
    /// 元の明細のIDです。
    let itemID: UUID
    /// 実施日時です。
    let performedAt: Date
    /// 実施時の走行距離です。
    let odometerKilometers: Double?
    /// 作業の型です。
    let workType: MaintenanceWorkType
    /// 明細の入力値です。
    let fieldValues: [MaintenanceFieldID: MaintenanceFieldValue]
}
