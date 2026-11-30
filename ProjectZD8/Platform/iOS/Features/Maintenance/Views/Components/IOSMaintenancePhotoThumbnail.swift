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
            if data.isEmpty {
                unavailableLabel
            } else if let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.secondary)
            }
        }
        .frame(width: IOSMaintenanceMetrics.photoThumbnailWidth, height: IOSMaintenanceMetrics.photoThumbnailHeight)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: IOSMaintenanceMetrics.photoThumbnailCornerRadius))
    }

    /// 画像をまだ取得できていない時の表示です。画像データが空(`MaintenancePhoto.hasImageData` が false)の時に出します。
    private var unavailableLabel: some View {
        Text("maintenance.photo.unavailable")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(IOSMaintenanceMetrics.photoUnavailablePadding)
    }
}
#endif
