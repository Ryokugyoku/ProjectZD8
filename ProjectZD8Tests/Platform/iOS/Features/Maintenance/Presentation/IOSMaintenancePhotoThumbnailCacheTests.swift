#if os(iOS)
import CoreGraphics
import UIKit
import XCTest
@testable import ProjectZD8

/// `IOSMaintenancePhotoThumbnailCache` のキー生成・コスト算出・登録/取得/全消去を検証します。
final class IOSMaintenancePhotoThumbnailCacheTests: XCTestCase {
    /// テスト用単色 `UIImage`（`CGImage` 付き）を生成する補助メソッドです。
    ///
    /// 責務: 指定ピクセルサイズの実体を持つテスト画像を生成します。
    private func makeSolidImage(pixelWidth: Int, pixelHeight: Int) throws -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(
            size: CGSize(width: pixelWidth, height: pixelHeight),
            format: format
        )
        let image = renderer.image { context in
            UIColor.systemCyan.setFill()
            context.fill(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        }
        return try XCTUnwrap(image.cgImage.map { UIImage(cgImage: $0) })
    }

    /// `makeKey` が写真 ID・最大ピクセル長・データ長の違いで一意なキーを生成することを検証します。
    ///
    /// 責務: 同期遅延による空データから実データへの更新や解像度変化で誤ヒットしないことを確認します。
    func testMakeKeyDistinguishesPhotoIDMaxPixelSizeAndDataByteCount() {
        let photoA = UUID()
        let photoB = UUID()

        let baseKey = IOSMaintenancePhotoThumbnailCache.makeKey(
            photoID: photoA,
            maxPixelSize: 132,
            dataByteCount: 1024
        )
        let sameKey = IOSMaintenancePhotoThumbnailCache.makeKey(
            photoID: photoA,
            maxPixelSize: 132,
            dataByteCount: 1024
        )
        let differentID = IOSMaintenancePhotoThumbnailCache.makeKey(
            photoID: photoB,
            maxPixelSize: 132,
            dataByteCount: 1024
        )
        let differentPixel = IOSMaintenancePhotoThumbnailCache.makeKey(
            photoID: photoA,
            maxPixelSize: 88,
            dataByteCount: 1024
        )
        let differentByteCount = IOSMaintenancePhotoThumbnailCache.makeKey(
            photoID: photoA,
            maxPixelSize: 132,
            dataByteCount: 0
        )

        XCTAssertEqual(baseKey, sameKey)
        XCTAssertEqual(Set([baseKey, differentID, differentPixel, differentByteCount]).count, 4)
    }

    /// `insert`・`image(forKey:)`・`removeAll()` の一連の登録/参照/クリア動作を検証します。
    ///
    /// 責務: キャッシュヒット・ミス、および全破棄後の参照結果が `nil` になることを確認します。
    func testInsertLookupAndRemoveAll() throws {
        let cache = IOSMaintenancePhotoThumbnailCache(countLimit: 10, totalCostLimit: 1024 * 1024)
        let image = try makeSolidImage(pixelWidth: 40, pixelHeight: 40)
        let key = IOSMaintenancePhotoThumbnailCache.makeKey(
            photoID: UUID(),
            maxPixelSize: 88,
            dataByteCount: 512
        )

        XCTAssertNil(cache.image(forKey: key))

        cache.insert(image, forKey: key)
        XCTAssertTrue(cache.image(forKey: key) === image)

        cache.removeAll()
        XCTAssertNil(cache.image(forKey: key))
    }

    /// `cost(for:)` が `CGImage` の実バイト数および `CGImage` 不在時のフォールバック値を返すことを検証します。
    ///
    /// 責務: `CGImage` あり分岐と `cgImage == nil` 分岐の双方で 1 以上の妥当なコスト値が返ることを確認します。
    func testCostCalculationForCGImageBackedAndNonCGImageImages() throws {
        let cgBacked = try makeSolidImage(pixelWidth: 32, pixelHeight: 16)
        let cgImage = try XCTUnwrap(cgBacked.cgImage)
        XCTAssertEqual(
            IOSMaintenancePhotoThumbnailCache.cost(for: cgBacked),
            cgImage.bytesPerRow * cgImage.height
        )

        let ciBacked = UIImage(ciImage: CIImage(color: .cyan).cropped(to: CGRect(x: 0, y: 0, width: 10, height: 10)))
        XCTAssertNil(ciBacked.cgImage)
        XCTAssertEqual(IOSMaintenancePhotoThumbnailCache.cost(for: ciBacked), 10 * 10 * 4)

        let emptyImage = UIImage()
        XCTAssertEqual(IOSMaintenancePhotoThumbnailCache.cost(for: emptyImage), 1)
    }

    /// `totalCostLimit` を超えるコストの画像を挿入した場合でもクラッシュせず上限が守られることを検証します。
    ///
    /// 責務: 既定上限定数および小容量キャッシュ境界での安全な振る舞いを確認します。
    func testDefaultLimitsAndOverCostInsertionSafety() throws {
        XCTAssertEqual(IOSMaintenancePhotoThumbnailCache.defaultCountLimit, 120)
        XCTAssertEqual(IOSMaintenancePhotoThumbnailCache.defaultTotalCostLimit, 16 * 1024 * 1024)

        let tinyCache = IOSMaintenancePhotoThumbnailCache(countLimit: 1, totalCostLimit: 64)
        let largeImage = try makeSolidImage(pixelWidth: 100, pixelHeight: 100)
        let key = IOSMaintenancePhotoThumbnailCache.makeKey(photoID: UUID(), maxPixelSize: 100, dataByteCount: 1000)

        tinyCache.insert(largeImage, forKey: key)
        XCTAssertNil(tinyCache.image(forKey: key))
    }
}
#endif
