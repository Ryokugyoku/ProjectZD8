#if os(iOS)
import Foundation
import ImageIO
import UIKit

/// `ImageIO` を用いて整備写真のサムネイルを非同期で生成・取得するローダーです。
nonisolated enum IOSMaintenancePhotoThumbnailLoader: Sendable {
    /// ポイント寸法と画面スケールからサムネイル生成用の最大ピクセル長を算出します。
    ///
    /// 責務: 無効な寸法（0 以下）では 0 を返し、有効時は切り上げた 1px 以上の値を返します。
    /// - Parameters:
    ///   - pointSize: 表示枠の論理ポイント長。
    ///   - displayScale: 画面スケール（1x / 2x / 3x 等）。
    /// - Returns: `kCGImageSourceThumbnailMaxPixelSize` に渡すピクセル長。
    static func maxPixelSize(pointSize: CGFloat, displayScale: CGFloat) -> Int {
        guard pointSize > 0, displayScale > 0 else { return 0 }
        return max(1, Int(ceil(pointSize * displayScale)))
    }

    /// 写真・表示寸法・スケール・データ長からサムネイルキャッシュキーを生成します。
    ///
    /// 責務: View 側にサイズ・キー算出ロジックを持たせず、一意なキーを純粋に算出します。
    /// - Parameters:
    ///   - photoID: 写真の識別子。
    ///   - pointSize: 表示枠の論理ポイント長。
    ///   - displayScale: 画面スケール。
    ///   - dataByteCount: 元画像バイナリのバイト長。
    /// - Returns: キャッシュ検索・タスク識別用キー。
    static func cacheKey(
        photoID: UUID,
        pointSize: CGFloat,
        displayScale: CGFloat,
        dataByteCount: Int
    ) -> String {
        let pixels = maxPixelSize(pointSize: pointSize, displayScale: displayScale)
        return IOSMaintenancePhotoThumbnailCache.makeKey(
            photoID: photoID,
            maxPixelSize: pixels,
            dataByteCount: dataByteCount
        )
    }

    /// 元画像バイナリから指定ピクセル長以内のサムネイルを同期生成します。
    ///
    /// 責務: `CGImageSourceCreateThumbnailAtIndex` で回転補正込みの縮小画像を作成し、不正・空データ時は `nil` を返します。
    /// - Parameters:
    ///   - data: 元画像のバイナリデータ。
    ///   - maxPixelSize: サムネイル長辺の最大ピクセル数。
    /// - Returns: 生成された `UIImage`。失敗時は `nil`。
    static func downsample(data: Data, maxPixelSize: Int) -> UIImage? {
        guard !data.isEmpty, maxPixelSize > 0 else { return nil }
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else {
            return nil
        }
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }

    /// キャッシュ参照とバックグラウンドでの縮小デコードを組み合わせてサムネイルを非同期取得します。
    ///
    /// 責務: キャッシュヒット時は即返却し、ミス時はメインスレッド外でデコードした結果をキャッシュ登録して返します。
    /// - Parameters:
    ///   - photoID: 写真の識別子。
    ///   - data: 元画像のバイナリデータ。
    ///   - maxPixelSize: サムネイル長辺の最大ピクセル数。
    ///   - cache: 参照および登録先のメモリキャッシュ。
    /// - Returns: 取得された `UIImage`。空データ・破損・キャンセル時は `nil`。
    static func loadThumbnail(
        photoID: UUID,
        data: Data,
        maxPixelSize: Int,
        cache: IOSMaintenancePhotoThumbnailCache = .shared
    ) async -> UIImage? {
        guard !data.isEmpty, maxPixelSize > 0, !Task.isCancelled else { return nil }
        let key = IOSMaintenancePhotoThumbnailCache.makeKey(
            photoID: photoID,
            maxPixelSize: maxPixelSize,
            dataByteCount: data.count
        )
        if let cached = cache.image(forKey: key) {
            return cached
        }
        let worker = Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard !Task.isCancelled else { return nil }
            return downsample(data: data, maxPixelSize: maxPixelSize)
        }
        return await withTaskCancellationHandler {
            let decoded = await worker.value
            guard !Task.isCancelled, let decoded else { return nil }
            cache.insert(decoded, forKey: key)
            return decoded
        } onCancel: {
            worker.cancel()
        }
    }
}
#endif
