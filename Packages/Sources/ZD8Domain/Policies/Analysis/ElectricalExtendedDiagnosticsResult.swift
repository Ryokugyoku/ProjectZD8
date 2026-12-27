import Foundation

/// 電装・ヘルス系統（#17）の Tier 1 拡張診断ポリシーが算出する統合解析結果です。
nonisolated public struct ElectricalExtendedDiagnosticsResult: Equatable, Sendable {
    /// スカラー電装拡張指標の客観統計および算出根拠です。
    nonisolated public struct MetricSummary: Equatable, Identifiable, Sendable {
        /// 一意識別子です（共通指標キーの `rawValue`）。
        public var id: String { canonicalMetricKey.rawValue }
        /// 対応する共通指標キーです。
        public let canonicalMetricKey: CanonicalMetricKey
        /// 数値の単位です。
        public let unit: String
        /// 有効サンプルのロバスト統計値（最小・中央値・p95・最大・IQR・MAD・最新値・有効件数・除外件数）です。
        public let statistics: TelemetryMetricStatistics
        /// 有効間隔（`dt > 0`）の実測中央値（秒）です。算出不能時は `nil` です。
        public let medianGapSeconds: TimeInterval?
        /// 実測中央サンプリング間隔に基づく補間限界注記です。
        public let samplingNote: String?
        /// 算出に使用した OBD-II PID 参照一覧です。
        public let usedPIDs: [CalculationEvidenceDescriptor.PIDReference]
        /// 透明性インスペクター向けの算出根拠記述モデルです。
        public let evidence: CalculationEvidenceDescriptor

        /// スカラー電装拡張指標サマリーを生成します。
        ///
        /// 責務: 共通指標キー・単位・ロバスト統計・ギャップ注記・算出根拠を不変値として保持します。
        public init(
            canonicalMetricKey: CanonicalMetricKey, unit: String, statistics: TelemetryMetricStatistics,
            medianGapSeconds: TimeInterval?, samplingNote: String?,
            usedPIDs: [CalculationEvidenceDescriptor.PIDReference], evidence: CalculationEvidenceDescriptor
        ) {
            self.canonicalMetricKey = canonicalMetricKey
            self.unit = unit
            self.statistics = statistics
            self.medianGapSeconds = medianGapSeconds
            self.samplingNote = samplingNote
            self.usedPIDs = usedPIDs
            self.evidence = evidence
        }
    }

    /// オドメータ（`22 10E5` / `01 A6` 等）の取得範囲推移および増分距離の観察結果です。
    nonisolated public struct OdometerObservation: Equatable, Sendable {
        /// 数値の単位（原則 `km`）です。
        public let unit: String
        /// 記録範囲内で最初に観測された有効オドメータ値（km）です。
        public let startKilometers: Double
        /// 記録範囲内で最後に観測された有効オドメータ値（km）です。
        public let endKilometers: Double
        /// 記録範囲内の増分距離（km）です。単調減少検知時または 2 件未満時は安全のため `nil` となります。
        public let deltaKilometers: Double?
        /// 記録範囲内の時系列上で値が単調非減少であったかを示します。逆転異常検知時は `false` です。
        public let isMonotonicNonDecreasing: Bool
        /// 統計・推移算出に使用した有効サンプル件数です。
        public let sampleCount: Int
        /// 実測有効間隔（`dt > 0`）の中央値（秒）です。算出不能時は `nil` です。
        public let medianGapSeconds: TimeInterval?
        /// `.slowThermalOrState` プロファイルで解決した適応途絶上限（秒）です。
        public let maxGapSeconds: TimeInterval
        /// 実測中央サンプリング間隔に基づく補間限界注記です。
        public let samplingNote: String?
        /// 記録範囲の開始時刻です。
        public let firstObservedAt: Date
        /// 記録範囲の終了時刻です。
        public let lastObservedAt: Date
        /// 算出に使用した OBD-II PID 参照一覧です。
        public let usedPIDs: [CalculationEvidenceDescriptor.PIDReference]
        /// 透明性インスペクター向けの算出根拠記述モデルです。
        public let evidence: CalculationEvidenceDescriptor

        /// オドメータ観察結果を生成します。
        ///
        /// 責務: オドメータの始終値・安全な増分距離・単調性フラグ・適応ギャップ評価・算出根拠を保持します。
        public init(
            unit: String, startKilometers: Double, endKilometers: Double, deltaKilometers: Double?,
            isMonotonicNonDecreasing: Bool, sampleCount: Int, medianGapSeconds: TimeInterval?,
            maxGapSeconds: TimeInterval, samplingNote: String?, firstObservedAt: Date, lastObservedAt: Date,
            usedPIDs: [CalculationEvidenceDescriptor.PIDReference], evidence: CalculationEvidenceDescriptor
        ) {
            self.unit = unit
            self.startKilometers = startKilometers
            self.endKilometers = endKilometers
            self.deltaKilometers = deltaKilometers
            self.isMonotonicNonDecreasing = isMonotonicNonDecreasing
            self.sampleCount = max(0, sampleCount)
            self.medianGapSeconds = medianGapSeconds
            self.maxGapSeconds = maxGapSeconds
            self.samplingNote = samplingNote
            self.firstObservedAt = firstObservedAt
            self.lastObservedAt = lastObservedAt
            self.usedPIDs = usedPIDs
            self.evidence = evidence
        }
    }

    /// バッテリー充放電電流（`battery_current`）の観察結果です。未観測時は `nil` です。
    public let batteryCurrent: MetricSummary?
    /// バッテリー温度（`battery_temperature`）の観察結果です。未観測時は `nil` です。
    public let batteryTemperature: MetricSummary?
    /// バッテリー充電率 SOC（`battery_soc`）の観察結果です。未観測時は `nil` です。
    public let batterySOC: MetricSummary?
    /// オルタネーター制御デューティ（`alternator_duty`）の観察結果です。未観測時は `nil` です。
    public let alternatorDuty: MetricSummary?
    /// オドメータ（`odometer`）の取得範囲推移と増分距離の観察結果です。未観測時は `nil` です。
    public let odometer: OdometerObservation?
    /// 未検証・端末独自定義（`.localCustom`）・廃止済み定義（`isDeprecated`）のため除外した対象キーサンプル件数です。
    public let excludedUnverifiedOrLocalCustomCount: Int
    /// 未デコード（`isDecodable == false` / `value == nil`）・非有限値・定義値域外のため除外した対象キーサンプル件数です。
    public let excludedOutOfRangeOrNonFiniteCount: Int

    /// いずれか 1 件以上の拡張指標が観測されたかを返します。
    public var hasAnyObservation: Bool { observedMetricCount > 0 }

    /// 有効観測が得られた拡張指標数（`0...5`）を返します。
    public var observedMetricCount: Int {
        [batteryCurrent != nil, batteryTemperature != nil, batterySOC != nil,
         alternatorDuty != nil, odometer != nil].filter { $0 }.count
    }

    /// 電装・ヘルス拡張診断結果を生成します。
    ///
    /// 責務: 5 種の Tier 1 拡張指標の観察結果と除外境界件数を不変値として保持します。
    public init(
        batteryCurrent: MetricSummary?, batteryTemperature: MetricSummary?,
        batterySOC: MetricSummary?, alternatorDuty: MetricSummary?, odometer: OdometerObservation?,
        excludedUnverifiedOrLocalCustomCount: Int, excludedOutOfRangeOrNonFiniteCount: Int
    ) {
        self.batteryCurrent = batteryCurrent
        self.batteryTemperature = batteryTemperature
        self.batterySOC = batterySOC
        self.alternatorDuty = alternatorDuty
        self.odometer = odometer
        self.excludedUnverifiedOrLocalCustomCount = max(0, excludedUnverifiedOrLocalCustomCount)
        self.excludedOutOfRangeOrNonFiniteCount = max(0, excludedOutOfRangeOrNonFiniteCount)
    }
}
