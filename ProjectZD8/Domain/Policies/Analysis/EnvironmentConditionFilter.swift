import Foundation

/// 車両横断比較および環境要約に適用する走行環境フィルタ条件です。
nonisolated public enum EnvironmentConditionFilter: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    /// すべての条件のセッションを対象とします。
    case all
    /// 降雨なし・強風なしの穏やかな環境条件のみを対象とします。
    case dryAndCalm
    /// 降雨ありまたは強風を含む環境条件のみを対象とします。
    case rainOrStrongWind

    /// 表示用のローカライズキーです。
    public var localizationKey: String {
        "analysis.environment_filter.\(rawValue)"
    }
}
