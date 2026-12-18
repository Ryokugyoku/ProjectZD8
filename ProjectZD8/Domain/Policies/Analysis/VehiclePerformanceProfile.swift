import Foundation

/// 個人識別情報や自由記述メモを遮断し、5系統蓄積統計・傾向比較・環境集計・整備参考を統合した車両総括プロファイルです。
nonisolated struct VehiclePerformanceProfile: Equatable, Sendable {
    /// 複数セッションを横断して蓄積した単一PID指標の代表統計です。
    nonisolated struct AccumulatedMetricSummary: Equatable, Identifiable, Sendable {
        /// PID要求識別子です。
        let request: OBDPIDRequest
        /// 所属する観察系統です。
        let system: TelemetryObservationSystem
        /// 表示名のローカライズキーです。
        let nameKey: String
        /// 数値の単位です。
        let unit: String
        /// 主要指標（上位3件）に選出されたかを示します。
        let isPrimary: Bool
        /// 有効値が得られたセッション数です。
        let observedSessionCount: Int
        /// 全有効セッションの合計サンプル数です。
        let totalSampleCount: Int
        /// 各セッション中央値群の統合中央値です。
        let accumulatedMedian: Double
        /// 各セッションp95群の最大または95分位参考値です。
        let accumulatedP95: Double
        /// 全セッションを通じた最小値です。
        let minimumValue: Double
        /// 全セッションを通じた最大値です。
        let maximumValue: Double
        /// 最新有効セッションの中央値です。
        let latestSessionMedian: Double?
        /// 過去傾向比較結果です（存在する場合）。
        let trendComparison: VehicleTelemetryTrendComparison.MetricComparison?

        /// `Identifiable` が使用するPID識別子です。
        var id: OBDPIDRequest { request }
    }

    /// 1系統分の蓄積プロファイルです。
    nonisolated struct SystemProfile: Equatable, Identifiable, Sendable {
        /// 対象の観察系統です。
        let system: TelemetryObservationSystem
        /// 主要指標（最大3件）の蓄積サマリーです。
        let primaryMetrics: [AccumulatedMetricSummary]
        /// 折りたたみ展開対象のその他指標の蓄積サマリーです。
        let secondaryMetrics: [AccumulatedMetricSummary]
        /// 全有効セッション統合の系統カバレッジです。
        let coverage: SystemTelemetryCoverage
        /// 系統の過去傾向比較結果です。
        let trendComparison: VehicleTelemetryTrendComparison.SystemComparison

        /// `Identifiable` が使用する系統識別子です。
        var id: TelemetryObservationSystem { system }

        /// 主要指標とその他指標を結合した全指標サマリー一覧です。
        var allMetrics: [AccumulatedMetricSummary] {
            primaryMetrics + secondaryMetrics
        }
    }

    /// 環境条件別サマリー行（1〜2行表示用）の安全な数値集計メタです。
    nonisolated struct EnvironmentAggregate: Equatable, Sendable {
        /// 環境スナップショットが利用可能だった有効セッション数です。
        let availableSnapshotSessionCount: Int
        /// 「ドライ・穏やか」に該当する有効セッション数です。
        let dryAndCalmSessionCount: Int
        /// 「雨天・強風含む」に該当する有効セッション数です。
        let rainOrStrongWindSessionCount: Int
        /// 有効外気温の平均値（°C）です。
        let averageTemperatureCelsius: Double?
        /// 観測された最大風速（m/s）です。
        let maxWindSpeedMetersPerSecond: Double?
        /// 降雨が観測されたセッション数です。
        let rainySessionCount: Int
    }

    /// 自由記述や実施者・店舗名を除外した安全な直近整備イベント要約です。
    nonisolated struct SafeMaintenanceSummary: Equatable, Sendable {
        /// 整備実施日時です。
        let performedAt: Date
        /// 整備時点の走行距離（km）です。
        let odometerKilometers: Double?
        /// 軽整備／重整備の区分です。
        let kind: MaintenanceKind
        /// 明細に含まれる構造化作業種別の一覧です（重複除去・順不同防止済み）。
        let workTypes: [MaintenanceWorkType]
        /// 外装損傷の記録かを示します。
        let isDamageReport: Bool
        /// 基準日時からの経過日数です。
        let daysSincePerformed: Int
    }

    /// データの扱い・除外状況・制約を透明に伝える構造化注記です。
    nonisolated enum ReferenceNote: Equatable, Sendable {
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
    let vehicleID: VehicleID
    /// 車両の動力構成です（一般分類にのみ使用）。
    let powertrain: VehiclePowertrainKind
    /// 車両のエネルギー源一覧です（一般分類にのみ使用）。
    let energySources: [VehicleEnergySource]
    /// モデル年です（任意）。
    let modelYear: Int?
    /// 適用された走行環境フィルタです。
    let appliedFilter: EnvironmentConditionFilter
    /// フィルタ通過後に観察・分析対象となった有効セッション数です。
    let analyzedSessionCount: Int
    /// 入力された対象車両の全セッション総数です。
    let totalSessionCount: Int
    /// 未終了により除外されたセッション数です。
    let excludedIncompleteSessionCount: Int
    /// ローカルRaw未保持（`.removed` / `.empty`）により除外されたセッション数です。
    let excludedRemovedRawSessionCount: Int
    /// 有効数値サンプル0件により除外されたセッション数です。
    let excludedNoValidSampleSessionCount: Int
    /// 中断終了だが有効サンプルありとして含めたセッション数です。
    let interruptedIncludedSessionCount: Int
    /// 5系統すべての統合プロファイル一覧です。
    let systemProfiles: [SystemProfile]
    /// 全有効セッション統合のPIDカバレッジです。
    let overallCoverage: TelemetryObservationCoverage
    /// 過去セッションとの傾向比較結果です。
    let trendComparison: VehicleTelemetryTrendComparison
    /// 環境条件フィルタ1〜2行表示用の集計メタです。
    let environmentAggregate: EnvironmentAggregate
    /// 自由記述を含まない直近整備イベント参考一覧（最大3件）です。
    let recentMaintenanceEvents: [SafeMaintenanceSummary]
    /// 透明性のために画面・サマリーへ表示する注記一覧です。
    let referenceNotes: [ReferenceNote]
}
