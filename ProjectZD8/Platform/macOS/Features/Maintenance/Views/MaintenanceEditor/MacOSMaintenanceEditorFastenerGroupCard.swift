#if os(macOS)
import SwiftUI

/// 1か所の分解本数と個別の締結証跡を編集するカードです。
struct MacOSMaintenanceEditorFastenerGroupCard: View {
    /// 編集する締結グループです。
    let group: MaintenanceFastenerGroup
    /// 写真が1枚以上あるかを示します。
    let hasPhotos: Bool
    /// 寸法です。
    let metrics: MacOSMaintenanceMetrics
    /// グループの変更を通知する処理です。
    let onChange: (MaintenanceFastenerGroup) -> Void
    /// 操作をMaintenanceへ通知する処理です。
    let send: (MaintenanceAction) -> Void

    /// 名前・場所・本数の行、メモ、個別締結、追加ボタンを並べます。
    ///
    /// 責務: 1つの締結グループを編集可能なカードとして描画します。
    var body: some View {
        VStack(alignment: .leading, spacing: 10 * metrics.scale) {
            HStack {
                TextField("maintenance.field.fastener_group", text: bind(\.name))
                TextField("maintenance.field.location", text: bind(\.location))
                TextField("maintenance.field.expected_count", value: bind(\.expectedCount), format: .number)
                    .frame(width: metrics.numberFieldWidth)
                TextField("maintenance.field.removed_count", value: bind(\.removedCount), format: .number)
                    .frame(width: metrics.numberFieldWidth)
                Button(role: .destructive) { send(.fastenerGroupRemoved(group.id)) } label: { Image(systemName: "trash") }
                    .help("maintenance.remove.group")
            }
            TextField("maintenance.field.removal_notes", text: bind(\.removalNotes), axis: .vertical)
            ForEach(group.installations) { evidence in
                MacOSMaintenanceEditorFastenerEvidenceRow(
                    evidence: evidence,
                    groupID: group.id,
                    hasPhotos: hasPhotos,
                    metrics: metrics,
                    onChange: replace,
                    send: send
                )
            }
            Button("maintenance.add.fastener", systemImage: "plus") { send(.fastenerAdded(group.id)) }
        }
        .padding(14 * metrics.scale)
        .background(Color.orange.opacity(0.06), in: RoundedRectangle(cornerRadius: metrics.cardCornerRadius, style: .continuous))
    }

    /// グループのプロパティを、変更を通知するBindingへ接続します。
    private func bind<Value>(_ keyPath: WritableKeyPath<MaintenanceFastenerGroup, Value>) -> Binding<Value> {
        MacOSMaintenanceBinding.make(group, keyPath, onChange: onChange)
    }

    /// 同じIDの個別締結を置き換えてグループへ反映します。
    private func replace(_ evidence: FastenerInstallationEvidence) {
        var changed = group
        changed.installations = group.installations.map { $0.id == evidence.id ? evidence : $0 }
        onChange(changed)
    }
}
#endif
