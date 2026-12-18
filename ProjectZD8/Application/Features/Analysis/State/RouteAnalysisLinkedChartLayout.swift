import Foundation

/// 上下 2 段連動ルートチャートの共通 X 軸時刻範囲と描画準備状態を算出する純粋型です。
///
/// iOS と macOS のルートチャートが同一の時間ドメインでカーソル位置を垂直一致させるために使用します。
nonisolated struct RouteAnalysisLinkedChartLayout: Equatable, Sendable {
    /// 指標チャートと標高チャートで共有する X 軸の時間範囲です。両系列とも空の場合は `nil` です。
    let xDomain: ClosedRange<Date>?
    /// 上段の選択指標チャートに描画可能な点がある場合に `true` です。
    let hasMetricChart: Bool
    /// 下段の標高チャートに描画可能な点がある場合に `true` です。
    let hasElevationChart: Bool

    /// 上下いずれかのチャートに描画可能な点がある場合に `true` です。
    var hasAnyChart: Bool { hasMetricChart || hasElevationChart }

    /// 指標系列と標高系列から共通 X 軸レイアウトを生成します。
    ///
    /// 責務: 両系列の観測時刻を統合して共通の X 軸ドメインを算出し、1 点のみ時は前後へ余白を付与します。
    /// - Parameters:
    ///   - metricChart: 上段に描画する指標チャート系列。
    ///   - elevationChart: 下段に描画する標高チャート系列。
    ///   - minimumSpan: 最小時刻と最大時刻が一致する場合に確保する最小幅（秒）。
    init(
        metricChart: RouteAnalysisChartSeries?,
        elevationChart: RouteAnalysisChartSeries?,
        minimumSpan: TimeInterval = 2
    ) {
        let metricPoints = metricChart?.points ?? []
        let elevationPoints = elevationChart?.points ?? []
        self.hasMetricChart = !metricPoints.isEmpty
        self.hasElevationChart = !elevationPoints.isEmpty
        self.xDomain = Self.combinedDomain(
            metricPoints: metricPoints,
            elevationPoints: elevationPoints,
            minimumSpan: minimumSpan
        )
    }

    /// 2 つのチャート点列を包含する X 軸の時間範囲を返します。
    ///
    /// 責務: 全点の最小・最大時刻を求め、単一点や同時刻点のみの場合は前後等間隔の余白を与えます。
    /// - Parameters:
    ///   - metricPoints: 指標チャートの点列。
    ///   - elevationPoints: 標高チャートの点列。
    ///   - minimumSpan: 同一点時に確保する最小幅（秒）。
    /// - Returns: 結合された時間範囲。点が存在しない場合は `nil`。
    private static func combinedDomain(
        metricPoints: [RouteAnalysisChartPoint],
        elevationPoints: [RouteAnalysisChartPoint],
        minimumSpan: TimeInterval
    ) -> ClosedRange<Date>? {
        let dates = metricPoints.map(\.date) + elevationPoints.map(\.date)
        guard let minDate = dates.min(), let maxDate = dates.max() else {
            return nil
        }
        if minDate == maxDate {
            let halfSpan = max(minimumSpan, 1) / 2
            return minDate.addingTimeInterval(-halfSpan)...maxDate.addingTimeInterval(halfSpan)
        }
        return minDate...maxDate
    }
}
