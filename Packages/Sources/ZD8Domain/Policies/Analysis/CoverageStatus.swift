import Foundation

/// 観察系統および全体におけるテレメトリPID取得の充足状態を表します。
nonisolated public enum CoverageStatus: String, Codable, Equatable, Hashable, Sendable {
    /// 期待する基準PIDがすべて取得でき、有効サンプルが存在する状態です。
    case sufficient
    /// 一部のPIDまたは有効サンプルは取得できたが、基準PIDに未取得が残る状態です。
    case partial
    /// 有効な数値サンプルが存在しないため判定不能な状態です。
    case insufficientData

    /// 表示用のローカライズキーです。
    public var localizationKey: String {
        "analysis.coverage.\(rawValue)"
    }
}
