#if os(iOS)
import CoreGraphics
import ImageIO
import UIKit
import UniformTypeIdentifiers
import XCTest
@testable import ProjectZD8

/// `IOSMaintenancePhotoThumbnailLoader` の解像度計算・縮小デコード・キャッシュ連携・キャンセルを検証します。
final class IOSMaintenancePhotoThumbnailLoaderTests: XCTestCase {
    /// 指定ピクセル寸法の PNG または JPEG バイナリを生成する補助メソッドです。
    ///
    /// 責務: テスト用の有効な元画像データをメモリ上で生成します。
    private func makeImageData(
        pixelWidth: Int,
        pixelHeight: Int,
        orientation: Int? = nil
    ) throws -> Data {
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
        let cgImage = try XCTUnwrap(image.cgImage)

        guard let orientation else {
            return try XCTUnwrap(image.pngData())
        }

        let mutableData = NSMutableData()
        let destination = try XCTUnwrap(
            CGImageDestinationCreateWithData(mutableData, UTType.jpeg.identifier as CFString, 1, nil)
        )
        let properties = [kCGImagePropertyOrientation: orientation] as CFDictionary
        CGImageDestinationAddImage(destination, cgImage, properties)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return mutableData as Data
    }

    /// `maxPixelSize(pointSize:displayScale:)` の切り上げ計算と 0 以下境界を検証します。
    ///
    /// 責務: 有効スケール時の切り上げ結果と、無効入力（0 以下）で 0 が返ることを確認します。
    func testMaxPixelSizeCalculatesCeilPixelsAndGuardsNonPositiveInputs() {
        XCTAssertEqual(IOSMaintenancePhotoThumbnailLoader.maxPixelSize(pointSize: 44, displayScale: 1), 44)
        XCTAssertEqual(IOSMaintenancePhotoThumbnailLoader.maxPixelSize(pointSize: 44, displayScale: 2), 88)
        XCTAssertEqual(IOSMaintenancePhotoThumbnailLoader.maxPixelSize(pointSize: 44, displayScale: 3), 132)
        XCTAssertEqual(IOSMaintenancePhotoThumbnailLoader.maxPixelSize(pointSize: 10.2, displayScale: 1.5), 16)
        XCTAssertEqual(IOSMaintenancePhotoThumbnailLoader.maxPixelSize(pointSize: 0.1, displayScale: 0.1), 1)

        XCTAssertEqual(IOSMaintenancePhotoThumbnailLoader.maxPixelSize(pointSize: 0, displayScale: 2), 0)
        XCTAssertEqual(IOSMaintenancePhotoThumbnailLoader.maxPixelSize(pointSize: -44, displayScale: 2), 0)
        XCTAssertEqual(IOSMaintenancePhotoThumbnailLoader.maxPixelSize(pointSize: 44, displayScale: 0), 0)
        XCTAssertEqual(IOSMaintenancePhotoThumbnailLoader.maxPixelSize(pointSize: 44, displayScale: -3), 0)
    }

    /// `cacheKey(photoID:pointSize:displayScale:dataByteCount:)` が `IOSMaintenancePhotoThumbnailCache.makeKey` と整合することを検証します。
    ///
    /// 責務: 解像度・データ長・写真 ID に応じた一意キー算出を確認します。
    func testCacheKeyMatchesExpectedFormatAndDistinguishesScales() {
        let photoID = UUID()
        let key2x = IOSMaintenancePhotoThumbnailLoader.cacheKey(
            photoID: photoID,
            pointSize: 44,
            displayScale: 2,
            dataByteCount: 2048
        )
        let key3x = IOSMaintenancePhotoThumbnailLoader.cacheKey(
            photoID: photoID,
            pointSize: 44,
            displayScale: 3,
            dataByteCount: 2048
        )

        XCTAssertEqual(key2x, "\(photoID.uuidString)-88-2048")
        XCTAssertEqual(key3x, "\(photoID.uuidString)-132-2048")
        XCTAssertNotEqual(key2x, key3x)
    }

