#if os(iOS)
import ZD8Domain

/// iPhone の全体解析ハブ（#12）から第 2 層 5 系統詳細画面へ Push 遷移するためのルート定義です。
enum IOSAnalysisRoute: Hashable, Sendable {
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

    /// ハブの系統種別から対応する iOS 遷移先ルートを返します。
    ///
    /// 責務: `AnalysisHubSystemKind` と `IOSAnalysisRoute` の 1 対 1 マッピングを提供します。
    /// - Parameter kind: ハブカードの系統種別。
    /// - Returns: 対応する Push 遷移ルート。
    static func from(_ kind: AnalysisHubSystemKind) -> IOSAnalysisRoute {
        switch kind {
        case .engine: .engine
        case .thermalManagement: .thermalManagement
        case .drivetrain: .drivetrain
        case .drivingBehavior: .drivingBehavior
        case .electrical: .electrical
        }
    }
}
#endif
