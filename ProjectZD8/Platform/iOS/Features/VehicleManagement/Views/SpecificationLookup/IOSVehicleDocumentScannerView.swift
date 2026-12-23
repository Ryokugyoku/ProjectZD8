#if os(iOS)
import SwiftUI
import UIKit
import VisionKit

/// iPhone で `VNDocumentCameraViewController` を用いて車検証やカタログ等の書類をスキャンするラッパービューです。
struct IOSVehicleDocumentScannerView: UIViewControllerRepresentable {
    /// 現在の端末で書類スキャナ（カメラ）が利用可能かを返します。
    static var isSupported: Bool {
        VNDocumentCameraViewController.isSupported
    }

    /// スキャン成功時に一時データ種別つき入力元を返すコールバックです。
    let onScan: (VehicleDocumentSource) -> Void
    /// ユーザーがキャンセルした時のコールバックです。
    let onCancel: () -> Void
    /// スキャンまたは画像化に失敗した時のコールバックです。
    let onFailure: () -> Void

    /// `VNDocumentCameraViewController` を生成しデリゲートを接続します。
    ///
    /// 責務: 書類スキャナの UIKit コントローラを初期化して SwiftUI シートへ提供します。
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    /// ビュー更新時の処理です（静的構成のため処理なし）。
    ///
    /// 責務: `UIViewControllerRepresentable` 準拠のための更新フックを提供します。
    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    /// スキャン結果を受け取る Coordinator を生成します。
    ///
    /// 責務: スキャン完了・キャンセル・失敗のイベントを SwiftUI コールバックへ橋渡しします。
    func makeCoordinator() -> Coordinator {
        Coordinator(onScan: onScan, onCancel: onCancel, onFailure: onFailure)
    }

    /// `VNDocumentCameraViewControllerDelegate` のイベント仲介役です。
    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        private let onScan: (VehicleDocumentSource) -> Void
        private let onCancel: () -> Void
        private let onFailure: () -> Void

        /// イベント通知先クロージャを保持して初期化します。
        ///
        /// 責務: UIKit デリゲートから SwiftUI 側コールバックへの参照を設定します。
        init(
            onScan: @escaping (VehicleDocumentSource) -> Void,
            onCancel: @escaping () -> Void,
            onFailure: @escaping () -> Void
        ) {
            self.onScan = onScan
            self.onCancel = onCancel
            self.onFailure = onFailure
        }

        /// スキャン完了時にページ画像を OCR 向けデータへ変換して通知します。
        ///
        /// 責務: 1 ページ時は JPEG、複数ページ時は最大 10 ページの PDF バイナリとして返し、原本を永続保存しません。
        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController,
            didFinishWith scan: VNDocumentCameraScan
        ) {
            guard scan.pageCount > 0 else {
                onFailure()
                return
            }
            if scan.pageCount == 1,
               let jpegData = scan.imageOfPage(at: 0).jpegData(compressionQuality: 0.9) {
                onScan(.data(jpegData, kind: .image))
                return
            }
            guard let pdfData = Self.makePDFData(from: scan) else {
                onFailure()
                return
            }
            onScan(.data(pdfData, kind: .pdf))
        }

        /// キャンセル操作を通知します。
        ///
        /// 責務: スキャナ画面の閉じ要求を SwiftUI 側へ伝達します。
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onCancel()
        }

        /// スキャン失敗を通知します。
        ///
        /// 責務: 読み取りエラー発生時に安全な失敗通知を送ります。
        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController,
            didFailWithError error: any Error
        ) {
            onFailure()
        }

        /// スキャン済み複数ページを一時的な PDF バイナリへ結合します。
        ///
        /// 責務: 複数ページ画像を最大 10 ページのインメモリ PDF へ変換します。
        private static func makePDFData(from scan: VNDocumentCameraScan) -> Data? {
            let pageLimit = min(scan.pageCount, 10)
            let defaultBounds = CGRect(x: 0, y: 0, width: 595, height: 842)
            let renderer = UIGraphicsPDFRenderer(bounds: defaultBounds)
            let data = renderer.pdfData { context in
                for index in 0..<pageLimit {
                    let image = scan.imageOfPage(at: index)
                    let pageBounds = CGRect(origin: .zero, size: image.size)
                    context.beginPage(withBounds: pageBounds, pageInfo: [:])
                    image.draw(in: pageBounds)
                }
            }
            return data.isEmpty ? nil : data
        }
    }
}
#endif
