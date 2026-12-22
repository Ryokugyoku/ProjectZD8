import Foundation

/// 熱マネジメント系統（油温熱負荷・未暖気走行・冷却リカバリー・巡航水温安定帯）の横断解析結果です。
nonisolated public struct ThermalManagementAnalysisResult: Equatable, Sendable {
    /// 巡航時冷却水温の客観的な安定帯傾向です。
    nonisolated public enum CruiseCoolantTendency: String, CaseIterable, Codable, Equatable, Sendable {
        /// 巡航条件を満たす水温サンプルが不足しています。
        case insufficientData
        /// 巡航時平均水温が 78.0°C 未満で推移しており、低温側推移（サーモスタット開弁保持等確認目安）です。
        case overcoolingTendency
        /// 巡航時水温が 78.0〜100.0°C の範囲かつ小さな変動幅で推移しています。
        case stableBand
        /// 巡航時平均水温が 100.0°C を超えて推移しており、高温側推移（冷却循環・放熱確認目安）です。
        case elevatedTemperatureTendency
        /// 巡航時水温の標準偏差が 5.0°C 以上で、変動幅拡大傾向が見られます。
        case wideFluctuation
    }

    /// 油温（`01/5C`）の帯別滞在時間・累積熱負荷指数の観察結果です。
    nonisolated public struct OilThermalLoadObservation: Equatable, Sendable {
        /// 判定に適用された注意帯下限温度（°C）です。
        public let warningTemperatureCelsius: Double
        /// 判定に適用された高負荷帯下限温度（°C）です。
        public let severeTemperatureCelsius: Double
        /// 通常帯（注意帯未満）の滞在時間（秒）です。
        public let normalDurationSeconds: TimeInterval
        /// 注意帯（注意帯以上〜高負荷帯未満）の滞在時間（秒）です。
        public let warningDurationSeconds: TimeInterval
        /// 高負荷帯（高負荷帯以上）の滞在時間（秒）です。
        public let severeDurationSeconds: TimeInterval
        /// 信頼観測区間から集計した総観察時間（秒）です。
        public let totalObservedDurationSeconds: TimeInterval
        /// 通常帯の滞在比率（0...1）です。
        public let normalRatio: Double
        /// 注意帯の滞在比率（0...1）です。
        public let warningRatio: Double
        /// 高負荷帯の滞在比率（0...1）です。
        public let severeRatio: Double
        /// 観測された最高油温（°C）です。
        public let maximumOilTemperatureCelsius: Double
        /// 観測された平均油温（°C）です。
        public let averageOilTemperatureCelsius: Double
        /// 帯別滞在比率とピーク温度から算出した累積熱負荷指数（0〜100）です。
        public let cumulativeHeatLoadIndex: Double
        /// 集計対象の有効 `01/5C` サンプル数です。
        public let sampleCount: Int
        /// 算出根拠記述モデルです。
        public let evidence: CalculationEvidenceDescriptor

        /// 油温熱負荷観察結果を生成します。
        ///
        /// 責務: 3 温度帯の滞在時間・比率・最高油温・累積熱負荷指数と算出根拠を保持します。
        public init(
            warningTemperatureCelsius: Double,
            severeTemperatureCelsius: Double,
            normalDurationSeconds: TimeInterval,
            warningDurationSeconds: TimeInterval,
            severeDurationSeconds: TimeInterval,
            totalObservedDurationSeconds: TimeInterval,
            normalRatio: Double,
            warningRatio: Double,
            severeRatio: Double,
            maximumOilTemperatureCelsius: Double,
            averageOilTemperatureCelsius: Double,
            cumulativeHeatLoadIndex: Double,
            sampleCount: Int,
            evidence: CalculationEvidenceDescriptor
        ) {
            self.warningTemperatureCelsius = warningTemperatureCelsius
            self.severeTemperatureCelsius = severeTemperatureCelsius
            self.normalDurationSeconds = max(0, normalDurationSeconds)
            self.warningDurationSeconds = max(0, warningDurationSeconds)
            self.severeDurationSeconds = max(0, severeDurationSeconds)
            self.totalObservedDurationSeconds = max(0, totalObservedDurationSeconds)
            self.normalRatio = min(max(normalRatio, 0), 1)
            self.warningRatio = min(max(warningRatio, 0), 1)
            self.severeRatio = min(max(severeRatio, 0), 1)
            self.maximumOilTemperatureCelsius = maximumOilTemperatureCelsius
            self.averageOilTemperatureCelsius = averageOilTemperatureCelsius
            self.cumulativeHeatLoadIndex = min(max(cumulativeHeatLoadIndex, 0), 100)
            self.sampleCount = max(0, sampleCount)
            self.evidence = evidence
        }
    }

    /// 未暖気状態での高回転／高負荷イベント観察結果です。
    nonisolated public struct ColdRunStressObservation: Equatable, Sendable {
        /// 未暖気判定に用いた上限温度しきい値（°C）です。
        public let coldRunThresholdCelsius: Double
        /// 未暖気高回転／高負荷イベントの発生回数です。
        public let eventCount: Int
        /// 未暖気高回転／高負荷状態の累積継続時間（秒）です。
        public let totalDurationSeconds: TimeInterval
        /// 未暖気高回転／高負荷中の最大エンジン回転数（rpm）です。
        public let maximumEngineSpeedRPM: Double?
        /// 未暖気高回転／高負荷中の最大計算エンジン負荷（%）です。
        public let maximumEngineLoadPercent: Double?
        /// 温度および回転数／負荷が揃って評価できた総サンプル数です。
        public let sampleCount: Int
        /// 未暖気高回転／高負荷条件に該当したサンプル数です。
        public let matchedSampleCount: Int
        /// 算出根拠記述モデルです。
        public let evidence: CalculationEvidenceDescriptor

        /// 未暖気高回転／高負荷観察結果を生成します。
        ///
        /// 責務: 発生回数・累積継続時間・最大回転数・最大負荷・算出根拠を保持します。
        public init(
            coldRunThresholdCelsius: Double,
            eventCount: Int,
            totalDurationSeconds: TimeInterval,
            maximumEngineSpeedRPM: Double?,
            maximumEngineLoadPercent: Double?,
            sampleCount: Int,
            matchedSampleCount: Int,
            evidence: CalculationEvidenceDescriptor
        ) {
            self.coldRunThresholdCelsius = coldRunThresholdCelsius
            self.eventCount = max(0, eventCount)
            self.totalDurationSeconds = max(0, totalDurationSeconds)
            self.maximumEngineSpeedRPM = maximumEngineSpeedRPM
            self.maximumEngineLoadPercent = maximumEngineLoadPercent
            self.sampleCount = max(0, sampleCount)
            self.matchedSampleCount = max(0, matchedSampleCount)
            self.evidence = evidence
        }
    }

    /// 高負荷・高温後の負荷低下時における冷却リカバリー観察結果です。
    nonisolated public struct CoolingRecoveryObservation: Equatable, Sendable {
        /// 抽出された有効冷却リカバリー区間数です。
        public let recoveryEpisodeCount: Int
        /// 水温の平均降下速度（°C/min、正値が温度低下）です。
        public let averageCoolantDropRateCelsiusPerMinute: Double?
        /// 水温の最大降下速度（°C/min）です。
        public let maximumCoolantDropRateCelsiusPerMinute: Double?
        /// 油温の平均降下速度（°C/min、`01/5C` 取得時のみ）です。
        public let averageOilDropRateCelsiusPerMinute: Double?
        /// 油温の最大降下速度（°C/min、`01/5C` 取得時のみ）です。
        public let maximumOilDropRateCelsiusPerMinute: Double?
        /// 冷却リカバリー区間に含まれた観測サンプル数です。
        public let sampleCount: Int
        /// 算出根拠記述モデルです。
        public let evidence: CalculationEvidenceDescriptor

        /// 冷却リカバリー観察結果を生成します。
        ///
        /// 責務: 負荷低下後の水温・油温降下速度統計と算出根拠を保持します。
        public init(
            recoveryEpisodeCount: Int,
            averageCoolantDropRateCelsiusPerMinute: Double?,
            maximumCoolantDropRateCelsiusPerMinute: Double?,
            averageOilDropRateCelsiusPerMinute: Double?,
            maximumOilDropRateCelsiusPerMinute: Double?,
            sampleCount: Int,
            evidence: CalculationEvidenceDescriptor
        ) {
            self.recoveryEpisodeCount = max(0, recoveryEpisodeCount)
            self.averageCoolantDropRateCelsiusPerMinute = averageCoolantDropRateCelsiusPerMinute
            self.maximumCoolantDropRateCelsiusPerMinute = maximumCoolantDropRateCelsiusPerMinute
            self.averageOilDropRateCelsiusPerMinute = averageOilDropRateCelsiusPerMinute
            self.maximumOilDropRateCelsiusPerMinute = maximumOilDropRateCelsiusPerMinute
            self.sampleCount = max(0, sampleCount)
            self.evidence = evidence
        }
    }

    /// 巡航時の冷却水温安定帯（サーモスタット・冷却循環傾向）の観察結果です。
    nonisolated public struct CruiseCoolantStabilityObservation: Equatable, Sendable {
        /// 巡航時水温の平均値（°C）です。
        public let averageCoolantCelsius: Double?
        /// 巡航時水温の標本標準偏差（°C）です。
        public let standardDeviationCoolantCelsius: Double?
        /// 巡航時水温の最小値（°C）です。
        public let minimumCoolantCelsius: Double?
        /// 巡航時水温の最大値（°C）です。
        public let maximumCoolantCelsius: Double?
        /// 巡航時水温の客観的傾向区分です。
        public let tendency: CruiseCoolantTendency
        /// 巡航条件に一致した水温サンプル数です。
        public let sampleCount: Int
        /// 算出根拠記述モデルです。
        public let evidence: CalculationEvidenceDescriptor

        /// 巡航時水温安定帯観察結果を生成します。
        ///
        /// 責務: 巡航時水温統計・傾向区分・算出根拠を保持します。
        public init(
            averageCoolantCelsius: Double?,
            standardDeviationCoolantCelsius: Double?,
            minimumCoolantCelsius: Double?,
            maximumCoolantCelsius: Double?,
            tendency: CruiseCoolantTendency,
            sampleCount: Int,
            evidence: CalculationEvidenceDescriptor
        ) {
            self.averageCoolantCelsius = averageCoolantCelsius
            self.standardDeviationCoolantCelsius = standardDeviationCoolantCelsius
            self.minimumCoolantCelsius = minimumCoolantCelsius
            self.maximumCoolantCelsius = maximumCoolantCelsius
            self.tendency = tendency
            self.sampleCount = max(0, sampleCount)
            self.evidence = evidence
        }
    }

    /// 解析対象となったセッション数です。
    public let analyzedSessionCount: Int
    /// 適用されたオイル熱負荷しきい値プロファイルです。
    public let appliedProfile: OilThermalThresholdProfile
    /// 油温（`01/5C`）帯別熱負荷観察結果です。`01/5C` 未取得時は `nil` です。
    public let oilThermalLoad: OilThermalLoadObservation?
    /// 未暖気高回転／高負荷イベント観察結果です。
    public let coldRunStress: ColdRunStressObservation
    /// 冷却リカバリー観察結果です。
    public let coolingRecovery: CoolingRecoveryObservation
    /// 巡航時水温安定帯観察結果です。
    public let cruiseCoolantStability: CruiseCoolantStabilityObservation

    /// 熱マネジメント解析結果を生成します。
    ///
    /// 責務: 油温熱負荷・未暖気走行・冷却リカバリー・巡航水温の観察結果一式を保持します。
    public init(
        analyzedSessionCount: Int,
        appliedProfile: OilThermalThresholdProfile,
        oilThermalLoad: OilThermalLoadObservation?,
        coldRunStress: ColdRunStressObservation,
        coolingRecovery: CoolingRecoveryObservation,
        cruiseCoolantStability: CruiseCoolantStabilityObservation
    ) {
        self.analyzedSessionCount = max(0, analyzedSessionCount)
        self.appliedProfile = appliedProfile
        self.oilThermalLoad = oilThermalLoad
        self.coldRunStress = coldRunStress
        self.coolingRecovery = coolingRecovery
        self.cruiseCoolantStability = cruiseCoolantStability
    }
}
