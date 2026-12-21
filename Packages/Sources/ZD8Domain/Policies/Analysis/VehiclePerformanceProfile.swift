import Foundation

/// 個人識別情報や自由記述メモを遮断し、5系統蓄積統計・傾向比較・環境集計・整備参考を統合した車両総括プロファイルです。
nonisolated public struct VehiclePerformanceProfile: Equatable, Sendable {
    /// 複数セッションを横断して蓄積した単一PID指標の代表統計です。
    nonisolated public struct AccumulatedMetricSummary: Equatable, Identifiable, Sendable {
        /// PID要求識別子です。
        public let request: OBDPIDRequest
        /// 所属する観察系統です。
        public let system: TelemetryObservationSystem
        /// 表示名のローカライズキーです。
        public let nameKey: String
        /// 数値の単位です。
        public let unit: String
        /// 主要指標（上位3件）に選出されたかを示します。
        public let isPrimary: Bool
        /// 有効値が得られたセッション数です。
        public let observedSessionCount: Int
        /// 全有効セッションの合計サンプル数です。
        public let totalSampleCount: Int
        /// 各セッション中央値群の統合中央値です。
        public let accumulatedMedian: Double
        /// 各セッションp95群の最大または95分位参考値です。
        public let accumulatedP95: Double
        /// 全セッションを通じた最小値です。
        public let minimumValue: Double
        /// 全セッションを通じた最大値です。
        public let maximumValue: Double
        /// 最新有効セッションの中央値です。
        public let latestSessionMedian: Double?
        /// 過去傾向比較結果です（存在する場合）。
        public let trendComparison: VehicleTelemetryTrendComparison.MetricComparison?

        /// 各項目を指定して `AccumulatedMetricSummary` を生成します。
        ///
        /// 責務: 全保持項目を指定値で初期化します。
        public init(
            request: OBDPIDRequest,
            system: TelemetryObservationSystem,
            nameKey: String,
            unit: String,
            isPrimary: Bool,
            observedSessionCount: Int,
            totalSampleCount: Int,
            accumulatedMedian: Double,
            accumulatedP95: Double,
            minimumValue: Double,
            maximumValue: Double,
            latestSessionMedian: Double?,
            trendComparison: VehicleTelemetryTrendComparison.MetricComparison?
        ) {
            self.request = request
            self.system = system
            self.nameKey = nameKey
            self.unit = unit
            self.isPrimary = isPrimary
            self.observedSessionCount = observedSessionCount
            self.totalSampleCount = totalSampleCount
            self.accumulatedMedian = accumulatedMedian
            self.accumulatedP95 = accumulatedP95
            self.minimumValue = minimumValue
            self.maximumValue = maximumValue
            self.latestSessionMedian = latestSessionMedian
            self.trendComparison = trendComparison
        }

        /// `Identifiable` が使用するPID識別子です。
        public var id: OBDPIDRequest { request }
    }

    /// 1系統分の蓄積プロファイルです。
    nonisolated public struct SystemProfile: Equatable, Identifiable, Sendable {
        /// 対象の観察系統です。
        public let system: TelemetryObservationSystem
        /// 主要指標（最大3件）の蓄積サマリーです。
        public let primaryMetrics: [AccumulatedMetricSummary]
        /// 折りたたみ展開対象のその他指標の蓄積サマリーです。
        public let secondaryMetrics: [AccumulatedMetricSummary]
        /// 全有効セッション統合の系統カバレッジです。
        public let coverage: SystemTelemetryCoverage
        /// 系統の過去傾向比較結果です。
        public let trendComparison: VehicleTelemetryTrendComparison.SystemComparison

        /// 各項目を指定して `SystemProfile` を生成します。
        ///
        /// 責務: 全保持項目を指定値で初期化します。
        public init(
            system: TelemetryObservationSystem,
            primaryMetrics: [AccumulatedMetricSummary],
            secondaryMetrics: [AccumulatedMetricSummary],
            coverage: SystemTelemetryCoverage,
            trendComparison: VehicleTelemetryTrendComparison.SystemComparison
        ) {
            self.system = system
            self.primaryMetrics = primaryMetrics
            self.secondaryMetrics = secondaryMetrics
            self.coverage = coverage
            self.trendComparison = trendComparison
        }

        /// `Identifiable` が使用する系統識別子です。
        public var id: TelemetryObservationSystem { system }

        /// 主要指標とその他指標を結合した全指標サマリー一覧です。
        public var allMetrics: [AccumulatedMetricSummary] {
            primaryMetrics + secondaryMetrics
        }
    }

    /// 環境条件別サマリー行（1〜2行表示用）の安全な数値集計メタです。
    nonisolated public struct EnvironmentAggregate: Equatable, Sendable {
        /// 環境スナップショットが利用可能だった有効セッション数です。
        public let availableSnapshotSessionCount: Int
        /// 「ドライ・穏やか」に該当する有効セッション数です。
        public let dryAndCalmSessionCount: Int
        /// 「雨天・強風含む」に該当する有効セッション数です。
        public let rainOrStrongWindSessionCount: Int
        /// 有効外気温の平均値（°C）です。
        public let averageTemperatureCelsius: Double?
        /// 観測された最大風速（m/s）です。
        public let maxWindSpeedMetersPerSecond: Double?
        /// 降雨が観測されたセッション数です。
        public let rainySessionCount: Int

        /// 各項目を指定して `EnvironmentAggregate` を生成します。
        ///
        /// 責務: 全保持項目を指定値で初期化します。
        public init(
            availableSnapshotSessionCount: Int,
            dryAndCalmSessionCount: Int,
            rainOrStrongWindSessionCount: Int,
            averageTemperatureCelsius: Double?,
            maxWindSpeedMetersPerSecond: Double?,
            rainySessionCount: Int
        ) {
            self.availableSnapshotSessionCount = availableSnapshotSessionCount
            self.dryAndCalmSessionCount = dryAndCalmSessionCount
            self.rainOrStrongWindSessionCount = rainOrStrongWindSessionCount
            self.averageTemperatureCelsius = averageTemperatureCelsius
            self.maxWindSpeedMetersPerSecond = maxWindSpeedMetersPerSecond
            self.rainySessionCount = rainySessionCount
        }
    }

    /// 自由記述や実施者・店舗名を除外した安全な直近整備イベント要約です。
    nonisolated public struct SafeMaintenanceSummary: Equatable, Sendable {
        /// 整備実施日時です。
        public let performedAt: Date
        /// 整備時点の走行距離（km）です。
        public let odometerKilometers: Double?
        /// 軽整備／重整備の区分です。
        public let kind: MaintenanceKind
        /// 明細に含まれる構造化作業種別の一覧です（重複除去・順不同防止済み）。
        public let workTypes: [MaintenanceWorkType]
        /// 外装損傷の記録かを示します。
        public let isDamageReport: Bool
        /// 基準日時からの経過日数です。
        public let daysSincePerformed: Int

        /// 各項目を指定して `SafeMaintenanceSummary` を生成します。
        ///
        /// 責務: 全保持項目を指定値で初期化します。
        public init(
            performedAt: Date,
            odometerKilometers: Double?,
            kind: MaintenanceKind,
            workTypes: [MaintenanceWorkType],
            isDamageReport: Bool,
            daysSincePerformed: Int
        ) {
            self.performedAt = performedAt
            self.odometerKilometers = odometerKilometers
            self.kind = kind
            self.workTypes = workTypes
            self.isDamageReport = isDamageReport
            self.daysSincePerformed = daysSincePerformed
        }
    }

    /// データの扱い・除外状況・制約を透明に伝える構造化注記です。
    nonisolated public enum ReferenceNote: Equatable, Sendable {
        /// 未終了セッションが比較対象外となった件数です。
        case incompleteSessionsExcluded(Int)
        /// ローカルRaw未保持セッションが比較母数から除外された件数です。
        case removedRawSessionsExcluded(Int)
        /// 中断終了セッションを有効サンプルありとして観察に含めた件数です。
        case interruptedSessionsIncluded(Int)
        /// 過去参照セッション数が最小基準未満であることを示します。
        case insufficientReferenceSessions(current: Int, required: Int)
        /// 直近に重整備が記録されている参考注記です。
        case recentHeavyMaintenanceRecorded(daysAgo: Int)
    }

    /// 対象車両の内部IDです（外部・AI要約文字列へは出力しません）。
    public let vehicleID: VehicleID
    /// 車両の動力構成です（一般分類にのみ使用）。
    public let powertrain: VehiclePowertrainKind
    /// 車両のエネルギー源一覧です（一般分類にのみ使用）。
    public let energySources: [VehicleEnergySource]
    /// モデル年です（任意）。
    public let modelYear: Int?
    /// 適用された走行環境フィルタです。
    public let appliedFilter: EnvironmentConditionFilter
    /// フィルタ通過後に観察・分析対象となった有効セッション数です。
    public let analyzedSessionCount: Int
    /// 入力された対象車両の全セッション総数です。
    public let totalSessionCount: Int
    /// 未終了により除外されたセッション数です。
    public let excludedIncompleteSessionCount: Int
    /// ローカルRaw未保持（`.removed` / `.empty`）により除外されたセッション数です。
    public let excludedRemovedRawSessionCount: Int
    /// 有効数値サンプル0件により除外されたセッション数です。
    public let excludedNoValidSampleSessionCount: Int
    /// 中断終了だが有効サンプルありとして含めたセッション数です。
    public let interruptedIncludedSessionCount: Int
    /// 5系統すべての統合プロファイル一覧です。
    public let systemProfiles: [SystemProfile]
    /// 全有効セッション統合のPIDカバレッジです。
    public let overallCoverage: TelemetryObservationCoverage
    /// 過去セッションとの傾向比較結果です。
    public let trendComparison: VehicleTelemetryTrendComparison
    /// 環境条件フィルタ1〜2行表示用の集計メタです。
    public let environmentAggregate: EnvironmentAggregate
    /// 自由記述を含まない直近整備イベント参考一覧（最大3件）です。
    public let recentMaintenanceEvents: [SafeMaintenanceSummary]
    /// 透明性のために画面・サマリーへ表示する注記一覧です。
    public let referenceNotes: [ReferenceNote]

    /// 各項目を指定して `VehiclePerformanceProfile` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        vehicleID: VehicleID,
        powertrain: VehiclePowertrainKind,
        energySources: [VehicleEnergySource],
        modelYear: Int?,
        appliedFilter: EnvironmentConditionFilter,
        analyzedSessionCount: Int,
        totalSessionCount: Int,
        excludedIncompleteSessionCount: Int,
        excludedRemovedRawSessionCount: Int,
        excludedNoValidSampleSessionCount: Int,
        interruptedIncludedSessionCount: Int,
        systemProfiles: [SystemProfile],
        overallCoverage: TelemetryObservationCoverage,
        trendComparison: VehicleTelemetryTrendComparison,
        environmentAggregate: EnvironmentAggregate,
        recentMaintenanceEvents: [SafeMaintenanceSummary],
        referenceNotes: [ReferenceNote]
    ) {
        self.vehicleID = vehicleID
        self.powertrain = powertrain
        self.energySources = energySources
        self.modelYear = modelYear
        self.appliedFilter = appliedFilter
        self.analyzedSessionCount = analyzedSessionCount
        self.totalSessionCount = totalSessionCount
        self.excludedIncompleteSessionCount = excludedIncompleteSessionCount
        self.excludedRemovedRawSessionCount = excludedRemovedRawSessionCount
        self.excludedNoValidSampleSessionCount = excludedNoValidSampleSessionCount
        self.interruptedIncludedSessionCount = interruptedIncludedSessionCount
        self.systemProfiles = systemProfiles
        self.overallCoverage = overallCoverage
        self.trendComparison = trendComparison
        self.environmentAggregate = environmentAggregate
        self.recentMaintenanceEvents = recentMaintenanceEvents
        self.referenceNotes = referenceNotes
    }
}
