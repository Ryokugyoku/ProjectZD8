import Foundation

/// セッション全体の速度・回転数・負荷・稼働時間から判定した決定論的な走行タイプです。
nonisolated public enum SessionDrivingType: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    /// 加減速や停止を含む市街地走行です。
    case cityStopAndGo
    /// 高速域での巡航が中心の走行です。
    case highwayCruising
    /// 高回転・高負荷域を含むワインディング／スポーツ走行です。
    case spiritedWinding
    /// 短時間のアイドリングまたは点検中心の稼働です。
    case shortIdleOrCheck
    /// 判定に必要な速度・回転数・距離情報が不足している状態です。
    case insufficientData

    /// 表示用のローカライズキーです。
    public var localizationKey: String {
        "analysis.driving_type.\(rawValue)"
    }
}
