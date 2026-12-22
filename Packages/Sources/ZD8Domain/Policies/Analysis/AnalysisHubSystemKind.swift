import Foundation

/// 全体解析ハブ（#12）から遷移する第 2 層 5 系統の識別子です。
nonisolated public enum AnalysisHubSystemKind: String, CaseIterable, Codable, Equatable, Hashable, Identifiable, Sendable {
    /// エンジン解析（#13）です。
    case engine
    /// 熱マネジメント解析（#14）です。
    case thermalManagement
    /// 駆動・ミッション解析（#15）です。
    case drivetrain
    /// 走行・ドライビング解析（#16）です。
    case drivingBehavior
    /// 電装・ヘルス解析（#17）です。
    case electrical

    /// `Identifiable` が使用する安定識別子です。
    public var id: String { rawValue }

    /// ハブ上の固定表示順序（0 始まり）です。
    public var displayOrder: Int {
        switch self {
        case .engine: 0
        case .thermalManagement: 1
        case .drivetrain: 2
        case .drivingBehavior: 3
        case .electrical: 4
        }
    }

    /// 全体観察安定指標を算出する際の既定加重値です。
    public var defaultWeight: Double {
        switch self {
        case .engine: 0.25
        case .thermalManagement: 0.20
        case .drivetrain: 0.20
        case .drivingBehavior: 0.20
        case .electrical: 0.15
        }
    }

    /// 表示タイトルのローカライズキーです。
    public var titleKey: String {
        "analysis.hub.system.\(rawValue).title"
    }
}
