import Foundation
import ZD8Domain

/// 段階締めの指定の追加・削除・数値の変更の純粋な規則です。
nonisolated enum MaintenanceTighteningStepEditing {
    /// 段階の既定の数値です。足した直後の行に入ります。
    private static let defaultTorque = 30.0
    /// 角度の段階の既定の数値です。
    private static let defaultAngle = 90.0

    /// 末尾へトルクの段階を足した並びを返します。
    ///
    /// 責務: 既定のトルクで1段階を足します。
    /// - Parameter steps: 現在の並び。
    /// - Returns: 更新した並び。
    static func addingTorque(to steps: [MaintenanceTighteningStep]) -> [MaintenanceTighteningStep] {
        steps + [.torque(newtonMeters: defaultTorque)]
    }

    /// 末尾へ角度の段階を足した並びを返します。
    ///
    /// 責務: 既定の角度で1段階を足します。
    /// - Parameter steps: 現在の並び。
    /// - Returns: 更新した並び。
    static func addingAngle(to steps: [MaintenanceTighteningStep]) -> [MaintenanceTighteningStep] {
        steps + [.angle(degrees: defaultAngle)]
    }

    /// 指定位置の段階を消した並びを返します。
    ///
    /// 責務: 範囲外の位置は何もしません。
    /// - Parameters:
    ///   - steps: 現在の並び。
    ///   - index: 消す位置。
    /// - Returns: 更新した並び。
    static func removing(from steps: [MaintenanceTighteningStep], at index: Int) -> [MaintenanceTighteningStep] {
        guard steps.indices.contains(index) else { return steps }
        var changed = steps
        changed.remove(at: index)
        return changed
    }

    /// 指定位置の段階の数値を変えた並びを返します。
    ///
    /// 責務: 段階の種類は保ったまま数値だけを入れ替えます。範囲外の位置は何もしません。
    /// - Parameters:
    ///   - steps: 現在の並び。
    ///   - index: 変える位置。
    ///   - value: 新しい数値。
    /// - Returns: 更新した並び。
    static func updating(
        _ steps: [MaintenanceTighteningStep],
        at index: Int,
        value: Double
    ) -> [MaintenanceTighteningStep] {
        guard steps.indices.contains(index) else { return steps }
        var changed = steps
        switch steps[index] {
        case .torque: changed[index] = .torque(newtonMeters: value)
        case .angle: changed[index] = .angle(degrees: value)
        }
        return changed
    }

    /// 段階を「30 N·m → 90°」のように1行へつなぎます。
    ///
    /// 責務: 各段階の書式を `localize` で引いて数値を入れ、矢印でつなぎます。
    /// - Parameters:
    ///   - steps: 段階の並び。
    ///   - localize: ローカライズキーから書式(`%@` つき)を返す処理。
    /// - Returns: つないだ文字列。段階がなければ空文字。
    static func summaryText(of steps: [MaintenanceTighteningStep], localize: (String) -> String) -> String {
        steps
            .map { localize($0.formatLocalizationKey).replacingOccurrences(of: "%@", with: $0.valueText) }
            .joined(separator: " → ")
    }
}
