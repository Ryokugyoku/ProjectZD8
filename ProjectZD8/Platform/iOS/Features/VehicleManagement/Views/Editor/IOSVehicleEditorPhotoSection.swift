#if os(iOS)
import PhotosUI
import SwiftUI

/// iPhone の車両編集フォームで車両写真プレビューと写真ライブラリからの選択・削除操作を表示します。
struct IOSVehicleEditorPhotoSection: View {
    /// 現在の写真データです。
    let photoData: Data?
    /// 現在の編集セッションを一意に識別する ID です。
    let editingSessionID: UUID?
    /// 保存処理の実行中フラグです。
    let isSaving: Bool
    /// 写真ライブラリから読み込んだ画像データを反映する操作です。
    let onSelectPhotoData: (Data) -> Void
    /// 設定済み写真を削除する操作です。
    let onRemovePhoto: () -> Void

    /// 写真ライブラリで選択された項目です。
    @State private var pickerItem: PhotosPickerItem?
    /// 選択項目のデータ読込を行う進行中タスクです。
    @State private var photoLoadTask: Task<Void, Never>?

    /// 写真プレビューと選択／削除ボタンを `.insetGrouped` フォームのセクションとして描画します。
    ///
    /// 責務: 車両写真の確認・写真ライブラリからの差し替え・削除導線を標準フォーム行として提供します。
    var body: some View {
        Section("garage.photo") {
            photoPreview
                .listRowInsets(EdgeInsets())
            PhotosPicker(selection: $pickerItem, matching: .images) {
                Label("garage.photo.choose", systemImage: "photo.on.rectangle")
            }
            .disabled(isSaving)

            if photoData != nil {
                Button(role: .destructive) {
                    cancelPhotoLoad()
                    onRemovePhoto()
                } label: {
                    Label("garage.photo.remove", systemImage: "trash")
                }
                .disabled(isSaving)
            }
        }
        .onChange(of: pickerItem) { _, newItem in
            handlePickerSelectionChange(newItem)
        }
        .onChange(of: editingSessionID) { _, _ in
            cancelPhotoLoad()
        }
        .onDisappear {
            cancelPhotoLoad()
        }
    }

    /// 車両写真または統一プレースホルダーのプレビュー領域です。
    @ViewBuilder
    private var photoPreview: some View {
        if let photoData, let image = UIImage(data: photoData) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(maxWidth: .infinity, minHeight: 190, maxHeight: 190)
                .clipped()
        } else {
            ZStack {
                DesignColorTokens.backgroundSecondary
                Image(systemName: "car.side.fill")
                    .font(.system(size: 46, weight: .semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
            }
            .frame(maxWidth: .infinity, minHeight: 160, maxHeight: 160)
        }
    }

    /// 写真ライブラリでの選択変更を受け取り、画像データの非同期読込を開始します。
    ///
    /// 責務: 同一写真の再選択を許可するため選択項目を即座に初期化し、読込結果を `onSelectPhotoData` へ渡します。
    /// - Parameter newItem: 新たに選択された `PhotosPickerItem`。
    private func handlePickerSelectionChange(_ newItem: PhotosPickerItem?) {
        guard let item = newItem else { return }
        cancelPhotoLoad()
        photoLoadTask = Task {
            let data = try? await item.loadTransferable(type: Data.self)
            guard !Task.isCancelled else { return }
            onSelectPhotoData(data ?? Data())
            photoLoadTask = nil
        }
    }

    /// 進行中の写真読込タスクと選択状態を破棄します。
    ///
    /// 責務: 写真削除・セッション切替・画面非表示時に古い非同期読込結果が上書き反映されるのを防ぎます。
    private func cancelPhotoLoad() {
        photoLoadTask?.cancel()
        photoLoadTask = nil
        pickerItem = nil
    }
}
#endif
