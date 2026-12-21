import Foundation
import ZD8Domain

/// 段階締めの1段階の表示用の値とキーです。
nonisolated extension MaintenanceTighteningStep {
    /// 書式つきの文言のローカライズキーです。`%@` に数値が入ります。
    var formatLocalizationKey: String {
        switch self {
        case .torque: "maintenance.fastener.step.torque"
        case .angle: "maintenance.fastener.step.angle"
        }
    }

    /// 入力行の見出しのローカライズキーです。
    var labelLocalizationKey: String {
        switch self {
        case .torque: "maintenance.fastener.step.torque_label"
        case .angle: "maintenance.fastener.step.angle_label"
        }
    }

    /// 入力行の数値に添える単位の記号です。
    var unitSymbol: String {
        switch self {
        case .torque: "N·m"
        case .angle: "°"
        }
    }

    /// 段階の数値(N·m または度)です。
    var value: Double {
        switch self {
        case let .torque(newtonMeters): newtonMeters
        case let .angle(degrees): degrees
        }
    }

    /// 書式の `%@` へ入れる数値の文字列です。
    var valueText: String {
        value.formatted(.number.grouping(.never))
    }
}
