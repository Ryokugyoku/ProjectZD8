#if os(iOS)
import SwiftUI
import UIKit

/// 写真データのサムネイルです。読み込めない時は代わりの印を出します。
struct IOSMaintenancePhotoThumbnail: View {
    /// 画像のデータです。
    let data: Data

    /// 固定の大きさに切り抜いたサムネイルを描画します。
    ///
    /// 責務: データを画像にして表示し、読めなければ印を出します。
    var body: some View {
        Group {
            if let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.secondary)
            }
        }
        .frame(width: IOSMaintenanceMetrics.photoThumbnailWidth, height: IOSMaintenanceMetrics.photoThumbnailHeight)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: IOSMaintenanceMetrics.photoThumbnailCornerRadius))
    }
}
#endif
