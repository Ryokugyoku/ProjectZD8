#if os(macOS)
import ZD8Domain

/// macOS 全体解析ハブから `NavigationStack` で遷移する第 2 層 5 系統のルート識別子です。
enum MacOSAnalysisRoute: Hashable, Sendable {
    /// エンジン解析画面（#13）への遷移ルートです。
    case engine
    /// 熱マネジメント解析画面（#14）への遷移ルートです。
    case thermalManagement
    /// 駆動・ミッション解析画面（#15）への遷移ルートです。
    case drivetrain
    /// 走行・ドライビング解析画面（#16）への遷移ルートです。
    case drivingBehavior
    /// 電装・電源解析画面（#17）への遷移ルートです。
    case electrical

    /// ドメインの系統識別子から対応する遷移ルートを生成します。
    ///
    /// 責務: ハブ Bento カードの `AnalysisHubSystemKind` を型安全なナビゲーションルートへ変換します。
    /// - Parameter systemKind: ハブカードの系統種別。
    init(systemKind: AnalysisHubSystemKind) {
        switch systemKind {
        case .engine:
            self = .engine
        case .thermalManagement:
            self = .thermalManagement
        case .drivetrain:
            self = .drivetrain
        case .drivingBehavior:
            self = .drivingBehavior
        case .electrical:
            self = .electrical
        }
    }
}
#endif
