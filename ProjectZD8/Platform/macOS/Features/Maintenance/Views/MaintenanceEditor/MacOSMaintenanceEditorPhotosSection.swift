#if os(macOS)
import SwiftUI
import UniformTypeIdentifiers

/// 写真の追加、説明の編集、削除をする区画です。
struct MacOSMaintenanceEditorPhotosSection: View {
    /// 現在の未保存入力です。
    let draft: MaintenanceEditorDraft
    /// 操作をMaintenanceへ通知する処理です。
    let send: (MaintenanceAction) -> Void
    /// 寸法です。
    let metrics: MacOSMaintenanceMetrics

    /// 写真ファイルの選択を表示するかを示します。
    @State private var importsPhoto = false

    /// 写真の一覧と追加ボタンを並べます。
    ///
    /// 責務: 選んだファイルを `photoSelected` へ接続します。
    var body: some View {
        GroupBox("maintenance.section.photos") {
            VStack(alignment: .leading, spacing: 12 * metrics.scale) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180 * metrics.scale), alignment: .top)], spacing: 12 * metrics.scale) {
                    ForEach(draft.photos) { photo in card(photo) }
                }
                Button("maintenance.add.photo", systemImage: "photo.badge.plus") { importsPhoto = true }
            }
            .padding(12 * metrics.scale)
        }
        .fileImporter(isPresented: $importsPhoto, allowedContentTypes: [.image]) { result in
            if case let .success(url) = result { send(.photoSelected(url)) }
        }
    }

    /// 写真1枚のサムネイルと説明欄です。
    private func card(_ photo: MaintenancePhoto) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            MacOSMaintenancePhotoThumbnail(data: photo.data, size: metrics.photoThumbnailSize)
                .overlay(alignment: .topTrailing) {
                    Button { send(.photoRemoved(photo.id)) } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).padding(6)
                }
            TextField("maintenance.photo.caption", text: Binding(
                get: { photo.caption },
                set: { caption in
                    var changed = draft
                    changed.photos = draft.photos.map { $0.id == photo.id ? replaced($0, caption: caption) : $0 }
                    send(.draftChanged(changed))
                }
            ))
            .font(.caption)
        }
    }

    /// 説明だけを差し替えた写真です。
    private func replaced(_ photo: MaintenancePhoto, caption: String) -> MaintenancePhoto {
        var changed = photo
        changed.caption = caption
        return changed
    }
}
#endif
