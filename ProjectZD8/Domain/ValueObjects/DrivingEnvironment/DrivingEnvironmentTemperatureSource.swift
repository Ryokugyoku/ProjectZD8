import Foundation

/// 走行環境サマリーや解析で採用した外気温の情報源です。
nonisolated public enum DrivingEnvironmentTemperatureSource: String, Codable, Equatable, Sendable {
    /// 車両 OBD-II の外気温 PID（0x46）による実測値。
    case obdAmbient
    /// WeatherKit から取得した気象データによる補完値。
    case weatherKit
    /// OBD-II・WeatherKit のいずれからも外気温を取得できていない状態。
    case unavailable
}
