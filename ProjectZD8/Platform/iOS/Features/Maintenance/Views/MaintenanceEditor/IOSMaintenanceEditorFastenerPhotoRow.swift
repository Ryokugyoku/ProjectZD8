#if os(iOS)
import SwiftUI
import ZD8Domain

/// 添付済みの写真の一覧から、1本に紐づけるものを選ぶ行です。
struct IOSMaintenanceEditorFastenerPhotoRow: View {
    /// 記録に添付済みの写真です。
    let photos: [MaintenancePhoto]
    /// 1本に紐づけ済みの写真 ID です。
    let linkedIDs: [UUID]
    /// 写真が押された時に、その写真 ID を渡す処理です。
    let onToggle: (UUID) -> Void

    /// 写真のサムネイルを横に並べ、紐づけ済みには✓を重ねます。
    ///
    /// 責務: 写真ごとの紐づけの有無を見せ、押された写真を通知します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text("maintenance.field.linked_photos")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DesignSpacingTokens.sm) {
                    ForEach(photos) { photo in
                        Button { onToggle(photo.id) } label: {
                            IOSMaintenancePhotoThumbnail(data: photo.data)
                                .overlay(alignment: .topTrailing) {
                                    if linkedIDs.contains(photo.id) {
                                        Image(systemName: "checkmark.circle.fill")
                                            .symbolRenderingMode(.palette)
                                            .foregroundStyle(.white, DesignColorTokens.accentCyan)
                                            .padding(DesignSpacingTokens.xs)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
#endif
