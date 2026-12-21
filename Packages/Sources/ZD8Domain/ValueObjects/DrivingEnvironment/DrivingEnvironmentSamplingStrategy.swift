import Foundation

/// 走行セッションの気象サンプリング地点を選ぶ戦略です。
///
/// 総距離が 50 km 以下の場合は開始地点から 5 km 移動するごとに最大 10 点、
/// 50 km を超える場合は出発地点から到着地点までを均等に 10 分割します。
nonisolated public enum DrivingEnvironmentSamplingStrategy: String, Codable, Equatable, Sendable {
    /// 総距離 50 km 以下：開始地点＋5 km 移動ごと（最大 10 点）。
    case everyFiveKilometers
    /// 総距離 50 km 超：全区間を均等 10 分割。
    case tenEqualDivisions
}
