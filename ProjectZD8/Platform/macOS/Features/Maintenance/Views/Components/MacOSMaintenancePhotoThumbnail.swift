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
            if data.isEmpty {
                unavailableLabel
            } else if let image = NSImage(data: data) {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "photo")
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(DesignRadiusTokens.shape(DesignRadiusTokens.button))
    }

    /// 画像をまだ取得できていない時の表示です。画像データが空(`MaintenancePhoto.hasImageData` が false)の時に出します。
    private var unavailableLabel: some View {
        Text("maintenance.photo.unavailable")
            .font(DesignTypographyTokens.caption)
            .foregroundStyle(DesignColorTokens.textSecondary)
            .multilineTextAlignment(.center)
            .padding(DesignSpacingTokens.xs)
    }
}
#endif
