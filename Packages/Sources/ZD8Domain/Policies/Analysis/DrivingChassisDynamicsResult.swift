import Foundation

/// 走行・ドライビング系統（#16）の Tier 1 シャシー拡張診断ポリシーの統合解析結果です。
nonisolated public struct DrivingChassisDynamicsResult: Equatable, Sendable {
    /// 連続値シャシー指標の統計サマリーと算出根拠を保持します。
    nonisolated public struct MetricSummary: Equatable, Sendable {
        /// 統一または解決済みの単位文字列です。
        public let unit: String
        /// 有効サンプル件数です。
        public let sampleCount: Int
        /// 最小値です。
        public let minValue: Double
        /// 中央値（p50）です。
        public let medianValue: Double
        /// 95パーセンタイル値です。
        public let p95Value: Double
        /// 最大値です。
        public let maxValue: Double
        /// 時系列上の最新有効値です。
        public let latestValue: Double?
        /// 算出根拠インスペクター用の記述モデルです。
        public let evidence: CalculationEvidenceDescriptor

        /// 連続値指標サマリーを生成します。
        ///
        /// 責務: ロバスト統計値・単位・算出根拠を不変値として保持します。
        public init(
            unit: String,
            sampleCount: Int,
            minValue: Double,
            medianValue: Double,
            p95Value: Double,
            maxValue: Double,
            latestValue: Double?,
            evidence: CalculationEvidenceDescriptor
        ) {
            self.unit = unit
            self.sampleCount = max(0, sampleCount)
            self.minValue = minValue
            self.medianValue = medianValue
            self.p95Value = p95Value
            self.maxValue = maxValue
            self.latestValue = latestValue
            self.evidence = evidence
        }
    }

    /// ステアリング舵角の統計および左右最大操舵角を保持します。
    nonisolated public struct SteeringSummary: Equatable, Sendable {
        /// 符号付き舵角の基本統計です。
        public let statistics: MetricSummary
        /// 正方向（左操舵側、`> 0`）の最大舵角（`°`）です。該当サンプル不在時は `nil`。
        public let maxLeftAngleDegrees: Double?
        /// 負方向（右操舵側、`< 0`）の最大舵角絶対値（`°`）です。該当サンプル不在時は `nil`。
        public let maxRightAngleDegrees: Double?
        /// 左右を問わない最大絶対舵角（`°`）です。
        public let maxAbsoluteAngleDegrees: Double

        /// 有効舵角サンプル数です。
        public var sampleCount: Int { statistics.sampleCount }

        /// ステアリング舵角サマリーを生成します。
        ///
        /// 責務: 符号付き統計と左右方向別の最大操舵角を保持します。
        public init(
            statistics: MetricSummary,
            maxLeftAngleDegrees: Double?,
            maxRightAngleDegrees: Double?,
            maxAbsoluteAngleDegrees: Double
        ) {
            self.statistics = statistics
            self.maxLeftAngleDegrees = maxLeftAngleDegrees
            self.maxRightAngleDegrees = maxRightAngleDegrees
            self.maxAbsoluteAngleDegrees = max(0, maxAbsoluteAngleDegrees)
        }
    }

    /// ブレーキスイッチ（0/1 離散値）の作動回数・割合・滞在時間サマリーを保持します。
    nonisolated public struct BrakeSwitchSummary: Equatable, Sendable {
        /// 有効サンプル総数です。
        public let sampleCount: Int
        /// ON（`>= 0.5`）と判定されたサンプル件数です。
        public let onSampleCount: Int
        /// OFF から ON への立ち上がり（または途絶後再観測）回数です。
        public let onEventCount: Int
        /// ON サンプル割合（`0.0...1.0`）です。
        public let onSampleRatio: Double
        /// `.highFrequencyControl` 適応ギャップで積算した ON 合計秒数です。
        public let onTotalSeconds: TimeInterval
        /// 通信途絶を除いた有効観測合計秒数です。
        public let totalObservedSeconds: TimeInterval
        /// 有効サンプリング間隔の中央値（秒）です。算出不能時は `nil`。
        public let medianGapSeconds: TimeInterval?
        /// 算出根拠インスペクター用の記述モデルです。
        public let evidence: CalculationEvidenceDescriptor

        /// ブレーキスイッチサマリーを生成します。
        ///
        /// 責務: 離散スイッチの回数・サンプル割合・信頼積算秒数・算出根拠を保持します。
        public init(
            sampleCount: Int,
            onSampleCount: Int,
            onEventCount: Int,
            onSampleRatio: Double,
            onTotalSeconds: TimeInterval,
            totalObservedSeconds: TimeInterval,
            medianGapSeconds: TimeInterval?,
            evidence: CalculationEvidenceDescriptor
        ) {
            self.sampleCount = max(0, sampleCount)
            self.onSampleCount = max(0, onSampleCount)
            self.onEventCount = max(0, onEventCount)
            self.onSampleRatio = min(max(onSampleRatio, 0.0), 1.0)
            self.onTotalSeconds = max(0.0, onTotalSeconds)
            self.totalObservedSeconds = max(0.0, totalObservedSeconds)
            self.medianGapSeconds = medianGapSeconds
            self.evidence = evidence
        }
    }

    /// 4 輪車輪速の統一単位統計および左右・前後速度差統計を保持します。
    nonisolated public struct WheelSpeedsSummary: Equatable, Sendable {
        /// 4 輪および差分で統一された単位（`km/h`）です。
        public let unifiedUnit: String
        /// 前左輪（FL）の車輪速統計です。
        public let frontLeft: MetricSummary?
        /// 前右輪（FR）の車輪速統計です。
        public let frontRight: MetricSummary?
        /// 後左輪（RL）の車輪速統計です。
        public let rearLeft: MetricSummary?
        /// 後右輪（RR）の車輪速統計です。
        public let rearRight: MetricSummary?
        /// 同一・近接時刻結合による左右輪速度差（`|FL-FR|`, `|RL-RR|`）の統計です。結合 0 件時は `nil`。
        public let leftRightDifference: MetricSummary?
        /// 同一・近接時刻結合による前後輪速度差（`|FL-RL|`, `|FR-RR|`）の統計です。結合 0 件時は `nil`。
        public let frontRearDifference: MetricSummary?

        /// 4 輪車輪速サマリーを生成します。
        ///
        /// 責務: 単位統一済みの各輪統計と左右・前後速度差統計を不変値として保持します。
        public init(
            unifiedUnit: String = CanonicalMetricUnit.kilometersPerHour,
            frontLeft: MetricSummary?,
            frontRight: MetricSummary?,
            rearLeft: MetricSummary?,
            rearRight: MetricSummary?,
            leftRightDifference: MetricSummary?,
            frontRearDifference: MetricSummary?
        ) {
            self.unifiedUnit = unifiedUnit
            self.frontLeft = frontLeft
            self.frontRight = frontRight
            self.rearLeft = rearLeft
            self.rearRight = rearRight
            self.leftRightDifference = leftRightDifference
            self.frontRearDifference = frontRearDifference
        }
    }

    /// 解析対象としたセッション数です。
    public let analyzedSessionCount: Int
    /// ステアリング舵角サマリーです。有効サンプル不在時は `nil`。
    public let steeringAngle: SteeringSummary?
    /// ブレーキスイッチサマリーです。有効サンプル不在時は `nil`。
    public let brakeSwitch: BrakeSwitchSummary?
    /// ブレーキ油圧サマリーです。有効サンプル不在時は `nil`。
    public let brakePressure: MetricSummary?
    /// 4 輪車輪速および輪間速度差サマリーです。全 4 輪不在時は `nil`。
    public let wheelSpeeds: WheelSpeedsSummary?
    /// 横加速度（横 G）サマリーです。有効サンプル不在時は `nil`。
    public let lateralAcceleration: MetricSummary?
    /// 前後加速度（前後 G）サマリーです。有効サンプル不在時は `nil`。
    public let longitudinalAcceleration: MetricSummary?
    /// ヨーレートサマリーです。有効サンプル不在時は `nil`。
    public let yawRate: MetricSummary?

    /// シャシー拡張診断結果を生成します。
    ///
    /// 責務: 舵角・ブレーキ・4輪車輪速・前後横G・ヨーレートの診断結果を統合保持します。
    public init(
        analyzedSessionCount: Int,
        steeringAngle: SteeringSummary?,
        brakeSwitch: BrakeSwitchSummary?,
        brakePressure: MetricSummary?,
        wheelSpeeds: WheelSpeedsSummary?,
        lateralAcceleration: MetricSummary?,
        longitudinalAcceleration: MetricSummary?,
        yawRate: MetricSummary?
    ) {
        self.analyzedSessionCount = max(0, analyzedSessionCount)
        self.steeringAngle = steeringAngle
        self.brakeSwitch = brakeSwitch
        self.brakePressure = brakePressure
        self.wheelSpeeds = wheelSpeeds
        self.lateralAcceleration = lateralAcceleration
        self.longitudinalAcceleration = longitudinalAcceleration
        self.yawRate = yawRate
    }
}
