import Foundation
import ZD8Domain

/// 走行環境の地図レイヤーにおける路線区間の分類です。
///
/// 降水がある場合は降雨分類（強雨→弱雨）を優先し、降水がない場合は進行方位に対する風成分（強い向かい風→追い風→穏やか）で分類します。
nonisolated enum RouteAnalysisEnvironmentCategory: Hashable, CaseIterable, Sendable {
    /// 晴れ・曇り・穏やかな状態。
    case clearOrCalm
    /// 弱雨（0 < 降水強度 < 3.0 mm/h）。
    case lightRain
    /// 強雨（降水強度 >= 3.0 mm/h）。
    case heavyRain
    /// 強い向かい風（向かい風成分 >= 5.0 m/s）。
    case strongHeadwind
    /// 追い風（向かい風成分 <= -3.0 m/s）。
    case tailwind

    /// 強雨と判定する降水強度の下限（mm/h）です。
    static let heavyRainThresholdMillimetersPerHour = 3.0
    /// 強い向かい風と判定する向かい風成分の下限（m/s）です。
    static let strongHeadwindThresholdMetersPerSecond = 5.0
    /// 追い風と判定する向かい風成分の上限（m/s、負値が追い風）です。
    static let tailwindThresholdMetersPerSecond = -3.0

    /// 凡例表示に使うローカライズキーです。
    var legendTextKey: String {
        switch self {
        case .clearOrCalm: "analysis.route.environment.legend.clear_or_calm"
        case .lightRain: "analysis.route.environment.legend.light_rain"
        case .heavyRain: "analysis.route.environment.legend.heavy_rain"
        case .strongHeadwind: "analysis.route.environment.legend.strong_headwind"
        case .tailwind: "analysis.route.environment.legend.tailwind"
        }
    }

    /// 環境サンプルの降水強度と風向投影から分類を決定します。
    ///
    /// 責務: 降水の有無（強雨→弱雨）を最優先で判定し、降水なし時は向かい風・追い風・穏やかの順で分類します。
    /// - Parameter sample: 判定対象の環境サンプル。
    /// - Returns: 決定された環境色分け分類。
    static func classify(_ sample: DrivingEnvironmentSample) -> RouteAnalysisEnvironmentCategory {
        if let precipitation = sample.precipitationIntensityMillimetersPerHour,
           precipitation.isFinite,
           precipitation > 0 {
            return precipitation >= heavyRainThresholdMillimetersPerHour ? .heavyRain : .lightRain
        }
        if let headwind = sample.windProjection?.headwindMetersPerSecond, headwind.isFinite {
            if headwind >= strongHeadwindThresholdMetersPerSecond {
                return .strongHeadwind
            }
            if headwind <= tailwindThresholdMetersPerSecond {
                return .tailwind
            }
        }
        return .clearOrCalm
    }
}
