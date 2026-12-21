#if os(macOS)
import SwiftUI
import ZD8Domain

/// ネジの部位1件(名前・場所・本数・段階締め・締め付け順・チェックリスト)を編集するカードです。
struct MacOSMaintenanceEditorFastenerGroupCard: View {
    /// 編集する部位です。
    let group: MaintenanceFastenerGroup
    /// 記録に添付済みの写真です。
    let photos: [MaintenancePhoto]
    /// 操作を Maintenance へ通知する処理です。
    let send: (MaintenanceAction) -> Void

    /// 名前・本数の行、段階締め、締め付け順、メモ、チェックリストを並べます。
    ///
    /// 責務: 1 つの部位を編集可能なカードとして描画し、本数の変更と削除を Action へ接続します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack {
                TextField("maintenance.field.fastener_group", text: bind(\.name))
                TextField("maintenance.field.location", text: bind(\.location))
                Stepper(value: boltCount, in: 0...MaintenanceFastenerChecklist.maximumBoltCount) {
                    Text("maintenance.fastener.bolt_count")
                    Text("\(boltCount.wrappedValue)")
                        .designNumericFont(DesignTypographyTokens.body)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
                TextField("maintenance.field.removed_count", value: bind(\.removedCount), format: .number)
                    .designNumericFont(DesignTypographyTokens.body)
                    .frame(width: MacOSMaintenanceMetrics.numberFieldWidth)
                Button(role: .destructive) { send(.fastenerGroupRemoved(group.id)) } label: { Image(systemName: "trash") }
                    .help("maintenance.remove.group")
            }
            MacOSMaintenanceEditorFastenerStepsView(group: group, send: send)
            TextField("maintenance.field.tightening_order", text: bind(\.tighteningOrder))
            TextField("maintenance.field.removal_notes", text: bind(\.removalNotes), axis: .vertical)
            MacOSMaintenanceEditorFastenerChecklistView(group: group, photos: photos, send: send)
        }
        .padding(DesignSpacingTokens.md)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
    }

    /// ステッパーが読み書きする本数です。変更は本数の変更として送ります。
    private var boltCount: Binding<Int> {
        Binding(
            get: { MaintenanceFastenerChecklist.boltCount(of: group) },
            set: { send(.fastenerCountChanged(group.id, $0)) }
        )
    }

    /// 部位のプロパティを、変更を通知するBindingへ接続します。
    private func bind<Value>(_ keyPath: WritableKeyPath<MaintenanceFastenerGroup, Value>) -> Binding<Value> {
        MacOSMaintenanceBinding.make(group, keyPath) { send(.fastenerGroupChanged($0)) }
    }
}
#endif
