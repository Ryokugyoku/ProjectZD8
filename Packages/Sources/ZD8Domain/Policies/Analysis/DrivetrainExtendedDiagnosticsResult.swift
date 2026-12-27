import Foundation

/// 駆動・ミッション系統（#15）の Tier 1 拡張診断の統合解析結果です。
nonisolated public struct DrivetrainExtendedDiagnosticsResult: Equatable, Sendable {
    /// 疎側 `turbine_speed` 起点で密側 `engine_speed` と結合した 1 件の観測ペアです。
    nonisolated public struct TorqueConverterJoinedSample: Equatable, Sendable {
        /// 起点となった `turbine_speed` の観測時刻です。
        public let observedAt: Date
        /// タービン回転数（rpm）です。
        public let turbineSpeedRPM: Double
        /// 許容窓内で最近傍結合されたエンジン回転数（rpm）です。
        public let engineSpeedRPM: Double
        /// トルコン速度比（`turbine_speed / engine_speed`）です。`engine_speed == 0` または非有限時は `nil` です。
        public let speedRatio: Double?
        /// スリップ回転差（`engine_speed - turbine_speed`、rpm）です。
        public let slipRPM: Double

        /// トルコン結合観測ペアを生成します。
        ///
        /// 責務: 疎側時刻・両回転数・速度比（ゼロ除算防止済み）・スリップ回転差を不変値として保持します。
        public init(
            observedAt: Date,
            turbineSpeedRPM: Double,
            engineSpeedRPM: Double,
            speedRatio: Double?,
            slipRPM: Double
        ) {
            self.observedAt = observedAt
            self.turbineSpeedRPM = turbineSpeedRPM
            self.engineSpeedRPM = engineSpeedRPM
            self.speedRatio = speedRatio
            self.slipRPM = slipRPM
        }
    }

    /// 異密度疎サンプル起点結合に基づくトルコン速度比・スリップ回転差解析結果です。
    nonisolated public struct TorqueConverterAnalysis: Equatable, Sendable {
        /// 疎側 `turbine_speed` の有効観測全件数です。
        public let sparseSampleCount: Int
        /// 許容窓内で密側 `engine_speed` と結合できたペア数です。
        public let joinedPairCount: Int
        /// 結合時に実際に採用した許容窓（秒）です。
        public let toleranceSeconds: TimeInterval
        /// 結合された全観測ペア配列です。
        public let joinedSamples: [TorqueConverterJoinedSample]
        /// 有効速度比（`engine_speed != 0`）のロバスト統計です。算出不能時は `nil` です。
        public let speedRatioStatistics: TelemetryMetricStatistics?
        /// スリップ回転差（`engine_speed - turbine_speed`）のロバスト統計です。結合 0 件時は `nil` です。
        public let slipRPMStatistics: TelemetryMetricStatistics?
        /// 透明性インスペクター用の算出根拠記述モデルです。
        public let evidence: CalculationEvidenceDescriptor

        /// 疎側観測および結合ペアがいずれも 0 件の空結果かを示します。
        public var isEmpty: Bool {
            sparseSampleCount == 0 && joinedSamples.isEmpty
        }

        /// トルコン速度比・スリップ回転差解析結果を生成します。
        ///
        /// 責務: 疎側件数・結合ペア数・実採用許容窓・統計値・算出根拠を不変値として保持します。
        public init(
            sparseSampleCount: Int,
            joinedPairCount: Int,
            toleranceSeconds: TimeInterval,
            joinedSamples: [TorqueConverterJoinedSample],
            speedRatioStatistics: TelemetryMetricStatistics?,
            slipRPMStatistics: TelemetryMetricStatistics?,
            evidence: CalculationEvidenceDescriptor
        ) {
            self.sparseSampleCount = max(0, sparseSampleCount)
            self.joinedPairCount = max(0, joinedPairCount)
            self.toleranceSeconds = toleranceSeconds
            self.joinedSamples = joinedSamples
            self.speedRatioStatistics = speedRatioStatistics
            self.slipRPMStatistics = slipRPMStatistics
            self.evidence = evidence
        }
    }

    /// 離散状態値ごとのサンプル件数と占有比率です。
    nonisolated public struct DiscreteStateCount: Equatable, Sendable {
        /// 正規化された状態数値です。
        public let stateValue: Double
        /// 状態値に対応する表示用ラベルです。
        public let stateLabel: String
        /// 当該状態の観測サンプル数です。
        public let sampleCount: Int
        /// 全有効サンプル数に対する占有比率（`0...1`）です。
        public let ratio: Double

        /// 離散状態別カウントを生成します。
        ///
        /// 責務: 個別状態値・ラベル・サンプル数・占有比率を不変値として保持します。
        public init(
            stateValue: Double,
            stateLabel: String,
            sampleCount: Int,
            ratio: Double
        ) {
            self.stateValue = stateValue
            self.stateLabel = stateLabel
            self.sampleCount = max(0, sampleCount)
            self.ratio = min(max(ratio, 0), 1)
        }
    }

    /// ギア段・シフト位置・クラッチ・ロックアップ等の離散状態指標の観察結果です。
    nonisolated public struct DiscreteMetricObservation: Equatable, Sendable {
        /// 対応する共通指標キーです。
        public let canonicalMetricKey: CanonicalMetricKey
        /// 採用された OBD 要求識別子です。
        public let request: OBDPIDRequest
        /// 表示名称またはローカライズキーです。
        public let displayName: String
        /// 数値の単位です。
        public let unit: String
        /// 基本統計値（最小・中央値・p95・最大・最新値・サンプル件数）です。
        public let statistics: TelemetryMetricStatistics
        /// 状態値昇順のサンプル件数分布です。
        public let stateCounts: [DiscreteStateCount]
        /// 0/1 離散値指標における ON（`>= 0.5`）サンプル数です。非 0/1 指標では `nil` です。
        public let onSampleCount: Int?
        /// 0/1 離散値指標における非 ON から ON への立ち上がり回数です。非 0/1 指標では `nil` です。
        public let onTransitionCount: Int?
        /// 0/1 離散値指標における ON サンプル比率（`0...1`）です。非 0/1 指標では `nil` です。
        public let onRatio: Double?
        /// 透明性インスペクター用の算出根拠記述モデルです。
        public let evidence: CalculationEvidenceDescriptor

        /// 離散状態指標の観察結果を生成します。
        ///
        /// 責務: 統計値・状態別分布・0/1 ON 集計・算出根拠を不変値として保持します。
        public init(
            canonicalMetricKey: CanonicalMetricKey,
            request: OBDPIDRequest,
            displayName: String,
            unit: String,
            statistics: TelemetryMetricStatistics,
            stateCounts: [DiscreteStateCount],
            onSampleCount: Int?,
            onTransitionCount: Int?,
            onRatio: Double?,
            evidence: CalculationEvidenceDescriptor
        ) {
            self.canonicalMetricKey = canonicalMetricKey
            self.request = request
            self.displayName = displayName
            self.unit = unit
            self.statistics = statistics
            self.stateCounts = stateCounts
            self.onSampleCount = onSampleCount
            self.onTransitionCount = onTransitionCount
            self.onRatio = onRatio
            self.evidence = evidence
        }
    }

    /// ライン圧等の連続値拡張指標の観察結果です。
    nonisolated public struct ContinuousMetricObservation: Equatable, Sendable {
        /// 対応する共通指標キーです。
        public let canonicalMetricKey: CanonicalMetricKey
        /// 採用された OBD 要求識別子です。
        public let request: OBDPIDRequest
        /// 表示名称またはローカライズキーです。
        public let displayName: String
        /// 数値の単位です。
        public let unit: String
        /// ロバスト統計値（最小・中央値・p95・最大・最新値・サンプル件数）です。
        public let statistics: TelemetryMetricStatistics
        /// 透明性インスペクター用の算出根拠記述モデルです。
        public let evidence: CalculationEvidenceDescriptor

        /// 連続値拡張指標の観察結果を生成します。
        ///
        /// 責務: 統計値・単位・算出根拠を不変値として保持します。
        public init(
            canonicalMetricKey: CanonicalMetricKey,
            request: OBDPIDRequest,
            displayName: String,
            unit: String,
            statistics: TelemetryMetricStatistics,
            evidence: CalculationEvidenceDescriptor
        ) {
            self.canonicalMetricKey = canonicalMetricKey
            self.request = request
            self.displayName = displayName
            self.unit = unit
            self.statistics = statistics
            self.evidence = evidence
        }
    }

    /// トルコン速度比・スリップ回転差解析結果です。`turbine_speed` 未観測時は `nil` です。
    public let torqueConverter: TorqueConverterAnalysis?
    /// ギアポジション（`gear_position`）観察結果です。未観測時は `nil` です。
    public let gearPosition: DiscreteMetricObservation?
    /// シフトレバー位置（`shift_position`）観察結果です。未観測時は `nil` です。
    public let shiftPosition: DiscreteMetricObservation?
    /// クラッチスイッチ（`clutch_switch`）観察結果です。未観測時は `nil` です。
    public let clutchSwitch: DiscreteMetricObservation?
    /// ロックアップクラッチ状態（`lockup_clutch_state`）観察結果です。未観測時は `nil` です。
    public let lockupClutchState: DiscreteMetricObservation?
    /// トランスミッションライン圧（`line_pressure`）観察結果です。未観測時は `nil` です。
    public let linePressure: ContinuousMetricObservation?

    /// いずれか 1 項目以上の拡張診断観察が存在するかを示します。
    public var hasAnyObservation: Bool {
        torqueConverter != nil || gearPosition != nil || shiftPosition != nil
            || clutchSwitch != nil || lockupClutchState != nil || linePressure != nil
    }

    /// 駆動・ミッション拡張診断結果を生成します。
    ///
    /// 責務: トルコン結合解析および 5 種類の駆動系拡張指標観察を統合保持します。
    public init(
        torqueConverter: TorqueConverterAnalysis?,
        gearPosition: DiscreteMetricObservation?,
        shiftPosition: DiscreteMetricObservation?,
        clutchSwitch: DiscreteMetricObservation?,
        lockupClutchState: DiscreteMetricObservation?,
        linePressure: ContinuousMetricObservation?
    ) {
        self.torqueConverter = torqueConverter
        self.gearPosition = gearPosition
        self.shiftPosition = shiftPosition
        self.clutchSwitch = clutchSwitch
        self.lockupClutchState = lockupClutchState
        self.linePressure = linePressure
    }
}
