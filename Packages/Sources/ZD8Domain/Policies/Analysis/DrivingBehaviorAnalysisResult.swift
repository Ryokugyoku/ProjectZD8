import Foundation

/// 走行・ドライビング解析ポリシーの統合出力モデルです。
nonisolated public struct DrivingBehaviorAnalysisResult: Equatable, Sendable {
    /// 解析対象となったセッション件数です。
    public let sessionCount: Int
    /// 有効セッションから合算した総走行距離（km）です。
    public let totalDistanceKilometers: Double
    /// 有効セッションから合算した総走行・計測時間（秒）です。
    public let totalDurationSeconds: Double
    /// シビアコンディション定量分解結果です。
    public let severeConditionBreakdown: SevereConditionBreakdown
    /// 理論燃費（`MAF × λ` ベース）の気象・勾配負荷ウォーターフォール分解結果です。燃料系 PID 不在時は `nil`。
    public let fuelEconomyWaterfall: FuelEconomyWaterfallResult?
    /// 急加減速・定速巡航・高回転多用度等の運転スタイルプロファイルです。
    public let drivingStyle: DrivingStyleProfile

    /// 走行・ドライビング解析結果を生成します。
    ///
    /// 責務: シビアコンディション・理論燃費ウォーターフォール・運転スタイルの 3 観点を統合保持します。
    public init(
        sessionCount: Int,
        totalDistanceKilometers: Double,
        totalDurationSeconds: Double,
        severeConditionBreakdown: SevereConditionBreakdown,
        fuelEconomyWaterfall: FuelEconomyWaterfallResult?,
        drivingStyle: DrivingStyleProfile
    ) {
        self.sessionCount = max(0, sessionCount)
        self.totalDistanceKilometers = max(0, totalDistanceKilometers)
        self.totalDurationSeconds = max(0, totalDurationSeconds)
        self.severeConditionBreakdown = severeConditionBreakdown
        self.fuelEconomyWaterfall = fuelEconomyWaterfall
        self.drivingStyle = drivingStyle
    }
}
