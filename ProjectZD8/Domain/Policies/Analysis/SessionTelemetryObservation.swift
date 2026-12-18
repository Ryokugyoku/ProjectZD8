import Foundation

/// 単一セッションに対する決定論的なテレメトリ観察結果です。
nonisolated struct SessionTelemetryObservation: Equatable, Sendable {
    /// 単一PID指標の観察統計とピーク発生時刻です。
    nonisolated struct MetricObservation: Equatable, Identifiable, Sendable {
        /// PID要求識別子です。
        let request: OBDPIDRequest
        /// 割り当てられた観察系統です。
        let system: TelemetryObservationSystem
        /// 表示名のローカライズキーです。
        let nameKey: String
        /// 数値の単位です。
        let unit: String
        /// 車種専用PIDの場合の型式コードです。
        let vehicleModelCode: String?
        /// 系統内で主要指標（上位3件）に選出されたかを示します。
        let isPrimary: Bool
        /// ロバスト統計値です。
        let statistics: TelemetryMetricStatistics
        /// 最大値に到達した実時刻です。
        let peakObservedAt: Date
        /// 最小値に到達した実時刻です。
        let minimumObservedAt: Date

        /// `Identifiable` が使用するPID識別子です。
        var id: OBDPIDRequest { request }
    }

    /// 1系統分にまとめた単一セッションの観察結果です。
    nonisolated struct SystemObservation: Equatable, Identifiable, Sendable {
        /// 対象の観察系統です。
        let system: TelemetryObservationSystem
        /// 主要指標（最大3件）の観察一覧です。
        let primaryMetrics: [MetricObservation]
        /// 折りたたみ展開対象となるその他指標の観察一覧です。
        let secondaryMetrics: [MetricObservation]
        /// 系統別の取得カバレッジです。
        let coverage: SystemTelemetryCoverage

        /// `Identifiable` が使用する系統識別子です。
        var id: TelemetryObservationSystem { system }

        /// 主要指標とその他指標を結合した全取得指標一覧です。
        var allMetrics: [MetricObservation] {
            primaryMetrics + secondaryMetrics
        }
    }

    /// 対象の接続セッションIDです（任意）。
    let sessionID: ConnectionSessionID?
    /// セッション開始日時です。
    let startedAt: Date
    /// セッション終了日時です（未終了時は `nil`）。
    let endedAt: Date?
    /// 記録されたセッション継続時間（秒）です。
    let durationSeconds: TimeInterval
    /// セッションの走行距離（km）です（算出不可時は `nil`）。
    let distanceKilometers: Double?
    /// 通信・処理都合で中断終了したセッションかを示します。
    let isInterrupted: Bool
    /// 決定論的に判定した走行タイプです。
    let drivingType: SessionDrivingType
    /// 5系統すべての観察結果一覧です（取得0件の系統も省略しません）。
    let systemObservations: [SystemObservation]
    /// 5系統および全体のPIDカバレッジです。
    let coverage: TelemetryObservationCoverage
    /// 時刻ジャンプの根拠となる注目イベント一覧です。
    let highlightEvents: [SessionTelemetryHighlightEvent]
    /// 生GPS座標を含まない安全な環境要約です。
    let environmentSummary: SessionTelemetryEnvironmentSummary?
    /// 入力された全Rawサンプル行数です。
    let totalInputRowCount: Int
    /// 有効な数値として集計に使用したサンプル件数です。
    let validNumericSampleCount: Int
    /// 非有限値または定義範囲外として除外した件数です。
    let excludedOutOfRangeCount: Int
    /// 未デコードまたは値欠測として除外した件数です。
    let nonDecodableSampleCount: Int

    /// 指定したPID要求の観察結果を検索します。
    ///
    /// 責務: 5系統全体から該当PIDの統計観察結果を1件取得します。
    /// - Parameter request: 検索するOBD PID要求。
    /// - Returns: 該当する指標観察結果。未取得の場合は `nil`。
    func metricObservation(for request: OBDPIDRequest) -> MetricObservation? {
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
    func systemObservation(for system: TelemetryObservationSystem) -> SystemObservation? {
        systemObservations.first { $0.system == system }
    }
}
