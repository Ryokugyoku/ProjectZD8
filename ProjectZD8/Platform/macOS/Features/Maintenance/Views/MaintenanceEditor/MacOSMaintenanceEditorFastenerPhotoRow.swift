#if os(macOS)
import SwiftUI
import ZD8Domain

/// 添付済みの写真の一覧から、1本に紐づけるものを選ぶ行です。
struct MacOSMaintenanceEditorFastenerPhotoRow: View {
    /// 記録に添付済みの写真です。
    let photos: [MaintenancePhoto]
    /// 1 本に紐づけ済みの写真 ID です。
    let linkedIDs: [UUID]
    /// 写真が押された時に、その写真 ID を渡す処理です。
    let onToggle: (UUID) -> Void

    /// 写真のサムネイルを横に並べ、紐づけ済みには✓を重ねます。
    ///
    /// 責務: 写真ごとの紐づけの有無を見せ、押された写真を通知します。
    var body: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text("maintenance.field.linked_photos")
                .frame(width: MacOSMaintenanceMetrics.fieldLabelWidth, alignment: .leading)
            ForEach(photos) { photo in
                Button { onToggle(photo.id) } label: {
                    MacOSMaintenancePhotoThumbnail(data: photo.data, size: MacOSMaintenanceMetrics.linkedPhotoSize)
                        .overlay(alignment: .topTrailing) {
                            if linkedIDs.contains(photo.id) {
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
#endif
