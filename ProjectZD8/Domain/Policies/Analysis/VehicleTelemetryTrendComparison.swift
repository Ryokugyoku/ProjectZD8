import Foundation

/// 同一車両における過去セッション参照群と最新対象セッションの傾向比較結果です。
nonisolated struct VehicleTelemetryTrendComparison: Equatable, Sendable {
    /// 比較を実行できたか、データ不足で保留されたかを示します。
    nonisolated enum Status: String, Codable, Equatable, Sendable {
        /// 最小参照件数以上が揃い、統計比較を実行した状態です。
        case compared
        /// 参照セッション数または有効指標不足により比較不能な状態です。
        case insufficientData
    }

    /// 乖離の継続性区分です。
    nonisolated enum Persistence: String, Codable, Equatable, Sendable {
        /// データ不足のため継続性を判定できない状態です。
        case insufficientData
        /// 単一セッションのみの変化または閾値未満の変化です。
        case singleSession
        /// 連続2セッション以上で同方向の乖離が観測された状態です。
        case persistent
    }

    /// 参照中央値に対する変化の方向です。
    nonisolated enum DeviationDirection: String, Codable, Equatable, Sendable {
        /// 参照中央値より高い方向へ乖離しています。
        case higher
        /// 参照中央値より低い方向へ乖離しています。
        case lower
        /// 顕著な偏りがないか、複数指標で方向が混在しています。
        case neutral
        /// 判定に必要なデータが不足しています。
        case insufficientData
    }

    /// 単一PID指標の過去比較結果です。
    nonisolated struct MetricComparison: Equatable, Identifiable, Sendable {
        /// 比較対象のPID要求識別子です。
        let request: OBDPIDRequest
        /// 所属する観察系統です。
        let system: TelemetryObservationSystem
        /// 表示名キーです。
        let nameKey: String
        /// 数値の単位です。
        let unit: String
        /// 参照群で有効値が得られたセッション件数です。
        let referenceSessionCount: Int
        /// 参照群の中央値代表値群から求めた参照中央値です。
        let referenceMedian: Double?
        /// 参照群の中央値代表値群から求めたIQRです。
        let referenceIQR: Double?
        /// 参照群の中央値代表値群から求めたMADです。
        let referenceMAD: Double?
        /// 評価対象セッションの中央値です。
        let targetMedian: Double?
        /// 尺度フロア適用済みのロバスト乖離度（符号付き）です。比較不能時は `nil` です。
        let robustDeviation: Double?
        /// 絶対乖離度です。比較不能時は `nil` です。
        var absoluteDeviation: Double? { robustDeviation.map(abs) }
        /// 乖離の継続性区分です。
        let persistence: Persistence
        /// 指標単位の比較状態です。
        let status: Status

        /// `Identifiable` が使用するPID識別子です。
        var id: OBDPIDRequest { request }
    }

    /// 系統単位の過去比較結果です。
    nonisolated struct SystemComparison: Equatable, Identifiable, Sendable {
        /// 対象の観察系統です。
        let system: TelemetryObservationSystem
        /// 系統の比較状態です。
        let status: Status
        /// 比較可能だった指標数です。
        let comparedMetricCount: Int
        /// 系統内で最も大きい絶対乖離度です。比較不能時は `nil` です。
        let maxAbsoluteDeviation: Double?
        /// 系統全体の主な乖離方向です。
        let dominantDirection: DeviationDirection
        /// 系統全体の継続性区分です。
        let persistence: Persistence
        /// 系統に属する各指標の比較結果です。
        let metricComparisons: [MetricComparison]

        /// `Identifiable` が使用する系統識別子です。
        var id: TelemetryObservationSystem { system }
    }

    /// 横断トレンドグラフへ描画するセッション時系列点です。
    nonisolated struct SessionPoint: Equatable, Identifiable, Sendable {
        /// セッション識別子です。
        let sessionID: ConnectionSessionID
        /// セッション開始時刻です。
        let startedAt: Date
        /// 中断終了セッションかを示します。
        let isInterrupted: Bool
        /// この時点の系統別最大絶対乖離度です（参照不足時点は含まれません）。
        let systemMaxDeviations: [TelemetryObservationSystem: Double]
        /// この時点の非隠蔽総合変化スコアです（参照不足時は `nil`）。
        let overallChangeScore: Double?

        /// `Identifiable` が使用するセッション識別子です。
        var id: ConnectionSessionID { sessionID }
    }

    /// 対象車両IDです。
    let vehicleID: VehicleID
    /// 適用された走行環境フィルタです。
    let appliedFilter: EnvironmentConditionFilter
    /// 全体の比較状態です。
    let status: Status
    /// 比較に必要な最小参照セッション数です。
    let minimumReferenceSessionCount: Int
    /// 入力されたセッション総数です。
    let totalInputSessionCount: Int
    /// 資格・環境フィルタを通過した比較母数セッション数です。
    let eligibleSessionCount: Int
    /// 参照側（過去）として使用したセッション数です。
    let referenceSessionCount: Int
    /// 未終了（`endedAt == nil`）により除外した件数です。
    let excludedIncompleteSessionCount: Int
    /// ローカルRaw未保持（`.removed` / `.empty`）により比較母数から除外した件数です。
    let excludedRemovedRawSessionCount: Int
    /// 有効数値サンプル0件により除外した件数です。
    let excludedNoValidSampleSessionCount: Int
    /// 環境フィルタ条件に一致せず除外した件数です。
    let excludedByEnvironmentFilterCount: Int
    /// 中断終了（`.interrupted`）だが有効サンプルありとして含めた件数です。
    let interruptedIncludedSessionCount: Int
    /// 最新評価対象となったセッションIDです。
    let targetSessionID: ConnectionSessionID?
    /// 最新評価対象となったセッションの開始時刻です。
    let targetSessionDate: Date?
    /// 単純算術平均を排した非隠蔽総合変化スコアです。データ不足時は `nil` です。
    let overallChangeScore: Double?
    /// 全体の継続性区分です。
    let persistence: Persistence
    /// カバレッジと参照件数から算出した信頼度（0.0〜1.0）です。変化スコアとは独立します。
    let dataConfidence: Double
    /// 5系統すべての比較結果一覧です。
    let systemComparisons: [SystemComparison]
    /// 時系列トレンド推移点一覧です。
    let sessionPoints: [SessionPoint]
}
