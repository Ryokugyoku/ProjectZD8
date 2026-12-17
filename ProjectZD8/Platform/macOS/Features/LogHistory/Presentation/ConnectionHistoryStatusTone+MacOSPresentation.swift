#if os(macOS)
import SwiftUI

/// 共通の状態トーンへmacOS接続履歴の表示色を付加します。
extension ConnectionHistoryStatusTone {
    /// macOS接続履歴の状態バッジに使う表示色です。
    var color: Color {
        switch self {
        case .neutral: .secondary
        case .caution: .orange
        case .positive: .green
        case .critical: .red
        case .informative: .blue
        }
    }

    /// Design System トークンに準拠した macOS 表示色です。
    var designColor: Color {
        switch self {
        case .neutral: DesignColorTokens.textSecondary
        case .caution: DesignColorTokens.warningPeakOrange
        case .positive: DesignColorTokens.connectedGreen
        case .critical: DesignColorTokens.destructiveRed
        case .informative: DesignColorTokens.accentCyan
        }
    }
}
#endif
