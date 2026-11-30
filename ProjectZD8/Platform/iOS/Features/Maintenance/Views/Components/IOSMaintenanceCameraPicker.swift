#if os(iOS)
import SwiftUI
import UIKit

/// カメラで撮影した写真を JPEG データで返す撮影画面です。
struct IOSMaintenanceCameraPicker: UIViewControllerRepresentable {
    /// 撮影した写真のデータを受け取る処理です。
    let onCapture: (Data) -> Void
    /// 撮影画面を閉じる処理です。
    let onDismiss: () -> Void

    /// このカメラが使える端末かを返します。使えなければ呼び出し側はボタンを出しません。
    static var isAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    /// 撮影画面を作ります。
    ///
    /// 責務: カメラを使う `UIImagePickerController` を作って委譲先を結びます。
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    /// 更新は不要です。
    func updateUIViewController(_: UIImagePickerController, context _: Context) {
        // 表示中に更新する値はない(撮影画面の設定は作成時に済んでいる)。
    }

    /// 撮影結果を受け取る委譲先を作ります。
    func makeCoordinator() -> Coordinator {
        Coordinator(onCapture: onCapture, onDismiss: onDismiss)
    }

    /// 撮影の完了と取り消しを受け取ります。
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        /// 撮影した写真のデータを受け取る処理です。
        let onCapture: (Data) -> Void
        /// 撮影画面を閉じる処理です。
        let onDismiss: () -> Void

        /// 受け取る処理を保持します。
        init(onCapture: @escaping (Data) -> Void, onDismiss: @escaping () -> Void) {
            self.onCapture = onCapture
            self.onDismiss = onDismiss
        }

        /// 撮影した写真を JPEG にして渡し、画面を閉じます。
        ///
        /// 責務: 撮影結果を `Data` へ変換して通知します。
        func imagePickerController(
            _: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage, let data = image.jpegData(compressionQuality: 0.85) {
                onCapture(data)
            }
            onDismiss()
        }

        /// 撮影を取り消して画面を閉じます。
        func imagePickerControllerDidCancel(_: UIImagePickerController) {
            onDismiss()
        }
    }
}
#endif
