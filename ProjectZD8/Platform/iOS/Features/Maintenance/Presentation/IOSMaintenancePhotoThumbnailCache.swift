#if os(iOS)
import Foundation
import UIKit

/// 整備一覧の写真サムネイルをメモリ上に保持する軽量キャッシュです。
nonisolated final class IOSMaintenancePhotoThumbnailCache: @unchecked Sendable {
    /// アプリ全体で共有する一覧サムネイル用キャッシュです。
    static let shared = IOSMaintenancePhotoThumbnailCache()
    /// 既定の保持枚数上限です。
    static let defaultCountLimit = 120
    /// 既定の保持メモリ容量上限（16 MB）です。
    static let defaultTotalCostLimit = 16 * 1024 * 1024

    /// メモリ圧迫時に自動破棄される `NSCache` 本体です。
    private let storage = NSCache<NSString, UIImage>()

    /// 保持上限を指定してキャッシュを初期化します。
    ///
    /// 責務: `NSCache` の枚数上限およびバイトコスト上限を設定します。
    /// - Parameters:
    ///   - countLimit: 保持する最大サムネイル数。
    ///   - totalCostLimit: 保持する最大ピクセルバイト数。
    init(
        countLimit: Int = IOSMaintenancePhotoThumbnailCache.defaultCountLimit,
        totalCostLimit: Int = IOSMaintenancePhotoThumbnailCache.defaultTotalCostLimit
    ) {
        storage.countLimit = countLimit
        storage.totalCostLimit = totalCostLimit
    }

    /// 写真 ID・最大ピクセル長・元データ長から一意なキャッシュキーを生成します。
    ///
    /// 責務: 解像度や同期後の画像データ差し替えを区別できるキー文字列を組み立てます。
    /// - Parameters:
    ///   - photoID: 写真の識別子。
    ///   - maxPixelSize: サムネイル長辺の最大ピクセル数。
    ///   - dataByteCount: 元画像バイナリのバイト長。
    /// - Returns: キャッシュ検索用キー。
    static func makeKey(photoID: UUID, maxPixelSize: Int, dataByteCount: Int) -> String {
        "\(photoID.uuidString)-\(maxPixelSize)-\(dataByteCount)"
    }

    /// キャッシュ登録時に用いるピクセルメモリコストを算出します。
    ///
    /// 責務: `CGImage` の実バイト数（未取得時は表示サイズからの概算値）を返します。
    /// - Parameter image: コストを算出する画像。
    /// - Returns: 1 以上のコスト値（バイト単位）。
    static func cost(for image: UIImage) -> Int {
        if let cgImage = image.cgImage {
            return max(1, cgImage.bytesPerRow * cgImage.height)
        }
        let pixelWidth = Int(ceil(image.size.width * image.scale))
        let pixelHeight = Int(ceil(image.size.height * image.scale))
        return max(1, pixelWidth * pixelHeight * 4)
    }

    /// 指定キーに対応するキャッシュ済み画像を返します。
    ///
    /// 責務: メモリキャッシュから画像を取得し、未登録時は `nil` を返します。
    /// - Parameter key: `makeKey` で生成したキャッシュキー。
    /// - Returns: キャッシュ済みの `UIImage`。存在しない場合は `nil`。
    func image(forKey key: String) -> UIImage? {
        storage.object(forKey: key as NSString)
    }

    /// デコード済みサムネイル画像をコスト付きでキャッシュへ登録します。
    ///
    /// 責務: ピクセルサイズ相当のコストを添えて `NSCache` へ保存します。
    /// - Parameters:
    ///   - image: 登録するサムネイル画像。
    ///   - key: `makeKey` で生成したキャッシュキー。
    func insert(_ image: UIImage, forKey key: String) {
        storage.setObject(image, forKey: key as NSString, cost: Self.cost(for: image))
    }

    /// キャッシュ内の全サムネイルを破棄します。
    ///
    /// 責務: 保持している全オブジェクトを解放します。
    func removeAll() {
        storage.removeAllObjects()
    }
}
#endif
