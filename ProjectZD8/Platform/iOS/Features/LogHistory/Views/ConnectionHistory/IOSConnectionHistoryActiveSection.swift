#if os(iOS)
import SwiftUI
import ZD8Domain

/// 進行中セッションを終了済みアーカイブから分離して示すセクションです。
struct IOSConnectionHistoryActiveSection: View {
    /// 表示する未終了セッションです。
    let sessions: [ConnectionSession]

    /// 進行中セッションを `.insetGrouped` セクションとして並べ、詳細画面への導線を張ります。
    ///
    /// 責務: 未終了セッションが存在する場合に限り、`IOSConnectionHistoryRoute.sessionDetail` で遷移可能なセクションを描画します。
    var body: some View {
        if !sessions.isEmpty {
            Section("history.active.title") {
                ForEach(sessions) { session in
                    NavigationLink(value: IOSConnectionHistoryRoute.sessionDetail(session.id)) {
                        IOSConnectionHistoryActiveSessionCard(session: session)
                    }
                    .accessibilityIdentifier("ios-history-session-\(session.id.rawValue.uuidString)")
                }
            }
        }
    }
}
#endif
