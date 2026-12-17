#if os(macOS)
import SwiftUI

/// 履歴が存在しないことを示す空状態です。
struct MacOSConnectionHistoryEmptyState: View {
    /// 空状態の説明を描画します。
    ///
    /// 責務: 履歴 0 件を説明付きの標準空状態表示へ配置します。
    var body: some View {
        ContentUnavailableView(
            "history.empty.title",
            systemImage: "road.lanes",
            description: Text("history.empty.body")
        )
        .padding(DesignSpacingTokens.xl)
        .frame(maxWidth: .infinity)
    }
}
#endif
