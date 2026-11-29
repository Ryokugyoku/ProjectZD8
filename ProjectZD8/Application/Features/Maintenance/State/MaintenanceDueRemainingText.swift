import Foundation

/// 次回目安までの残りを説明する文言の部品です。
nonisolated struct MaintenanceDueRemainingText: Equatable, Sendable {
    /// 文言のローカライズキーです。
    let localizationKey: String
    /// 距離(km)の絶対値です。日数の文言では nil です。
    let kilometers: Double?
    /// 日数の絶対値です。距離の文言では nil です。
    let days: Int?
}
