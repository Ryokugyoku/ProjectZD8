#if os(iOS)
import SwiftUI

/// 1本分の位置・トルク・工具・担当者・完了日時の入力です。
struct IOSMaintenanceEditorFastenerEvidenceView: View {
    /// 所属する締結グループの ID です。
    let groupID: UUID
    /// 入力中の個別の締結証跡です。
    let evidence: FastenerInstallationEvidence
    /// 紐づけられる写真が1枚以上あるかを示します。
    let hasPhotos: Bool
    /// 入力の読み書きの窓口です。
    let editing: IOSMaintenanceDraftEditing

    /// 証跡の入力欄と、確定・写真紐づけの操作を並べます。
    ///
    /// 責務: 指定した個別の締結証跡を、確定操作つきの入力にします。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSMaintenanceMetrics.chipSpacing) {
            TextField("maintenance.field.fastener_position", text: binding(\.position))
            TextField("maintenance.field.torque", value: binding(\.torqueNewtonMeters), format: .number)
                .keyboardType(.decimalPad)
            TextField("maintenance.field.tool", text: binding(\.tool))
            TextField("maintenance.field.technician", text: binding(\.tightenedBy))
            HStack {
                Button("maintenance.fastener.confirm") { editing.send(.fastenerConfirmed(groupID, evidence.id)) }
                if hasPhotos {
                    Button("maintenance.fastener.link_photo") { editing.send(.latestPhotoLinked(groupID, evidence.id)) }
                }
            }
            if let tightenedAt = evidence.tightenedAt {
                Text(tightenedAt, format: .dateTime.year().month().day().hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(IOSMaintenanceMetrics.evidencePadding)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: IOSMaintenanceMetrics.evidenceCornerRadius))
    }

    /// 個別の締結の1項目を読み書きする Binding です。
    ///
    /// 責務: 項目の変更を、変更後の入力全体を送る操作へ変換します。
    /// - Parameter keyPath: 個別の締結の書き込める項目。
    /// - Returns: 入力欄へ渡す Binding。
    private func binding<Value>(_ keyPath: WritableKeyPath<FastenerInstallationEvidence, Value>) -> Binding<Value> {
        Binding(
            get: { evidence[keyPath: keyPath] },
            set: { value in
                guard let groupIndex = editing.draft.fastenerGroups.firstIndex(where: { $0.id == groupID }),
                      let index = editing.draft.fastenerGroups[groupIndex].installations.firstIndex(where: { $0.id == evidence.id })
                else { return }
                var changed = editing.draft
                changed.fastenerGroups[groupIndex].installations[index][keyPath: keyPath] = value
                editing.send(.draftChanged(changed))
            }
        )
    }
}
#endif
