#if os(macOS)
import SwiftUI

/// チェックリストの1本分です。✓と時刻を見せ、開くと位置・実測トルク・工具・担当者・写真を入力できます。
struct MacOSMaintenanceEditorFastenerEvidenceRow: View {
    /// 所属する部位です。
    let group: MaintenanceFastenerGroup
    /// 編集する1本の記録です。
    let evidence: FastenerInstallationEvidence
    /// 記録に添付済みの写真です。
    let photos: [MaintenancePhoto]
    /// 寸法です。
    let metrics: MacOSMaintenanceMetrics
    /// 操作をMaintenanceへ通知する処理です。
    let send: (MaintenanceAction) -> Void
    /// 詳細の入力欄を開いているかを示します。
    @State private var isExpanded = false

    /// ✓の行と、開いた時の詳細欄を並べます。
    ///
    /// 責務: ✓の入り切りを Action へ接続し、詳細の開閉を保持します。
    var body: some View {
        VStack(alignment: .leading, spacing: 8 * metrics.scale) {
            HStack {
                Button { send(.fastenerToggled(group.id, evidence.id)) } label: {
                    Image(systemName: evidence.tightenedAt == nil ? "circle" : "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(evidence.tightenedAt == nil ? Color.secondary : Color.cyan)
                        .frame(width: metrics.checkButtonSize, height: metrics.checkButtonSize)
                }
                .buttonStyle(.borderless)
                Text(evidence.position).fontWeight(.semibold)
                Spacer()
                if let date = evidence.tightenedAt {
                    Text(date, format: .dateTime.year().month().day().hour().minute()).font(.caption).foregroundStyle(.secondary)
                }
                if !evidence.photoIDs.isEmpty {
                    Label("\(evidence.photoIDs.count)", systemImage: "photo.fill").foregroundStyle(.secondary)
                }
                Button { isExpanded.toggle() } label: { Image(systemName: isExpanded ? "chevron.up" : "chevron.down") }
                    .buttonStyle(.borderless)
            }
            if isExpanded { details }
        }
        .padding(10 * metrics.scale)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    /// 位置・実測トルク・工具・担当者の入力欄と、写真の選択です。
    @ViewBuilder
    private var details: some View {
        HStack {
            TextField("maintenance.field.fastener_position", text: bind(\.position))
            TextField("maintenance.field.torque", value: bind(\.torqueNewtonMeters), format: .number)
                .frame(width: metrics.numberFieldWidth)
            TextField("maintenance.field.tool", text: bind(\.tool))
            TextField("maintenance.field.technician", text: bind(\.tightenedBy))
        }
        if !photos.isEmpty {
            MacOSMaintenanceEditorFastenerPhotoRow(photos: photos, linkedIDs: evidence.photoIDs, metrics: metrics) { photoID in
                send(.fastenerPhotoToggled(group.id, evidence.id, photoID))
            }
        }
    }

    /// 1本の記録のプロパティを、チェックリストの該当の1本を置き換える Binding へ接続します。
    private func bind<Value>(_ keyPath: WritableKeyPath<FastenerInstallationEvidence, Value>) -> Binding<Value> {
        MacOSMaintenanceBinding.make(evidence, keyPath) {
            send(.fastenerGroupChanged(MaintenanceFastenerChecklist.replacing(group, evidence: $0)))
        }
    }
}
#endif