    /// `downsample(data:maxPixelSize:)` が大きな元画像をアスペクト比維持で指定ピクセル長以下に縮小することを検証します。
    ///
    /// 責務: 800×600 画像を最大 132px へ縮小し、長辺・短辺が期待サイズ以下になることを確認します。
    func testDownsampleReducesLargeImageWithinMaxPixelSize() throws {
        let data = try makeImageData(pixelWidth: 800, pixelHeight: 600)

        let thumbnail = try XCTUnwrap(IOSMaintenancePhotoThumbnailLoader.downsample(data: data, maxPixelSize: 132))
        let cgImage = try XCTUnwrap(thumbnail.cgImage)

        XCTAssertEqual(cgImage.width, 132)
        XCTAssertEqual(cgImage.height, 99)
    }

    /// `downsample` が EXIF Orientation を反映してサムネイル生成することを検証します。
    ///
    /// 責務: Orientation 6（90度回転）を付与した横長画像が縦長サムネイルへ回転補正されることを確認します。
    func testDownsampleAppliesImageOrientationTransform() throws {
        let rotatedData = try makeImageData(pixelWidth: 400, pixelHeight: 200, orientation: 6)

        let thumbnail = try XCTUnwrap(
            IOSMaintenancePhotoThumbnailLoader.downsample(data: rotatedData, maxPixelSize: 100)
        )
        let cgImage = try XCTUnwrap(thumbnail.cgImage)

        XCTAssertLessThan(cgImage.width, cgImage.height)
        XCTAssertEqual(cgImage.height, 100)
        XCTAssertEqual(cgImage.width, 50)
    }

    /// 空データ・破損データ・0 以下サイズに対して `downsample` が安全に `nil` を返すことを検証します。
    ///
    /// 責務: 異常入力でクラッシュせず `nil` を返すことを確認します。
    func testDownsampleReturnsNilForEmptyCorruptedOrNonPositiveInputs() throws {
        let validData = try makeImageData(pixelWidth: 100, pixelHeight: 100)
        let corruptedData = Data([0x00, 0xFF, 0x42, 0x13, 0x99])

        XCTAssertNil(IOSMaintenancePhotoThumbnailLoader.downsample(data: Data(), maxPixelSize: 132))
        XCTAssertNil(IOSMaintenancePhotoThumbnailLoader.downsample(data: corruptedData, maxPixelSize: 132))
        XCTAssertNil(IOSMaintenancePhotoThumbnailLoader.downsample(data: validData, maxPixelSize: 0))
        XCTAssertNil(IOSMaintenancePhotoThumbnailLoader.downsample(data: validData, maxPixelSize: -10))
    }

    /// `loadThumbnail` が初回デコード後にキャッシュ登録し、2 回目以降はキャッシュヒットで返却することを検証します。
    ///
    /// 責務: ミス時登録・ヒット時再利用（別バイト列同一長でのキャッシュ優先）・データ長変化時の再デコードを確認します。
    func testLoadThumbnailCachesDecodedImageAndDetectsByteCountChange() async throws {
        let cache = IOSMaintenancePhotoThumbnailCache(countLimit: 10, totalCostLimit: 4 * 1024 * 1024)
        let photoID = UUID()
        let firstData = try makeImageData(pixelWidth: 400, pixelHeight: 400)

        let firstImage = await IOSMaintenancePhotoThumbnailLoader.loadThumbnail(
            photoID: photoID,
            data: firstData,
            maxPixelSize: 88,
            cache: cache
        )
        let unwrappedFirst = try XCTUnwrap(firstImage)
        XCTAssertEqual(unwrappedFirst.cgImage?.width, 88)

        let key = IOSMaintenancePhotoThumbnailCache.makeKey(
            photoID: photoID,
            maxPixelSize: 88,
            dataByteCount: firstData.count
        )
        XCTAssertTrue(cache.image(forKey: key) === unwrappedFirst)

        // 同一バイト長の破損データを渡してもキャッシュヒットにより既存インスタンスが即返却されることを確認
        let sameLengthDummy = Data(repeating: 0xAA, count: firstData.count)
        let cachedHit = await IOSMaintenancePhotoThumbnailLoader.loadThumbnail(
            photoID: photoID,
            data: sameLengthDummy,
            maxPixelSize: 88,
            cache: cache
        )
        XCTAssertTrue(cachedHit === unwrappedFirst)

        // データ長が変わった場合は別キーとなり新しくデコードされることを確認
        let updatedData = try makeImageData(pixelWidth: 300, pixelHeight: 200)
        XCTAssertNotEqual(updatedData.count, firstData.count)
        let updatedImage = await IOSMaintenancePhotoThumbnailLoader.loadThumbnail(
            photoID: photoID,
            data: updatedData,
            maxPixelSize: 88,
            cache: cache
        )
        let unwrappedUpdated = try XCTUnwrap(updatedImage)
        XCTAssertFalse(unwrappedUpdated === unwrappedFirst)
        XCTAssertEqual(unwrappedUpdated.cgImage?.width, 88)
        XCTAssertLessThan(unwrappedUpdated.cgImage?.height ?? 88, 88)
    }

