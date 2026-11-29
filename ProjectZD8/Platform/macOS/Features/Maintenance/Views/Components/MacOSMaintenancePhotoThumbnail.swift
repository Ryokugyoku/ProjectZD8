#if os(macOS)
import AppKit
import SwiftUI

/// 写真データを正方形のサムネイルで描画します。
struct MacOSMaintenancePhotoThumbnail: View {
    /// 画像データです。
    let data: Data
    /// 辺の長さです。
    let size: CGFloat

    /// 画像を切り抜いて表示します。
    ///
    /// 責務: 読めない画像は代わりのシンボルを出します。
    var body: some View {
        Group {
            if let image = NSImage(data: data) {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "photo").foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
#endif
