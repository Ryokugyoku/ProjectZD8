import Foundation

/// 理論燃費（`MAF × λ` または燃料流量ベース）の気象・勾配・冷間アイドル負荷ウォーターフォール分解結果です。
nonisolated public struct FuelEconomyWaterfallResult: Equatable, Sendable {
    /// 平坦・無風・標準大気・暖機後を基準としたベース理論燃費（km/L）です。
    public let baseTheoreticalKmPerL: Double
    /// すべての走行負荷を含んだ実測理論燃費（km/L）です。
    public let actualTheoreticalKmPerL: Double
    /// 勾配（登坂位置エネルギー等）による燃費影響量（km/L 差分、負荷増時は負値）です。
    public let gradeImpactKmPerL: Double
    /// 気象・空力（向かい風・空気密度）による燃費影響量（km/L 差分、負荷増時は負値）です。
    public let weatherAeroImpactKmPerL: Double
    /// 冷間走行・アイドリング損失による燃費影響量（km/L 差分、負荷増時は負値）です。
    public let coldAndIdleImpactKmPerL: Double
    /// 算出対象区間の総走行距離（km）です。
    public let totalDistanceKilometers: Double
    /// 算出対象区間の総消費燃料（L）です。
    public let totalFuelConsumedLiters: Double
    /// 当量比 `λ` の OBD 実測値を使用したかを示します（`false` の場合は `λ = 1.0` 仮定）。
    public let usedMeasuredEquivalenceRatio: Bool
    /// 標高データによる勾配影響計算を実施したかを示します。
    public let usedElevationData: Bool
    /// 気象データによる空力・空気密度影響計算を実施したかを示します。
    public let usedWeatherData: Bool
    /// 算出根拠インスペクター用の詳細記述です。
    public let evidence: CalculationEvidenceDescriptor

    /// 理論燃費ウォーターフォール分解結果を生成します。
    ///
    /// 責務: ベース理論燃費から実測理論燃費までの各項目の加法差分と前提条件を保持します。
    public init(
        baseTheoreticalKmPerL: Double,
        actualTheoreticalKmPerL: Double,
        gradeImpactKmPerL: Double,
        weatherAeroImpactKmPerL: Double,
        coldAndIdleImpactKmPerL: Double,
        totalDistanceKilometers: Double,
        totalFuelConsumedLiters: Double,
        usedMeasuredEquivalenceRatio: Bool,
        usedElevationData: Bool,
        usedWeatherData: Bool,
        evidence: CalculationEvidenceDescriptor
    ) {
        self.baseTheoreticalKmPerL = baseTheoreticalKmPerL
        self.actualTheoreticalKmPerL = actualTheoreticalKmPerL
        self.gradeImpactKmPerL = gradeImpactKmPerL
        self.weatherAeroImpactKmPerL = weatherAeroImpactKmPerL
        self.coldAndIdleImpactKmPerL = coldAndIdleImpactKmPerL
        self.totalDistanceKilometers = max(0, totalDistanceKilometers)
        self.totalFuelConsumedLiters = max(0, totalFuelConsumedLiters)
        self.usedMeasuredEquivalenceRatio = usedMeasuredEquivalenceRatio
        self.usedElevationData = usedElevationData
        self.usedWeatherData = usedWeatherData
        self.evidence = evidence
    }
}
