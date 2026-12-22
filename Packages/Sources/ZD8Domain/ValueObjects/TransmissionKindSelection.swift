import Foundation

/// 駆動・ミッション解析におけるトランスミッション種別の選択モードです。
nonisolated public enum TransmissionKindSelection: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    /// 車速とエンジン回転数の比の分布から有段と CVT を自動推定します。
    case auto
    /// 有段トランスミッション（MT / AT / DCT）として解析します。
    case stepped
    /// 無段変速機（CVT）として解析します。
    case cvt

    /// 表示用のローカライズキーです。
    public var localizationKey: String {
        "analysis.drivetrain.transmission_mode.\(rawValue)"
    }
}
