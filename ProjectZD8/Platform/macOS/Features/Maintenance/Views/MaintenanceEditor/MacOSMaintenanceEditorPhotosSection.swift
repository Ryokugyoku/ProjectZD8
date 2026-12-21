#if os(macOS)
import SwiftUI
import UniformTypeIdentifiers
import ZD8Domain

/// 写真の追加、説明の編集、削除をする区画です。
struct MacOSMaintenanceEditorPhotosSection: View {
    /// 現在の未保存入力です。
    let draft: MaintenanceEditorDraft
    /// 写真追加・削除の差分更新トリガです。
    var photoRevision: UInt = 0
    /// 操作を Maintenance へ通知する処理です。
    let send: (MaintenanceAction) -> Void

    /// 写真ファイルの選択を表示するかを示します。
    @State private var importsPhoto = false

    /// 写真の一覧と追加ボタンを並べます。
    ///
    /// 責務: 選んだファイルを `photoSelected` へ接続し、`photoRevision` で一覧を更新します。
    var body: some View {
        GroupBox("maintenance.section.photos") {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 180), alignment: .top)],
                    spacing: DesignSpacingTokens.md
                ) {
                    ForEach(draft.photos) { photo in card(photo) }
                }
                .id(photoRevision)
                Button("maintenance.add.photo", systemImage: "photo.badge.plus") { importsPhoto = true }
            }
            .padding(DesignSpacingTokens.md)
        }
        .fileImporter(isPresented: $importsPhoto, allowedContentTypes: [.image]) { result in
            if case let .success(url) = result { send(.photoSelected(url)) }
        }
    }

    /// 写真 1 枚のサムネイルと説明欄です。
    private func card(_ photo: MaintenancePhoto) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            MacOSMaintenancePhotoThumbnail(data: photo.data, size: MacOSMaintenanceMetrics.photoThumbnailSize)
                .overlay(alignment: .topTrailing) {
                    Button { send(.photoRemoved(photo.id)) } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .padding(DesignSpacingTokens.xs)
                }
            TextField("maintenance.photo.caption", text: Binding(
                get: { photo.caption },
                set: { caption in
                    var changed = draft
                    changed.photos = draft.photos.map { $0.id == photo.id ? replaced($0, caption: caption) : $0 }
                    send(.draftChanged(changed))
                }
            ))
            .font(DesignTypographyTokens.caption)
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
