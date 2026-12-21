#if os(iOS)
import SwiftUI
import ZD8Domain

/// チェックリストの1本分です。✓と時刻を見せ、開くと位置・実測トルク・工具・担当者・写真を入力できます。
struct IOSMaintenanceEditorFastenerEvidenceView: View {
    /// 所属する部位です。
    let group: MaintenanceFastenerGroup
    /// 入力中の1本の記録です。
    let evidence: FastenerInstallationEvidence
    /// 記録に添付済みの写真です。
    let photos: [MaintenancePhoto]
    /// 入力の読み書きの窓口です。
    let editing: IOSMaintenanceDraftEditing
    /// 詳細の入力欄を開いているかを示します。
    @State private var isExpanded = false

    /// ✓の行と、開いた時の詳細欄を並べます。
    ///
    /// 責務: ✓の入り切りを Action へ接続し、詳細の開閉を保持します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack {
                Button { editing.send(.fastenerToggled(group.id, evidence.id)) } label: {
                    Image(systemName: evidence.tightenedAt == nil ? "circle" : "checkmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(
                            evidence.tightenedAt == nil ? DesignColorTokens.textSecondary : DesignColorTokens.accentCyan
                        )
                        .frame(width: IOSMaintenanceMetrics.checkButtonSize, height: IOSMaintenanceMetrics.checkButtonSize)
                }
                .buttonStyle(.borderless)
                Text(evidence.position).fontWeight(.semibold)
                Spacer()
                if let date = evidence.tightenedAt {
                    Text(date, format: .dateTime.month().day().hour().minute())
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
                Button { isExpanded.toggle() } label: {
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .frame(width: IOSMaintenanceMetrics.checkButtonSize, height: IOSMaintenanceMetrics.checkButtonSize)
                }
                .buttonStyle(.borderless)
            }
            if isExpanded { details }
        }
        .padding(DesignSpacingTokens.md)
        .background(
            DesignColorTokens.backgroundSecondary,
            in: DesignRadiusTokens.shape(DesignRadiusTokens.md)
        )
    }

    /// 位置・実測トルク・工具・担当者の入力欄と、写真の選択です。
    @ViewBuilder
    private var details: some View {
        TextField("maintenance.field.fastener_position", text: binding(\.position))
        TextField("maintenance.field.torque", value: binding(\.torqueNewtonMeters), format: .number)
            .keyboardType(.decimalPad)
        TextField("maintenance.field.tool", text: binding(\.tool))
        TextField("maintenance.field.technician", text: binding(\.tightenedBy))
        if !photos.isEmpty {
            IOSMaintenanceEditorFastenerPhotoRow(photos: photos, linkedIDs: evidence.photoIDs) { photoID in
                editing.send(.fastenerPhotoToggled(group.id, evidence.id, photoID))
            }
        }
    }

    /// 1本の記録の1項目を読み書きする Binding です。
    ///
    /// 責務: 項目の変更を、チェックリストの該当の1本を置き換えた部位として送ります。
    /// - Parameter keyPath: 1本の記録の書き込める項目。
    /// - Returns: 入力欄へ渡す Binding。
    private func binding<Value>(_ keyPath: WritableKeyPath<FastenerInstallationEvidence, Value>) -> Binding<Value> {
        Binding(
            get: { evidence[keyPath: keyPath] },
            set: { value in
                var changed = evidence
                changed[keyPath: keyPath] = value
                editing.send(.fastenerGroupChanged(MaintenanceFastenerChecklist.replacing(group, evidence: changed)))
            }
        )
    }
}
#endif
