#if os(macOS)
import SwiftUI

/// ネジ記録(部位ごとの本数・段階締め・組立時のチェックリスト)の区画です。
struct MacOSMaintenanceEditorFastenersSection: View {
    /// 現在の未保存入力です。
    let draft: MaintenanceEditorDraft
    /// 操作を Maintenance へ通知する処理です。
    let send: (MaintenanceAction) -> Void

    /// 案内、部位ごとのカード、追加ボタンを並べます。
    ///
    /// 責務: 部位の追加を Action へ接続します。
    var body: some View {
        GroupBox("maintenance.section.fasteners") {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
                Text("maintenance.fastener.guidance")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                ForEach(draft.fastenerGroups) { group in
                    MacOSMaintenanceEditorFastenerGroupCard(
                        group: group,
                        photos: draft.photos,
                        send: send
                    )
                }
                Button("maintenance.add.fastener_group", systemImage: "plus") { send(.fastenerGroupAdded) }
            }
            .padding(DesignSpacingTokens.md)
        }
    }
}
#endif
