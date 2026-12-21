import Foundation

/// 次回交換や点検の目安です。距離と期間のどちらか、または両方を持てます。
nonisolated public struct MaintenanceInterval: Equatable, Codable, Sendable {
    /// 次回までの距離(km)です。
    public var kilometers: Double?
    /// 次回までの期間(か月)です。
    public var months: Int?

    /// 距離と期間から目安を生成します。
    ///
    /// 責務: 次回目安の距離と期間を1件にまとめます。
    /// - Parameters:
    ///   - kilometers: 次回までの距離(km)。
    ///   - months: 次回までの期間(か月)。
    public init(kilometers: Double? = nil, months: Int? = nil) {
        self.kilometers = kilometers
        self.months = months
    }
}
