import Foundation
import ZD8Domain

/// 部品1つの前回の作業と次回の目安です。
nonisolated struct MaintenanceDueStatus: Equatable, Sendable {
    /// 対象の部品です。
    let partID: MaintenanceCatalogPartID
    /// 前回の実施日時です。
    let lastPerformedAt: Date
    /// 前回の走行距離です。
    let lastOdometerKilometers: Double?
    /// 期間から求めた期限日です。
    let dueDate: Date?
    /// 距離から求めた期限の走行距離です。
    let dueOdometerKilometers: Double?
    /// 期限までの残り距離です。負なら超過です。
    let remainingKilometers: Double?
    /// 期限までの残り日数です。負なら超過です。
    let remainingDays: Int?
    /// 余裕の段階です。
    let level: MaintenanceDueLevel
}
