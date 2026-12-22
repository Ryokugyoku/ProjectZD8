import Foundation

/// シビアコンディション該当項目の定量分解集計結果です。
nonisolated public struct SevereConditionBreakdown: Equatable, Sendable {
    /// 短距離走行セッションの比率（0.0...1.0）です。距離計測可能なセッションがない場合は `nil`。
    public let shortTripRatio: Double?
    /// 短距離しきい値未満だったセッション件数です。
    public let shortTripCount: Int
    /// 距離を計測できた有効セッション件数です。
    public let eligibleDistanceSessionCount: Int
    /// 低速・渋滞走行（しきい値車速未満）の時間比率（0.0...1.0）です。車速未取得時は `nil`。
    public let lowSpeedRatio: Double?
    /// 低速・渋滞走行の累積滞在時間（秒）です。
    public let lowSpeedDurationSeconds: Double
    /// 高回転または高負荷のいずれかに該当した時間比率（0.0...1.0）です。回転数・負荷とも未取得時は `nil`。
    public let highRPMOrLoadRatio: Double?
    /// 高回転しきい値以上の時間比率（0.0...1.0）です。回転数未取得時は `nil`。
    public let highRPMRatio: Double?
    /// 高負荷しきい値以上の時間比率（0.0...1.0）です。エンジン負荷未取得時は `nil`。
    public let highLoadRatio: Double?
    /// 登坂・山岳走行（しきい値勾配以上）の移動距離比率（0.0...1.0）です。有効標高データ不在時は `nil`。
    public let uphillMountainRatio: Double?
    /// 有効な位置サンプルから積算した累積獲得標高（m）です。
    public let totalElevationGainMeters: Double
    /// 悪天候または極端気温セッションの比率（0.0...1.0）です。気象要約不在時は `nil`。
    public let adverseWeatherOrExtremeTempRatio: Double?
    /// 降水・湿潤・強風などの悪天候に該当したセッション件数です。
    public let adverseWeatherSessionCount: Int
    /// 極端低温または極端高温に該当したセッション件数です。
    public let extremeTemperatureSessionCount: Int
    /// 気象要約が存在した対象セッション件数です。
    public let eligibleWeatherSessionCount: Int
    /// 取得可能なシビアコンディション各項目比率の単純平均（0.0...1.0）です。全項目欠損時は `nil`。
    public let compositeSevereConditionRatio: Double?
    /// 算出根拠インスペクター用の詳細記述です。
    public let evidence: CalculationEvidenceDescriptor

    /// シビアコンディション定量分解結果を生成します。
    ///
    /// 責務: 5 観点のシビアコンディション定量比率・件数・獲得標高および算出根拠を保持します。
    public init(
        shortTripRatio: Double?,
        shortTripCount: Int,
        eligibleDistanceSessionCount: Int,
        lowSpeedRatio: Double?,
        lowSpeedDurationSeconds: Double,
        highRPMOrLoadRatio: Double?,
        highRPMRatio: Double?,
        highLoadRatio: Double?,
        uphillMountainRatio: Double?,
        totalElevationGainMeters: Double,
        adverseWeatherOrExtremeTempRatio: Double?,
        adverseWeatherSessionCount: Int,
        extremeTemperatureSessionCount: Int,
        eligibleWeatherSessionCount: Int,
        compositeSevereConditionRatio: Double?,
        evidence: CalculationEvidenceDescriptor
    ) {
        self.shortTripRatio = shortTripRatio.map { min(max(0, $0), 1) }
        self.shortTripCount = max(0, shortTripCount)
        self.eligibleDistanceSessionCount = max(0, eligibleDistanceSessionCount)
        self.lowSpeedRatio = lowSpeedRatio.map { min(max(0, $0), 1) }
        self.lowSpeedDurationSeconds = max(0, lowSpeedDurationSeconds)
        self.highRPMOrLoadRatio = highRPMOrLoadRatio.map { min(max(0, $0), 1) }
        self.highRPMRatio = highRPMRatio.map { min(max(0, $0), 1) }
        self.highLoadRatio = highLoadRatio.map { min(max(0, $0), 1) }
        self.uphillMountainRatio = uphillMountainRatio.map { min(max(0, $0), 1) }
        self.totalElevationGainMeters = max(0, totalElevationGainMeters)
        self.adverseWeatherOrExtremeTempRatio = adverseWeatherOrExtremeTempRatio.map { min(max(0, $0), 1) }
        self.adverseWeatherSessionCount = max(0, adverseWeatherSessionCount)
        self.extremeTemperatureSessionCount = max(0, extremeTemperatureSessionCount)
        self.eligibleWeatherSessionCount = max(0, eligibleWeatherSessionCount)
        self.compositeSevereConditionRatio = compositeSevereConditionRatio.map { min(max(0, $0), 1) }
        self.evidence = evidence
    }
}
