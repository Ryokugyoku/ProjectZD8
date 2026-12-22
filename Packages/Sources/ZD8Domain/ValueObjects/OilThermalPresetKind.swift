import Foundation

/// オイル熱負荷判定に用いる温度基準プリセットの種別です。
nonisolated public enum OilThermalPresetKind: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    /// 標準的な純正推奨粘度（5W-30 / 0W-20 標準域等）向けの基準です。
    case standard
    /// 省燃費系の低粘度オイル（0W-16 等）向けの基準です。
    case lowViscosity
    /// スポーツ走行向け高粘度オイル（5W-40 / 10W-40 / 15W-50 等）向けの基準です。
    case highViscosity
    /// 高負荷・シビアコンディション向けの耐熱重視基準です。
    case heavyDuty
    /// ユーザーがしきい値を個別設定したカスタム基準です。
    case custom

    /// 表示用のローカライズキーです。
    public var localizationKey: String {
        "analysis.thermal.preset.\(rawValue)"
    }
}
