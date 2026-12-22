import Foundation

/// エンジン燃焼・吸気・点火系統の横断解析結果です。
nonisolated public struct EngineCombustionAnalysisResult: Equatable, Sendable {
    /// 湿り空気密度補正後の LTFT 偏位に対する客観的分類傾向です。
    nonisolated public enum LTFTAttributionTendency: String, CaseIterable, Codable, Equatable, Sendable {
        /// LTFT サンプルが不足しているため判定対象外です。
        case insufficientData
        /// 補正後 LTFT 偏位が参考範囲内に収まっています。
        case withinReferenceRange
        /// 実測 LTFT の偏位は湿り空気密度の気象変動理論成分で概ね説明可能です。
        case weatherDominated
        /// 気象補正後も正側（増量側）偏位が見られ、燃料供給系・吸気系の確認目安に該当します。
        case leanSideDeviation
        /// 気象補正後も負側（減量側）偏位が見られ、燃料圧力・吸気量計測の確認目安に該当します。
        case richSideDeviation
    }

    /// 湿り空気密度 ρ による LTFT 補正および気象要因切り分け解析結果です。
    nonisolated public struct LTFTAirDensityAnalysis: Equatable, Sendable {
        /// 実測 LTFT 平均値（%）です。未取得時は `nil`。
        public let rawLTFTPercent: Double?
        /// Bank 1 実測 LTFT 平均値（`01/07`、%）です。未取得時は `nil`。
        public let bank1LTFTPercent: Double?
        /// Bank 2 実測 LTFT 平均値（`01/09`、%）です。未取得時は `nil`。
        public let bank2LTFTPercent: Double?
        /// 湿り空気密度の代表値（kg/m^3）です。気象欠損時は `nil`。
        public let airDensityKilogramsPerCubicMeter: Double?
        /// 標準空気密度 1.225 kg/m^3 に対する気象要因理論補正成分（%）です。
        public let weatherCorrectionPercent: Double?
        /// 気象要因理論補正成分を差し引いた補正後 LTFT 偏位（%）です。
        public let correctedLTFTDeviationPercent: Double?
        /// すべての LTFT サンプルに対して湿り空気密度補正が適用できたかを示します。
        public let isWeatherCorrected: Bool
        /// 気象補正が適用されたサンプル数です。
        public let weatherCorrectedSampleCount: Int
        /// 気象データ欠損により補正なしフォールバックとなったサンプル数です。
        public let uncorrectedSampleCount: Int
        /// 補正後 LTFT 偏位に基づく客観的傾向区分です。
        public let tendency: LTFTAttributionTendency
        /// 算出根拠記述モデルです。
        public let evidence: CalculationEvidenceDescriptor

        /// LTFT 湿り空気密度補正解析結果を生成します。
        ///
        /// 責務: 実測 LTFT・湿り空気密度補正成分・補正後偏位・傾向区分・算出根拠を保持します。
        public init(
            rawLTFTPercent: Double?,
            bank1LTFTPercent: Double?,
            bank2LTFTPercent: Double?,
            airDensityKilogramsPerCubicMeter: Double?,
            weatherCorrectionPercent: Double?,
            correctedLTFTDeviationPercent: Double?,
            isWeatherCorrected: Bool,
            weatherCorrectedSampleCount: Int,
            uncorrectedSampleCount: Int,
            tendency: LTFTAttributionTendency,
            evidence: CalculationEvidenceDescriptor
        ) {
            self.rawLTFTPercent = rawLTFTPercent
            self.bank1LTFTPercent = bank1LTFTPercent
            self.bank2LTFTPercent = bank2LTFTPercent
            self.airDensityKilogramsPerCubicMeter = airDensityKilogramsPerCubicMeter
            self.weatherCorrectionPercent = weatherCorrectionPercent
            self.correctedLTFTDeviationPercent = correctedLTFTDeviationPercent
            self.isWeatherCorrected = isWeatherCorrected
            self.weatherCorrectedSampleCount = max(0, weatherCorrectedSampleCount)
            self.uncorrectedSampleCount = max(0, uncorrectedSampleCount)
            self.tendency = tendency
            self.evidence = evidence
        }
    }

    /// 暖気後アイドリング定点観察結果です。
    nonisolated public struct WarmIdleObservation: Equatable, Sendable {
        /// 定常アイドル回転数の平均値（rpm）です。
        public let averageEngineSpeedRPM: Double?
        /// 定常アイドル回転数の標本標準偏差（回転ブレ、rpm）です。
        public let engineSpeedStandardDeviationRPM: Double?
        /// 定常アイドル時の吸気マニホールド絶対圧平均（kPa）です。
        public let averageIntakeManifoldPressureKPa: Double?
        /// 定常アイドル時の LTFT 平均（%）です。
        public let averageLTFTPercent: Double?
        /// 定常アイドル時の STFT 平均（%）です。
        public let averageSTFTPercent: Double?
        /// 定常アイドル時の点火進角平均（°）です。
        public let averageTimingAdvanceDegrees: Double?
        /// 定常アイドル条件に一致したサンプル数です。
        public let sampleCount: Int
        /// 算出根拠記述モデルです。
        public let evidence: CalculationEvidenceDescriptor

        /// 暖気後アイドリング定点観察結果を生成します。
        ///
        /// 責務: 定常アイドル区間の回転ブレ・負圧・トリム・進角集計と算出根拠を保持します。
        public init(
            averageEngineSpeedRPM: Double?,
            engineSpeedStandardDeviationRPM: Double?,
            averageIntakeManifoldPressureKPa: Double?,
            averageLTFTPercent: Double?,
            averageSTFTPercent: Double?,
            averageTimingAdvanceDegrees: Double?,
            sampleCount: Int,
            evidence: CalculationEvidenceDescriptor
        ) {
            self.averageEngineSpeedRPM = averageEngineSpeedRPM
            self.engineSpeedStandardDeviationRPM = engineSpeedStandardDeviationRPM
            self.averageIntakeManifoldPressureKPa = averageIntakeManifoldPressureKPa
            self.averageLTFTPercent = averageLTFTPercent
            self.averageSTFTPercent = averageSTFTPercent
            self.averageTimingAdvanceDegrees = averageTimingAdvanceDegrees
            self.sampleCount = max(0, sampleCount)
            self.evidence = evidence
        }
    }

    /// 減速時の吸気負圧観察結果です。
    nonisolated public struct DecelerationVacuumObservation: Equatable, Sendable {
        /// 減速時 MAP 最小値（最大負圧側、kPa）です。
        public let minimumIntakeManifoldPressureKPa: Double?
        /// 減速時 MAP 平均値（kPa）です。
        public let averageIntakeManifoldPressureKPa: Double?
        /// 減速条件に一致した有効サンプル数です。
        public let sampleCount: Int
        /// 算出根拠記述モデルです。
        public let evidence: CalculationEvidenceDescriptor

        /// 減速負圧観察結果を生成します。
        ///
        /// 責務: 減速区間の吸気負圧統計と算出根拠を保持します。
        public init(
            minimumIntakeManifoldPressureKPa: Double?,
            averageIntakeManifoldPressureKPa: Double?,
            sampleCount: Int,
            evidence: CalculationEvidenceDescriptor
        ) {
            self.minimumIntakeManifoldPressureKPa = minimumIntakeManifoldPressureKPa
            self.averageIntakeManifoldPressureKPa = averageIntakeManifoldPressureKPa
            self.sampleCount = max(0, sampleCount)
            self.evidence = evidence
        }
    }

    /// 高負荷時の点火時期マージン観察結果です。
    nonisolated public struct IgnitionTimingMarginObservation: Equatable, Sendable {
        /// 高負荷時点火進角の平均値（°）です。
        public let averageTimingAdvanceDegrees: Double?
        /// 高負荷時点火進角の最小値（最遅角側、°）です。
        public let minimumTimingAdvanceDegrees: Double?
        /// 高負荷時点火進角の最大値（°）です。
        public let maximumTimingAdvanceDegrees: Double?
        /// 高負荷条件に一致した有効サンプル数です。
        public let sampleCount: Int
        /// 算出根拠記述モデルです。
        public let evidence: CalculationEvidenceDescriptor

        /// 点火時期マージン観察結果を生成します。
        ///
        /// 責務: 高負荷区間の進角平均・最小・最大と算出根拠を保持します。
        public init(
            averageTimingAdvanceDegrees: Double?,
            minimumTimingAdvanceDegrees: Double?,
            maximumTimingAdvanceDegrees: Double?,
            sampleCount: Int,
            evidence: CalculationEvidenceDescriptor
        ) {
            self.averageTimingAdvanceDegrees = averageTimingAdvanceDegrees
            self.minimumTimingAdvanceDegrees = minimumTimingAdvanceDegrees
            self.maximumTimingAdvanceDegrees = maximumTimingAdvanceDegrees
            self.sampleCount = max(0, sampleCount)
            self.evidence = evidence
        }
    }

    /// 上流・下流 O2 センサー揺らぎ比の観察結果です。
    nonisolated public struct OxygenSensorFluctuationObservation: Equatable, Sendable {
        /// 計測に使用した O2 信号種別（電圧または等価比）です。
        nonisolated public enum SignalKind: String, Codable, Equatable, Sendable {
            /// 狭域 O2 センサー電圧（V）です。
            case voltage
            /// 広域 O2 センサー等価比（ratio）です。
            case equivalenceRatio
        }

        /// 使用した信号種別です。
        public let signalKind: SignalKind
        /// 上流センサー標準偏差です。
        public let upstreamStandardDeviation: Double
        /// 下流センサー標準偏差です。
        public let downstreamStandardDeviation: Double
        /// 下流標準偏差 ÷ 上流標準偏差の揺らぎ比です。
        public let fluctuationRatio: Double
        /// 上流センサー有効サンプル数です。
        public let upstreamSampleCount: Int
        /// 下流センサー有効サンプル数です。
        public let downstreamSampleCount: Int
        /// 算出根拠記述モデルです。
        public let evidence: CalculationEvidenceDescriptor

        /// O2 センサー揺らぎ比観察結果を生成します。
        ///
        /// 責務: 上流・下流センサーの標準偏差と揺らぎ比、算出根拠を保持します。
        public init(
            signalKind: SignalKind,
            upstreamStandardDeviation: Double,
            downstreamStandardDeviation: Double,
            fluctuationRatio: Double,
            upstreamSampleCount: Int,
            downstreamSampleCount: Int,
            evidence: CalculationEvidenceDescriptor
        ) {
            self.signalKind = signalKind
            self.upstreamStandardDeviation = upstreamStandardDeviation
            self.downstreamStandardDeviation = downstreamStandardDeviation
            self.fluctuationRatio = fluctuationRatio
            self.upstreamSampleCount = max(0, upstreamSampleCount)
            self.downstreamSampleCount = max(0, downstreamSampleCount)
            self.evidence = evidence
        }
    }

    /// 解析対象となったセッション数です。
    public let analyzedSessionCount: Int
    /// 湿り空気密度補正 LTFT 解析結果です。
    public let ltftAirDensity: LTFTAirDensityAnalysis
    /// 暖気後アイドリング定点観察結果です。
    public let warmIdle: WarmIdleObservation
    /// 減速負圧観察結果です。
    public let decelerationVacuum: DecelerationVacuumObservation
    /// 高負荷点火時期マージン観察結果です。
    public let ignitionMargin: IgnitionTimingMarginObservation
    /// 上流/下流 O2 センサー揺らぎ比観察結果です。上下流いずれか未取得時は `nil` です。
    public let oxygenSensorFluctuation: OxygenSensorFluctuationObservation?

    /// エンジン燃焼解析結果を生成します。
    ///
    /// 責務: 燃焼・吸気・点火・O2 系統の横断観察結果一式を保持します。
    public init(
        analyzedSessionCount: Int,
        ltftAirDensity: LTFTAirDensityAnalysis,
        warmIdle: WarmIdleObservation,
        decelerationVacuum: DecelerationVacuumObservation,
        ignitionMargin: IgnitionTimingMarginObservation,
        oxygenSensorFluctuation: OxygenSensorFluctuationObservation?
    ) {
        self.analyzedSessionCount = max(0, analyzedSessionCount)
        self.ltftAirDensity = ltftAirDensity
        self.warmIdle = warmIdle
        self.decelerationVacuum = decelerationVacuum
        self.ignitionMargin = ignitionMargin
        self.oxygenSensorFluctuation = oxygenSensorFluctuation
    }
}
