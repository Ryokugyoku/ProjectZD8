#if os(macOS)
import SwiftUI

/// 絞り込み結果が空であることを示す表示です。
struct MacOSConnectionHistoryVehicleSessionsNoResults: View {
    /// 絞り込み 0 件の説明を描画します。
    ///
    /// 責務: 絞り込み結果 0 件を説明付きの標準空状態表示へ配置します。
    var body: some View {
        ContentUnavailableView(
            "history.filter.empty",
            systemImage: "magnifyingglass",
            description: Text("history.filter.empty.body")
        )
        .frame(maxWidth: .infinity)
        .padding(.vertical, DesignSpacingTokens.xl)
    }
}
#endif
