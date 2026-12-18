#if os(macOS)
import SwiftUI

/// 解析の地図の線の色の分類へ、macOS で描く色・太さ・線の種類を付加します。
extension RouteAnalysisColorCategory {
    /// 線と凡例の色見本の色です。
    ///
    /// 責務: 基本はシアン、段は `SequentialColorRamp`、値なしは灰色、色調は `DesignColorTokens` に対応させます。
    var color: Color {
        switch self {
        case .base: DesignColorTokens.accentCyan
        case .ramp(let step): SequentialColorRamp.color(step: step)
        case .noValue: .gray
        case .tone(let tone): Self.toneColor(tone)
        case .environment(let environmentCategory): Self.environmentColor(environmentCategory)
        }
    }

    /// 破線で描く時に `true` です。値なしの区間だけ破線にします。
    var isDashed: Bool {
        self == .noValue
    }

    /// 線の太さ(pt)です。
    ///
    /// 責務: 既定の太さに、段の番号ごとに `MacOSRouteAnalysisMetrics.rampWidthIncrement` を足します(段以外は既定の太さ)。
    var lineWidth: CGFloat {
        switch self {
        case .ramp(let step):
            let clampedStep = min(max(step, 0), SequentialColorRamp.stepCount - 1)
            return RouteMapMetrics.lineWidth + CGFloat(clampedStep) * MacOSRouteAnalysisMetrics.rampWidthIncrement
        case .environment(.heavyRain):
            return RouteMapMetrics.lineWidth + 1
        default:
            return RouteMapMetrics.lineWidth
        }
    }

    /// 重ね合わせの色調の色を返します。
    ///
    /// 責務: 色調ごとの `DesignColorTokens` に対応させます。オレンジは注意(短い区間)に限ります。
    /// - Parameter tone: 重ね合わせの色調。
    /// - Returns: 色調の色。
    private static func toneColor(_ tone: RouteAnalysisTone) -> Color {
        switch tone {
        case .positive: DesignColorTokens.connectedGreen
        case .neutral: DesignColorTokens.textSecondary
        case .caution: DesignColorTokens.warningPeakOrange
        case .critical: DesignColorTokens.destructiveRed
        case .unknown: .gray
        }
    }

    /// 走行環境（雨・風）の色を返します。
    ///
    /// 責務: 晴・穏やかはシアン、雨は青系、強い向かい風は警告オレンジ、追い風はグリーンに対応させます。
    /// - Parameter category: 環境色分け分類。
    /// - Returns: 環境色。
    private static func environmentColor(_ category: RouteAnalysisEnvironmentCategory) -> Color {
        switch category {
        case .clearOrCalm: DesignColorTokens.accentCyan
        case .lightRain: .blue
        case .heavyRain: .indigo
        case .strongHeadwind: DesignColorTokens.warningPeakOrange
        case .tailwind: DesignColorTokens.connectedGreen
        }
    }
}
#endif
