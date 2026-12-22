import Foundation
import ZD8Domain

/// 解析ワークスペース全体へ共通適用するフィルタ・補正条件です。
nonisolated struct AnalysisWorkspaceFilter: Equatable, Sendable {
    /// 初期状態のフィルタ条件（全期間・全天候・気象補正有効）です。
    static let `default` = AnalysisWorkspaceFilter(
        period: .all,
        weather: .all,
        isWeatherCorrectionEnabled: true
    )

    /// 集計期間フィルタです。
    var period: AnalysisPeriodFilter
    /// WeatherKit 共通天候フィルタです。
    var weather: AnalysisWeatherFilter
    /// 湿り空気密度による LTFT 気象補正の有効状態です。
    var isWeatherCorrectionEnabled: Bool

    /// フィルタ条件を生成します。
    ///
    /// 責務: 期間・天候・気象補正トグルを不変比較可能な設定組として保持します。
    init(
        period: AnalysisPeriodFilter = .all,
        weather: AnalysisWeatherFilter = .all,
        isWeatherCorrectionEnabled: Bool = true
    ) {
        self.period = period
        self.weather = weather
        self.isWeatherCorrectionEnabled = isWeatherCorrectionEnabled
    }
}
