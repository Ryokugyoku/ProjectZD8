#if os(iOS)
import SwiftUI

/// 同期中または失敗の状態を一覧の上部に出します。
struct IOSMaintenanceSyncBanner: View {
    /// 整備機能の現在段階です。
    let phase: MaintenanceState.Phase
    /// 直近の失敗を説明するローカライズキーです。
    let failureKey: String?

    /// 同期中か失敗の時だけ表示を返します。
    ///
    /// 責務: 状態の裏付けがある時だけ同期・失敗の表示を出します。
    @ViewBuilder
    var body: some View {
        if phase == .syncing {
            Label("maintenance.syncing", systemImage: "icloud.and.arrow.up")
                .foregroundStyle(.secondary)
        } else if let failureKey {
            Label(LocalizedStringKey(failureKey), systemImage: "exclamationmark.icloud")
                .foregroundStyle(.orange)
        }
    }
}
#endif
