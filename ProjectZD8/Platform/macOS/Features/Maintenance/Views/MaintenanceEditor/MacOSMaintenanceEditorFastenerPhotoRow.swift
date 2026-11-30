#if os(macOS)
import SwiftUI

/// 添付済みの写真の一覧から、1本に紐づけるものを選ぶ行です。
struct MacOSMaintenanceEditorFastenerPhotoRow: View {
    /// 記録に添付済みの写真です。
    let photos: [MaintenancePhoto]
    /// 1本に紐づけ済みの写真 ID です。
    let linkedIDs: [UUID]
    /// 寸法です。
    let metrics: MacOSMaintenanceMetrics
    /// 写真が押された時に、その写真 ID を渡す処理です。
    let onToggle: (UUID) -> Void

    /// 写真のサムネイルを横に並べ、紐づけ済みには✓を重ねます。
    ///
    /// 責務: 写真ごとの紐づけの有無を見せ、押された写真を通知します。
    var body: some View {
        HStack(spacing: 8 * metrics.scale) {
            Text("maintenance.field.linked_photos").frame(width: metrics.fieldLabelWidth, alignment: .leading)
            ForEach(photos) { photo in
                Button { onToggle(photo.id) } label: {
                    MacOSMaintenancePhotoThumbnail(data: photo.data, size: metrics.linkedPhotoSize)
                        .overlay(alignment: .topTrailing) {
                            if linkedIDs.contains(photo.id) {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint).background(.background, in: Circle())
                            }
                        }
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }
}
#endif