    /// 空データ・破損データ・不正ピクセル長では `loadThumbnail` が `nil` を返しキャッシュ登録しないことを検証します。
    ///
    /// 責務: 失敗結果がキャッシュへ混入しないことを確認します。
    func testLoadThumbnailDoesNotCacheNilResultsForInvalidInputs() async {
        let cache = IOSMaintenancePhotoThumbnailCache(countLimit: 10, totalCostLimit: 1024 * 1024)
        let photoID = UUID()
        let corrupted = Data([0x10, 0x20, 0x30, 0x40])

        let emptyResult = await IOSMaintenancePhotoThumbnailLoader.loadThumbnail(
            photoID: photoID,
            data: Data(),
            maxPixelSize: 88,
            cache: cache
        )
        XCTAssertNil(emptyResult)

        let invalidPixelResult = await IOSMaintenancePhotoThumbnailLoader.loadThumbnail(
            photoID: photoID,
            data: corrupted,
            maxPixelSize: 0,
            cache: cache
        )
        XCTAssertNil(invalidPixelResult)

        let corruptedResult = await IOSMaintenancePhotoThumbnailLoader.loadThumbnail(
            photoID: photoID,
            data: corrupted,
            maxPixelSize: 88,
            cache: cache
        )
        XCTAssertNil(corruptedResult)
        let corruptedKey = IOSMaintenancePhotoThumbnailCache.makeKey(
            photoID: photoID,
            maxPixelSize: 88,
            dataByteCount: corrupted.count
        )
        XCTAssertNil(cache.image(forKey: corruptedKey))
    }

    /// キャンセルされたタスクからの `loadThumbnail` 呼び出しが `nil` を返しキャッシュ登録を行わないことを検証します。
    ///
    /// 責務: セル再利用・画面離脱時のタスクキャンセルで不要なキャッシュ登録や反映が起きないことを確認します。
    func testLoadThumbnailReturnsNilAndSkipsCacheWhenCancelled() async throws {
        let cache = IOSMaintenancePhotoThumbnailCache(countLimit: 10, totalCostLimit: 1024 * 1024)
        let photoID = UUID()
        let data = try makeImageData(pixelWidth: 400, pixelHeight: 400)
        let key = IOSMaintenancePhotoThumbnailCache.makeKey(
            photoID: photoID,
            maxPixelSize: 88,
            dataByteCount: data.count
        )

        let task = Task<UIImage?, Never> {
            await Task.yield()
            return await IOSMaintenancePhotoThumbnailLoader.loadThumbnail(
                photoID: photoID,
                data: data,
                maxPixelSize: 88,
                cache: cache
            )
        }
        task.cancel()

        let result = await task.value
        XCTAssertNil(result)
        XCTAssertNil(cache.image(forKey: key))
    }

    /// 大きな画像デコードがメインスレッド外で実行され、MainActor 上のコードと並行進行できることを検証します。
    ///
    /// 責務: `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` 環境下でも `nonisolated` により非同期オフロードされることを確認します。
    @MainActor
    func testDownsampleAndLoadThumbnailExecuteOffMainThread() async throws {
        let cache = IOSMaintenancePhotoThumbnailCache(countLimit: 10, totalCostLimit: 4 * 1024 * 1024)
        let photoID = UUID()
        let data = try makeImageData(pixelWidth: 1200, pixelHeight: 900)

        let executedOffMain = await Task.detached { () -> Bool in
            guard !Thread.isMainThread else { return false }
            let image = IOSMaintenancePhotoThumbnailLoader.downsample(data: data, maxPixelSize: 132)
            return image != nil
        }.value
        XCTAssertTrue(executedOffMain)

        let loaded = await IOSMaintenancePhotoThumbnailLoader.loadThumbnail(
            photoID: photoID,
            data: data,
            maxPixelSize: 132,
            cache: cache
        )
        XCTAssertNotNil(loaded)
        XCTAssertTrue(Thread.isMainThread)
    }
}
#endif
