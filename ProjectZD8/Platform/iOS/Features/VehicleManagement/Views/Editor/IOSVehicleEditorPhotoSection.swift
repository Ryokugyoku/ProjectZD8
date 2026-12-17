#if os(iOS)
import SwiftUI

/// iPhone の車両編集フォームで車両写真プレビューと選択・削除操作を表示します。
struct IOSVehicleEditorPhotoSection: View {
    /// 現在の写真データです。
    let photoData: Data?
    /// 保存処理の実行中フラグです。
    let isSaving: Bool
    /// 写真ファイル選択シートを開く操作です。
    let onChoosePhoto: () -> Void
    /// 設定済み写真を削除する操作です。
    let onRemovePhoto: () -> Void

    /// 写真プレビューと選択／削除ボタンを `.insetGrouped` フォームのセクションとして描画します。
    ///
    /// 責務: 車両写真の確認・差し替え・削除導線を標準フォーム行として提供します。
    var body: some View {
        Section("garage.photo") {
            photoPreview
                .listRowInsets(EdgeInsets())
            Button {
                onChoosePhoto()
            } label: {
                Label("garage.photo.choose", systemImage: "photo.on.rectangle")
            }
            .disabled(isSaving)

            if photoData != nil {
                Button(role: .destructive) {
                    onRemovePhoto()
                } label: {
                    Label("garage.photo.remove", systemImage: "trash")
                }
                .disabled(isSaving)
            }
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
}
#endif
