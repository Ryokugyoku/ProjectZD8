#if os(iOS)
import SwiftUI

/// メンテナンス状況の段階へ iPhone の表示色を付加します。
extension MaintenanceDueLevel {
    /// 段階を示す丸と文字に使う色です。期限超過は赤、期限が近いものはオレンジ、余裕ありはシアンです。
    var color: Color {
        switch self {
        case .overdue: .red
        case .soon: .orange
        case .ok: .cyan
        }
    }
}
#endif
