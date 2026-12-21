#if os(macOS)
import SwiftUI
import ZD8Domain

/// 進行中セッションを終了済みアーカイブから分離して示すセクションです。
///
/// 進行中セッションがない時は何も描画しません。
struct MacOSConnectionHistoryActiveSection: View {
    /// 表示する未終了セッションです。
    let sessions: [ConnectionSession]
    /// 右詳細ペインで選択中のセッション識別子です。
    let selectedSessionID: ConnectionSessionID?
    /// 進行中セッション選択時の操作です。
    let onSelect: (ConnectionSessionID) -> Void

    /// 見出しと進行中セッションカードを並べます。
    ///
    /// 責務: 未終了セッション列を見出しと選択可能なライブカードの並びへ変換します。
    var body: some View {
        if !sessions.isEmpty {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                MacOSConnectionHistorySectionTitle(
                    titleKey: "history.active.title",
                    systemImage: "dot.radiowaves.left.and.right"
                )
                ForEach(sessions) { session in
                    MacOSConnectionHistoryActiveSessionCard(
                        session: session,
                        isSelected: session.id == selectedSessionID,
                        onSelect: { onSelect(session.id) }
                    )
                }
            }
        }
    }
}
#endif
