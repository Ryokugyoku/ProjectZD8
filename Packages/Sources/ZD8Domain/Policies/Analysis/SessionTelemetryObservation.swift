import Foundation

/// 単一セッションに対する決定論的なテレメトリ観察結果です。
nonisolated public struct SessionTelemetryObservation: Codable, Equatable, Sendable {
    /// 単一PID指標の観察統計とピーク発生時刻です。
    nonisolated public struct MetricObservation: Codable, Equatable, Identifiable, Sendable {
        /// PID要求識別子です。
        public let request: OBDPIDRequest
        /// 割り当てられた観察系統です。
        public let system: TelemetryObservationSystem
        /// 表示名のローカライズキーです。
        public let nameKey: String
        /// 数値の単位です。
        public let unit: String
        /// 車種専用PIDの場合の型式コードです。
        public let vehicleModelCode: String?
        /// 系統内で主要指標（上位3件）に選出されたかを示します。
        public let isPrimary: Bool
        /// ロバスト統計値です。
        public let statistics: TelemetryMetricStatistics
        /// 最大値に到達した実時刻です。
        public let peakObservedAt: Date
        /// 最小値に到達した実時刻です。
        public let minimumObservedAt: Date

        /// 各項目を指定して `MetricObservation` を生成します。
        ///
        /// 責務: 全保持項目を指定値で初期化します。
        public init(
            request: OBDPIDRequest,
            system: TelemetryObservationSystem,
            nameKey: String,
            unit: String,
            vehicleModelCode: String?,
            isPrimary: Bool,
            statistics: TelemetryMetricStatistics,
            peakObservedAt: Date,
            minimumObservedAt: Date
        ) {
            self.request = request
            self.system = system
            self.nameKey = nameKey
            self.unit = unit
            self.vehicleModelCode = vehicleModelCode
            self.isPrimary = isPrimary
            self.statistics = statistics
            self.peakObservedAt = peakObservedAt
            self.minimumObservedAt = minimumObservedAt
        }

        /// `Identifiable` が使用するPID識別子です。
        public var id: OBDPIDRequest { request }
    }

    /// 1系統分にまとめた単一セッションの観察結果です。
    nonisolated public struct SystemObservation: Codable, Equatable, Identifiable, Sendable {
        /// 対象の観察系統です。
        public let system: TelemetryObservationSystem
        /// 主要指標（最大3件）の観察一覧です。
        public let primaryMetrics: [MetricObservation]
        /// 折りたたみ展開対象となるその他指標の観察一覧です。
        public let secondaryMetrics: [MetricObservation]
        /// 系統別の取得カバレッジです。
        public let coverage: SystemTelemetryCoverage

        /// 各項目を指定して `SystemObservation` を生成します。
        ///
        /// 責務: 全保持項目を指定値で初期化します。
        public init(
            system: TelemetryObservationSystem,
            primaryMetrics: [MetricObservation],
            secondaryMetrics: [MetricObservation],
            coverage: SystemTelemetryCoverage
        ) {
            self.system = system
            self.primaryMetrics = primaryMetrics
            self.secondaryMetrics = secondaryMetrics
            self.coverage = coverage
        }

        /// `Identifiable` が使用する系統識別子です。
        public var id: TelemetryObservationSystem { system }

        /// 主要指標とその他指標を結合した全取得指標一覧です。
        public var allMetrics: [MetricObservation] {
            primaryMetrics + secondaryMetrics
        }
    }

    /// 対象の接続セッションIDです（任意）。
    public let sessionID: ConnectionSessionID?
    /// セッション開始日時です。
    public let startedAt: Date
    /// セッション終了日時です（未終了時は `nil`）。
    public let endedAt: Date?
    /// 記録されたセッション継続時間（秒）です。
    public let durationSeconds: TimeInterval
    /// セッションの走行距離（km）です（算出不可時は `nil`）。
    public let distanceKilometers: Double?
    /// 通信・処理都合で中断終了したセッションかを示します。
    public let isInterrupted: Bool
    /// 決定論的に判定した走行タイプです。
    public let drivingType: SessionDrivingType
    /// 5系統すべての観察結果一覧です（取得0件の系統も省略しません）。
    public let systemObservations: [SystemObservation]
    /// 5系統および全体のPIDカバレッジです。
    public let coverage: TelemetryObservationCoverage
    /// 時刻ジャンプの根拠となる注目イベント一覧です。
    public let highlightEvents: [SessionTelemetryHighlightEvent]
    /// 生GPS座標を含まない安全な環境要約です。
    public let environmentSummary: SessionTelemetryEnvironmentSummary?
    /// 入力された全Rawサンプル行数です。
    public let totalInputRowCount: Int
    /// 有効な数値として集計に使用したサンプル件数です。
    public let validNumericSampleCount: Int
    /// 非有限値または定義範囲外として除外した件数です。
    public let excludedOutOfRangeCount: Int
    /// 未デコードまたは値欠測として除外した件数です。
    public let nonDecodableSampleCount: Int

    /// 各項目を指定して `SessionTelemetryObservation` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        sessionID: ConnectionSessionID?,
        startedAt: Date,
        endedAt: Date?,
        durationSeconds: TimeInterval,
        distanceKilometers: Double?,
        isInterrupted: Bool,
        drivingType: SessionDrivingType,
        systemObservations: [SystemObservation],
        coverage: TelemetryObservationCoverage,
        highlightEvents: [SessionTelemetryHighlightEvent],
        environmentSummary: SessionTelemetryEnvironmentSummary?,
        totalInputRowCount: Int,
        validNumericSampleCount: Int,
        excludedOutOfRangeCount: Int,
        nonDecodableSampleCount: Int
    ) {
        self.sessionID = sessionID
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.durationSeconds = durationSeconds
        self.distanceKilometers = distanceKilometers
        self.isInterrupted = isInterrupted
        self.drivingType = drivingType
        self.systemObservations = systemObservations
        self.coverage = coverage
        self.highlightEvents = highlightEvents
        self.environmentSummary = environmentSummary
        self.totalInputRowCount = totalInputRowCount
        self.validNumericSampleCount = validNumericSampleCount
        self.excludedOutOfRangeCount = excludedOutOfRangeCount
        self.nonDecodableSampleCount = nonDecodableSampleCount
    }

    /// 指定したPID要求の観察結果を検索します。
    ///
    /// 責務: 5系統全体から該当PIDの統計観察結果を1件取得します。
    /// - Parameter request: 検索するOBD PID要求。
    /// - Returns: 該当する指標観察結果。未取得の場合は `nil`。
    public func metricObservation(for request: OBDPIDRequest) -> MetricObservation? {
        for systemObservation in systemObservations {
            if let found = systemObservation.allMetrics.first(where: { $0.request == request }) {
                return found
            }
        }
        return nil
    }

    /// 指定した観察系統の結果を取得します。
    ///
    /// 責務: 対象系統に対応する観察コンテナを返します。
    /// - Parameter system: 検索する観察系統。
    /// - Returns: 系統の観察結果。存在しない場合は `nil`。
    public func systemObservation(for system: TelemetryObservationSystem) -> SystemObservation? {
        systemObservations.first { $0.system == system }
    }
}
