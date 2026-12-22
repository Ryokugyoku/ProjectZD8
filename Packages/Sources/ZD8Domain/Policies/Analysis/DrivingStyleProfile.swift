import Foundation

/// 速度微分・定速巡航・回転数活用から構成した客観的な運転スタイル集計プロファイルです。
nonisolated public struct DrivingStyleProfile: Equatable, Sendable {
    /// 速度微分ベースの急加速回数です。
    public let harshAccelerationCount: Int
    /// 速度微分ベースの急減速回数です。
    public let harshBrakingCount: Int
    /// 100 km あたりの急加速発生回数です。距離データ不足時は `nil`。
    public let harshAccelerationPer100Km: Double?
    /// 100 km あたりの急減速発生回数です。距離データ不足時は `nil`。
    public let harshBrakingPer100Km: Double?
    /// 定速巡航時間の割合（0.0...1.0）です。車速データ不足時は `nil`。
    public let steadyCruiseRatio: Double?
    /// 定速巡航の累積時間（秒）です。
    public let steadyCruiseDurationSeconds: Double
    /// 走行中の高回転多用度（高回転しきい値以上の時間比率 0.0...1.0）です。回転数未取得時は `nil`。
    public let highRPMUsageRatio: Double?
    /// 走行中の平均エンジン回転数（rpm）です。回転数未取得時は `nil`。
    public let averageDrivingRPM: Double?
    /// 走行中の 95 パーセンタイルエンジン回転数（rpm）です。回転数未取得時は `nil`。
    public let p95DrivingRPM: Double?
    /// 停止アイドリングの累積時間（秒）です。
    public let idleDurationSeconds: Double
    /// 計測総時間に対するアイドリング比率（0.0...1.0）です。計測時間不足時は `nil`。
    public let idleRatio: Double?
    /// 移動区間の平均車速（km/h）です。車速未取得時は `nil`。
    public let averageSpeedKilometersPerHour: Double?
    /// 観測された最高車速（km/h）です。車速未取得時は `nil`。
    public let maximumSpeedKilometersPerHour: Double?
    /// 算出根拠インスペクター用の詳細記述です。
    public let evidence: CalculationEvidenceDescriptor

    /// 運転スタイルプロファイルを生成します。
    ///
    /// 責務: 急加減速・定速巡航・高回転多用度・アイドリング・車速統計と算出根拠をまとめて保持します。
    public init(
        harshAccelerationCount: Int,
        harshBrakingCount: Int,
        harshAccelerationPer100Km: Double?,
        harshBrakingPer100Km: Double?,
        steadyCruiseRatio: Double?,
        steadyCruiseDurationSeconds: Double,
        highRPMUsageRatio: Double?,
        averageDrivingRPM: Double?,
        p95DrivingRPM: Double?,
        idleDurationSeconds: Double,
        idleRatio: Double?,
        averageSpeedKilometersPerHour: Double?,
        maximumSpeedKilometersPerHour: Double?,
        evidence: CalculationEvidenceDescriptor
    ) {
        self.harshAccelerationCount = max(0, harshAccelerationCount)
        self.harshBrakingCount = max(0, harshBrakingCount)
        self.harshAccelerationPer100Km = harshAccelerationPer100Km
        self.harshBrakingPer100Km = harshBrakingPer100Km
        self.steadyCruiseRatio = steadyCruiseRatio.map { min(max(0, $0), 1) }
        self.steadyCruiseDurationSeconds = max(0, steadyCruiseDurationSeconds)
        self.highRPMUsageRatio = highRPMUsageRatio.map { min(max(0, $0), 1) }
        self.averageDrivingRPM = averageDrivingRPM
        self.p95DrivingRPM = p95DrivingRPM
        self.idleDurationSeconds = max(0, idleDurationSeconds)
        self.idleRatio = idleRatio.map { min(max(0, $0), 1) }
        self.averageSpeedKilometersPerHour = averageSpeedKilometersPerHour
        self.maximumSpeedKilometersPerHour = maximumSpeedKilometersPerHour
        self.evidence = evidence
    }
}
