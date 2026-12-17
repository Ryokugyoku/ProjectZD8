#if os(iOS)
import SwiftUI

/// iOS のガレージカードや詳細行で車両写真または統一占位アイコンを描画します。
struct IOSGarageVehicleThumbnail: View {
    /// 表示する車両写真データです。未設定時は占位アイコンを表示します。
    let photoData: Data?
    /// サムネイルの一辺の長さ（pt）です。
    var size: CGFloat = 64
    /// サムネイルの角丸半径（pt）です。
    var cornerRadius: CGFloat = DesignRadiusTokens.standard

    /// 写真データまたは車両占位記号を連続角丸枠内に描画します。
    ///
    /// 責務: 車両画像の有無に関わらず一定寸法・1pt 境界線付きのサムネイルを提供します。
    var body: some View {
        let shape = DesignRadiusTokens.shape(cornerRadius)
        Group {
            if let photoData, let image = UIImage(data: photoData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    DesignColorTokens.backgroundSecondary
                    Image(systemName: "car.side.fill")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.accentCyan)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(DesignColorTokens.separatorSubtle, lineWidth: 1)
        }
        .accessibilityHidden(true)
    }
}
#endif
