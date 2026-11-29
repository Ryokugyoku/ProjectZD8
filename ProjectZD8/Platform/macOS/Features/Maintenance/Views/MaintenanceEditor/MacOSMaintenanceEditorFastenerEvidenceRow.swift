#if os(macOS)
import SwiftUI

/// 1本分の締結位置、実測トルク、工具、担当者、確定・写真リンクを編集する行です。
struct MacOSMaintenanceEditorFastenerEvidenceRow: View {
    /// 編集する個別締結です。
    let evidence: FastenerInstallationEvidence
    /// 属する締結グループのIDです。
    let groupID: UUID
    /// 写真が1枚以上あるかを示します。
    let hasPhotos: Bool
    /// 寸法です。
    let metrics: MacOSMaintenanceMetrics
    /// 個別締結の変更を通知する処理です。
    let onChange: (FastenerInstallationEvidence) -> Void
    /// 操作をMaintenanceへ通知する処理です。
    let send: (MaintenanceAction) -> Void

    /// 入力欄の行と、確定・写真リンクの行を並べます。
    ///
    /// 責務: 1本の締結証跡を完了日時つきで描画します。
    var body: some View {
        VStack(alignment: .leading, spacing: 8 * metrics.scale) {
            HStack {
                TextField("maintenance.field.fastener_position", text: bind(\.position))
                TextField("maintenance.field.torque", value: bind(\.torqueNewtonMeters), format: .number)
                    .frame(width: metrics.numberFieldWidth)
                TextField("maintenance.field.tool", text: bind(\.tool))
                TextField("maintenance.field.technician", text: bind(\.tightenedBy))
            }
            HStack {
                Button("maintenance.fastener.confirm") { send(.fastenerConfirmed(groupID, evidence.id)) }
                if hasPhotos {
                    Button("maintenance.fastener.link_photo") { send(.latestPhotoLinked(groupID, evidence.id)) }
                }
                if let date = evidence.tightenedAt {
                    Label {
                        Text(date, format: .dateTime.year().month().day().hour().minute())
                    } icon: { Image(systemName: "checkmark.seal.fill") }
                        .foregroundStyle(.green)
                }
                if !evidence.photoIDs.isEmpty {
                    Label("\(evidence.photoIDs.count)", systemImage: "photo.fill").foregroundStyle(.secondary)
                }
            }
        }
        .padding(10 * metrics.scale)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    /// 個別締結のプロパティを、変更を通知するBindingへ接続します。
    private func bind<Value>(_ keyPath: WritableKeyPath<FastenerInstallationEvidence, Value>) -> Binding<Value> {
        MacOSMaintenanceBinding.make(evidence, keyPath, onChange: onChange)
    }
}
#endif
