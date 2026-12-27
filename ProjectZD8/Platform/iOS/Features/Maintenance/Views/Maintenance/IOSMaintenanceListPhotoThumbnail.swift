#if os(iOS)
import SwiftUI
import UIKit
import ZD8Domain

/// 整備記録一覧カードに表示する単一の小さな写真サムネイルです。
struct IOSMaintenanceListPhotoThumbnail: View {
    /// 表示対象の写真です。
    let photo: MaintenancePhoto
    /// サムネイルのメモリキャッシュです。
    let cache: IOSMaintenancePhotoThumbnailCache

    /// 画面スケールに応じたピクセル解像度を算出するための環境値です。
    @Environment(\.displayScale) private var displayScale
    /// 非同期デコードで取得した現在のキーと画像のペアです。
    @State private var loadedEntry: (key: String, image: UIImage)?

    /// サムネイル View を初期化します。
    ///
    /// 責務: 表示対象の写真と参照するキャッシュを保持します。
    /// - Parameters:
    ///   - photo: 表示する写真。
    ///   - cache: 利用するサムネイルキャッシュ。既定値は共有インスタンスです。
    init(photo: MaintenancePhoto, cache: IOSMaintenancePhotoThumbnailCache = .shared) {
        self.photo = photo
        self.cache = cache
    }

    /// 論理表示サイズ（pt）です。
    private var pointSize: CGFloat {
        IOSMaintenanceMetrics.listPhotoThumbnailSize
    }

    /// 現在の環境スケールに基づく最大ピクセル長です。
    private var maxPixelSize: Int {
        IOSMaintenancePhotoThumbnailLoader.maxPixelSize(pointSize: pointSize, displayScale: displayScale)
    }

    /// 写真と表示解像度に対応するキャッシュキーです。
    private var cacheKey: String {
        IOSMaintenancePhotoThumbnailLoader.cacheKey(
            photoID: photo.id,
            pointSize: pointSize,
            displayScale: displayScale,
            dataByteCount: photo.data.count
        )
    }

    /// キャッシュまたは完了済みタスクから現在のキーに一致する画像を解決します。
    private var displayedImage: UIImage? {
        guard !photo.data.isEmpty else { return nil }
        if let cached = cache.image(forKey: cacheKey) {
            return cached
        }
        if loadedEntry?.key == cacheKey {
            return loadedEntry?.image
        }
        return nil
    }

    /// サムネイル画像または静的プレースホルダーを描画し、必要時に非同期読込を起動します。
    ///
    /// 責務: キャッシュヒット時は即描画し、ミス時は `.task(id:)` でバックグラウンドデコードを行います。
    var body: some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        Group {
            if let image = displayedImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: pointSize, height: pointSize)
                    .clipShape(shape)
            } else {
                Image(systemName: "photo")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
                    .frame(width: pointSize, height: pointSize)
                    .background(DesignColorTokens.backgroundSecondary, in: shape)
            }
        }
        .task(id: cacheKey) {
            await loadThumbnailIfNeeded()
        }
    }

    /// キャッシュ未登録時にバックグラウンドでサムネイルを生成して反映します。
    ///
    /// 責務: 空データのスキップ、キャッシュ確認、非同期生成、キャンセル判定を順序立てて実行します。
    private func loadThumbnailIfNeeded() async {
        let targetKey = cacheKey
        guard !photo.data.isEmpty else {
            loadedEntry = nil
            return
        }
        if let cached = cache.image(forKey: targetKey) {
            loadedEntry = (targetKey, cached)
            return
        }
        let image = await IOSMaintenancePhotoThumbnailLoader.loadThumbnail(
            photoID: photo.id,
            data: photo.data,
            maxPixelSize: maxPixelSize,
            cache: cache
        )
        guard !Task.isCancelled else { return }
        loadedEntry = image.map { (targetKey, $0) }
    }
}
#endif
