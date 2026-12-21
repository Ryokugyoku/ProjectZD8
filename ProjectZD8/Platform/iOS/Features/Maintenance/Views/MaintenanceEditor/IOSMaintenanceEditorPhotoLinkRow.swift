#if os(iOS)
import SwiftUI
import ZD8Domain

/// 添付済みの写真から、明細に紐づけるものを選ぶ行です。
struct IOSMaintenanceEditorPhotoLinkRow: View {
    /// 記録に添付済みの写真です。
    let photos: [MaintenancePhoto]
    /// 明細に紐づけた写真 ID を読み書きする Binding です。
    @Binding var linkedIDs: [UUID]

    /// 写真のサムネイルを横に並べ、押すと紐づけを切り替えます。
    ///
    /// 責務: 写真ごとの紐づけの有無を見せ、切り替えを送ります。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text("maintenance.field.linked_photos")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DesignSpacingTokens.sm) {
                    ForEach(photos) { photo in
                        Button { toggle(photo.id) } label: {
                            IOSMaintenancePhotoThumbnail(data: photo.data)
                                .overlay(alignment: .topTrailing) { check(photo.id) }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    /// 紐づけ済みの写真に付ける印です。
    ///
    /// 責務: 紐づけ済みの時だけチェックを重ねます。
    /// - Parameter photoID: 写真 ID。
    /// - Returns: 印のView。
    @ViewBuilder
    private func check(_ photoID: UUID) -> some View {
        if linkedIDs.contains(photoID) {
            Image(systemName: "checkmark.circle.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, DesignColorTokens.accentCyan)
                .padding(DesignSpacingTokens.xs)
        }
    }

    /// 写真の紐づけを切り替えます。
    ///
    /// 責務: 紐づけ済みなら外し、なければ追加します。
    /// - Parameter photoID: 写真 ID。
    private func toggle(_ photoID: UUID) {
        if linkedIDs.contains(photoID) {
            linkedIDs.removeAll { $0 == photoID }
        } else {
            linkedIDs.append(photoID)
        }
    }
}
#endif
