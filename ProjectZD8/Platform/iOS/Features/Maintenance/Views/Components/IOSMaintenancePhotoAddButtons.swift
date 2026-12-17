#if os(iOS)
import PhotosUI
import SwiftUI

/// 写真ライブラリとカメラから写真を追加するボタンです。
struct IOSMaintenancePhotoAddButtons: View {
    /// 写真のデータを追加する処理です。
    let onAdd: (Data) -> Void
    /// カメラのボタンを大きく目立たせるかを示します。傷の記録で使います。
    var isProminent = false
    /// 写真ライブラリで選んだ項目です。
    @State private var pickerItems: [PhotosPickerItem] = []
    /// カメラの撮影画面を表示するかを示します。
    @State private var showsCamera = false

    /// 写真ライブラリのボタンと、カメラが使える端末ではカメラのボタンを並べます。
    ///
    /// 責務: 写真の取得元ごとのボタンを出し、得たデータを渡します。
    var body: some View {
        layout
            .onChange(of: pickerItems) { _, items in
                guard !items.isEmpty else { return }
                pickerItems = []
                Task { await load(items) }
            }
            .fullScreenCover(isPresented: $showsCamera) {
                IOSMaintenanceCameraPicker(onCapture: onAdd, onDismiss: { showsCamera = false })
                    .ignoresSafeArea()
            }
    }

    /// 目立たせる時はカメラを上に大きく、そうでなければ横に並べます。
    @ViewBuilder
    private var layout: some View {
        if isProminent {
            VStack(spacing: DesignSpacingTokens.sm) {
                if IOSMaintenanceCameraPicker.isAvailable {
                    Button { showsCamera = true } label: {
                        Label("maintenance.photo.camera", systemImage: "camera.fill")
                            .frame(maxWidth: .infinity, minHeight: IOSMaintenanceMetrics.damageCameraButtonHeight)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(DesignColorTokens.accentCyan)
                    .accessibilityIdentifier("ios-maintenance-damage-camera")
                }
                libraryPicker
            }
        } else {
            HStack {
                libraryPicker
                if IOSMaintenanceCameraPicker.isAvailable {
                    Button { showsCamera = true } label: {
                        Label("maintenance.photo.camera", systemImage: "camera")
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    /// 写真ライブラリから選ぶボタンです。
    private var libraryPicker: some View {
        PhotosPicker(selection: $pickerItems, matching: .images) {
            Label("maintenance.photo.library", systemImage: "photo.on.rectangle")
        }
    }

    /// 選んだ写真を順にデータへ読み込んで追加します。
    ///
    /// 責務: 写真ライブラリの項目を `Data` にして `onAdd` へ渡します。読めなかった項目は空のデータを渡し、Application が写真の失敗として扱います。
    /// - Parameter items: 選んだ写真の項目。
    private func load(_ items: [PhotosPickerItem]) async {
        for item in items {
            let data = try? await item.loadTransferable(type: Data.self)
            onAdd(data ?? Data())
        }
    }
}
#endif
