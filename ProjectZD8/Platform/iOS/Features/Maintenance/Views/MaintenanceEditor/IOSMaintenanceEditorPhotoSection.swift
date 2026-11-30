#if os(iOS)
import SwiftUI

/// 記録の写真を、説明つきで並べて追加・削除するセクションです。
struct IOSMaintenanceEditorPhotoSection: View {
    /// 入力の読み書きの窓口です。
    let editing: IOSMaintenanceDraftEditing
    /// 写真を追加するカメラのボタンを大きくするかを示します。
    var isProminent = false

    /// 写真の一覧と、追加のボタンを描画します。
    ///
    /// 責務: 写真ごとのサムネイル・説明・削除と、写真の追加を並べます。
    var body: some View {
        Section("maintenance.section.photos") {
            ForEach(editing.draft.photos) { photo in
                HStack(alignment: .top, spacing: IOSMaintenanceMetrics.chipSpacing) {
                    IOSMaintenancePhotoThumbnail(data: photo.data)
                    VStack(alignment: .leading, spacing: IOSMaintenanceMetrics.photoItemSpacing) {
                        TextField(
                            "maintenance.photo.caption",
                            text: editing.captionBinding(photoID: photo.id),
                            axis: .vertical
                        )
                        Button("maintenance.photo.remove", role: .destructive) {
                            editing.send(.photoRemoved(photo.id))
                        }
                        .font(.caption)
                    }
                }
            }
            IOSMaintenancePhotoAddButtons(onAdd: { editing.send(.photoDataAdded($0)) }, isProminent: isProminent)
        }
    }
}
#endif
