#if os(macOS)
import SwiftUI
import ZD8Domain

/// 明細へ紐づける写真を選ぶ行です。写真を押すと紐づけの入り切りをします。
struct MacOSMaintenanceEditorPhotoLinks: View {
    /// 編集する明細です。
    let item: MaintenanceWorkItem
    /// 記録の写真です。
    let photos: [MaintenancePhoto]
    /// 明細の変更を通知する処理です。
    let onChange: (MaintenanceWorkItem) -> Void

    /// 写真のサムネイルを横に並べます。
    ///
    /// 責務: 写真がなければ何も描画しません。
    var body: some View {
        if !photos.isEmpty {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text("maintenance.field.linked_photos")
                    .frame(width: MacOSMaintenanceMetrics.fieldLabelWidth, alignment: .leading)
                ForEach(photos) { photo in
                    Button { toggle(photo.id) } label: {
                        MacOSMaintenancePhotoThumbnail(data: photo.data, size: MacOSMaintenanceMetrics.linkedPhotoSize)
                            .overlay(alignment: .topTrailing) {
                                if item.photoIDs.contains(photo.id) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(.white, DesignColorTokens.accentCyan)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
        }
    }

    /// 写真の紐づけを入り切りします。
    private func toggle(_ id: UUID) {
        var changed = item
        if let index = changed.photoIDs.firstIndex(of: id) {
            changed.photoIDs.remove(at: index)
        } else {
            changed.photoIDs.append(id)
        }
        onChange(changed)
    }
}
#endif
