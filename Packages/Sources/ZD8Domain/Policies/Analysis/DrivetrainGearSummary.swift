import Foundation

/// 有段トランスミッション解析における各ギア段の滞在・回転数集計値です。
nonisolated public struct DrivetrainGearSummary: Equatable, Sendable {
    /// ギア段数（1 始まり）です。
    public let gearNumber: Int
    /// 基準としたギア比（設定値または自動クラスタ中心値）です。
    public let referenceRatio: Double
    /// 基準比が総減速比換算か速度/回転数比かを示します。
    public let isConfiguredGearRatio: Bool
    /// 当該ギア段に滞在した累積時間（秒）です。
    public let durationSeconds: Double
    /// 全有効走行時間に対する滞在比率（0.0...1.0）です。
    public let usageRatio: Double
    /// 当該ギア段での平均エンジン回転数（rpm）です。
    public let averageRPM: Double
    /// 当該ギア段での最小エンジン回転数（rpm）です。
    public let minimumRPM: Double
    /// 当該ギア段での最大エンジン回転数（rpm）です。
    public let maximumRPM: Double
    /// 当該ギア段として集計された 0.5 秒ウィンドウ数です。
    public let windowCount: Int

    /// 各ギア段の集計値を生成します。
    ///
    /// 責務: 1 ギア段分の滞在時間・比率・回転数統計を保持します。
    /// - Parameters:
    ///   - gearNumber: ギア段数（1 始まり）。
    ///   - referenceRatio: 基準ギア比またはクラスタ代表比。
    ///   - isConfiguredGearRatio: ユーザー設定ギア比との直接比較による値か。
    ///   - durationSeconds: 累積滞在時間（秒）。
    ///   - usageRatio: 全体に対する滞在比率（0.0...1.0）。
    ///   - averageRPM: 平均回転数（rpm）。
    ///   - minimumRPM: 最小回転数（rpm）。
    ///   - maximumRPM: 最大回転数（rpm）。
    ///   - windowCount: 0.5 秒ウィンドウ件数。
    public init(
        gearNumber: Int,
        referenceRatio: Double,
        isConfiguredGearRatio: Bool,
        durationSeconds: Double,
        usageRatio: Double,
        averageRPM: Double,
        minimumRPM: Double,
        maximumRPM: Double,
        windowCount: Int
    ) {
        self.gearNumber = max(1, gearNumber)
        self.referenceRatio = referenceRatio
        self.isConfiguredGearRatio = isConfiguredGearRatio
        self.durationSeconds = max(0, durationSeconds)
        self.usageRatio = min(max(0, usageRatio), 1)
        self.averageRPM = averageRPM
        self.minimumRPM = minimumRPM
        self.maximumRPM = maximumRPM
        self.windowCount = max(0, windowCount)
    }
}
