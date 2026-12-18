import os
import XCTest
@testable import ProjectZD8

/// `LocalWeatherGridCache` のメモリ／ディスク永続化・TTL 失効・スイープ・破損耐性・完全消去を検証します。
final class LocalWeatherGridCacheTests: XCTestCase {
    private var temporaryDirectory: URL!

    override func setUp() async throws {
        try await super.setUp()
        temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LocalWeatherGridCacheTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() async throws {
        if let temporaryDirectory, FileManager.default.fileExists(atPath: temporaryDirectory.path) {
            try? FileManager.default.removeItem(at: temporaryDirectory)
        }
        temporaryDirectory = nil
        try await super.tearDown()
    }

    /// テスト用の気象観測値を生成します。
    ///
    /// 責務: 気温等を差別化できる `LocalWeatherGridCache.CachedWeather` を構築します。
    private func makeWeather(temperatureCelsius: Double = 21.5, windSpeed: Double = 4.2) -> LocalWeatherGridCache.CachedWeather {
        LocalWeatherGridCache.CachedWeather(
            temperatureCelsius: temperatureCelsius,
            humidityRatio: 0.55,
            pressureHectopascals: 1015.0,
            precipitationIntensityMillimetersPerHour: 0.0,
            windSpeedMetersPerSecond: windSpeed,
            windDirectionDegrees: 180.0,
            conditionCode: "clear",
            symbolName: "sun.max"
        )
    }

    /// 保存した気象値がメモリから即座にヒットすることを検証します。
    ///
    /// 責務: ディスクファイルを削除してもメモリ辞書から値が返ること、および未保存キーが `nil` であることを確かめます。
    func testStoreAndMemoryHit() async throws {
        let clock = OSAllocatedUnfairLock(initialState: Date(timeIntervalSince1970: 1_700_000_000))
        let cache = LocalWeatherGridCache(
            cacheDirectory: temporaryDirectory,
            timeToLive: 3_600,
            nowProvider: { clock.withLock { $0 } }
        )
        let key = WeatherGridCacheKey(latitudeBucket: 10, longitudeBucket: 20, utcHourBucket: 100)
        let missingKey = WeatherGridCacheKey(latitudeBucket: 10, longitudeBucket: 21, utcHourBucket: 100)
        let weather = makeWeather(temperatureCelsius: 23.4)

        await cache.store(weather, for: key)
        let diskURL = temporaryDirectory.appendingPathComponent(key.storageFileName)
        XCTAssertTrue(FileManager.default.fileExists(atPath: diskURL.path))

        try FileManager.default.removeItem(at: diskURL)
        let memoryHit = await cache.weather(for: key)
        let miss = await cache.weather(for: missingKey)
        XCTAssertEqual(memoryHit, weather)
        XCTAssertNil(miss)
    }

    /// 新規インスタンスがディスクから永続化済みエントリを読み出しメモリへ昇格することを検証します。
    ///
    /// 責務: インスタンス再生成後もディスク永続化からヒットし、その後ディスク削除してもメモリから返ることを確かめます。
    func testDiskPersistenceHitAcrossNewInstance() async throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let key = WeatherGridCacheKey(latitudeBucket: 778, longitudeBucket: 2_529, utcHourBucket: 472_222)
        let weather = makeWeather(temperatureCelsius: 17.8, windSpeed: 6.1)

        let writerCache = LocalWeatherGridCache(cacheDirectory: temporaryDirectory, timeToLive: 3_600, nowProvider: { now })
        await writerCache.store(weather, for: key)

        let readerCache = LocalWeatherGridCache(
            cacheDirectory: temporaryDirectory,
            timeToLive: 3_600,
            nowProvider: { now.addingTimeInterval(1_000) }
        )
        let loaded = await readerCache.weather(for: key)
        XCTAssertEqual(loaded, weather)

        try FileManager.default.removeItem(at: temporaryDirectory.appendingPathComponent(key.storageFileName))
        let promotedMemoryHit = await readerCache.weather(for: key)
        XCTAssertEqual(promotedMemoryHit, weather)
    }

    /// TTL 期限切れ時にメモリおよびディスク双方で無効化・削除されることを検証します。
    ///
    /// 責務: `TTL - 1` 秒は有効、`TTL` 秒ちょうどで `nil` となりディスクファイルも消去されることを確かめます。
    func testTTLExpirationInvalidatesMemoryAndDiskEntries() async throws {
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)
        let clock = OSAllocatedUnfairLock(initialState: baseDate)
        let ttl: TimeInterval = 600
        let keyMemory = WeatherGridCacheKey(latitudeBucket: 1, longitudeBucket: 1, utcHourBucket: 1)
        let keyDisk = WeatherGridCacheKey(latitudeBucket: 2, longitudeBucket: 2, utcHourBucket: 2)
        let weather = makeWeather()

        let cache = LocalWeatherGridCache(
            cacheDirectory: temporaryDirectory,
            timeToLive: ttl,
            nowProvider: { clock.withLock { $0 } }
        )
        await cache.store(weather, for: keyMemory)
        await cache.store(weather, for: keyDisk)

        clock.withLock { $0 = baseDate.addingTimeInterval(ttl - 1) }
        let beforeExpiry = await cache.weather(for: keyMemory)
        XCTAssertEqual(beforeExpiry, weather)

        clock.withLock { $0 = baseDate.addingTimeInterval(ttl) }
        let expiredMemory = await cache.weather(for: keyMemory)
        XCTAssertNil(expiredMemory)
        XCTAssertFalse(FileManager.default.fileExists(atPath: temporaryDirectory.appendingPathComponent(keyMemory.storageFileName).path))

        let coldReader = LocalWeatherGridCache(
            cacheDirectory: temporaryDirectory,
            timeToLive: ttl,
            nowProvider: { baseDate.addingTimeInterval(ttl) }
        )
        let expiredDisk = await coldReader.weather(for: keyDisk)
        XCTAssertNil(expiredDisk)
        XCTAssertFalse(FileManager.default.fileExists(atPath: temporaryDirectory.appendingPathComponent(keyDisk.storageFileName).path))
    }

    /// 期限切れファイルや破損 JSON ファイルがスイープ処理でディスクから削除されることを検証します。
    ///
    /// 責務: スイープ間隔経過後の保存時に期限切れ・破損 `.json` が除去され、保存対象ファイルは保持されることを確かめます。
    func testSweepRemovesExpiredAndCorruptedFilesAfterCooldown() async throws {
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)
        let clock = OSAllocatedUnfairLock(initialState: baseDate)
        let ttl: TimeInterval = 300
        let cache = LocalWeatherGridCache(
            cacheDirectory: temporaryDirectory,
            timeToLive: ttl,
            nowProvider: { clock.withLock { $0 } }
        )

        let expiredKey = WeatherGridCacheKey(latitudeBucket: 1, longitudeBucket: 2, utcHourBucket: 3)
        let freshKey = WeatherGridCacheKey(latitudeBucket: 4, longitudeBucket: 5, utcHourBucket: 6)
        await cache.store(makeWeather(temperatureCelsius: 10.0), for: expiredKey)

        let corruptedURL = temporaryDirectory.appendingPathComponent("corrupted_entry.json")
        try Data("not-json".utf8).write(to: corruptedURL)

        clock.withLock { $0 = baseDate.addingTimeInterval(100) }
        let withinCooldownKey = WeatherGridCacheKey(latitudeBucket: 7, longitudeBucket: 8, utcHourBucket: 9)
        await cache.store(makeWeather(temperatureCelsius: 15.0), for: withinCooldownKey)
        XCTAssertTrue(FileManager.default.fileExists(atPath: corruptedURL.path))

        clock.withLock { $0 = baseDate.addingTimeInterval(ttl + 1) }
        await cache.store(makeWeather(temperatureCelsius: 25.0), for: freshKey)

        XCTAssertFalse(FileManager.default.fileExists(atPath: temporaryDirectory.appendingPathComponent(expiredKey.storageFileName).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: corruptedURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: temporaryDirectory.appendingPathComponent(freshKey.storageFileName).path))
        let freshLoaded = await cache.weather(for: freshKey)
        XCTAssertEqual(freshLoaded?.temperatureCelsius, 25.0)
    }

    /// 破損 JSON ファイルの読み込み時にクラッシュせず `nil` を返しファイルを削除することを検証します。
    ///
    /// 責務: 壊れたディスクキャッシュを安全にスキップ・排除することを確かめます。
    func testCorruptedDiskFileIsSkippedAndRemoved() async throws {
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
        let key = WeatherGridCacheKey(latitudeBucket: 11, longitudeBucket: 22, utcHourBucket: 33)
        let fileURL = temporaryDirectory.appendingPathComponent(key.storageFileName)
        try Data("{broken-json".utf8).write(to: fileURL)

        let cache = LocalWeatherGridCache(cacheDirectory: temporaryDirectory, timeToLive: 3_600)
        let loaded = await cache.weather(for: key)

        XCTAssertNil(loaded)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }

    /// `clearAll()` でメモリ・ディスク双方のキャッシュが完全に削除されることを検証します。
    ///
    /// 責務: データ消去後に読込が `nil` となりキャッシュディレクトリも消去されること、および空状態での再実行安全性を確かめます。
    func testClearAllRemovesMemoryAndDiskEntries() async {
        let cache = LocalWeatherGridCache(cacheDirectory: temporaryDirectory, timeToLive: 3_600)
        let key = WeatherGridCacheKey(latitudeBucket: 50, longitudeBucket: 60, utcHourBucket: 70)
        await cache.store(makeWeather(), for: key)
        XCTAssertTrue(FileManager.default.fileExists(atPath: temporaryDirectory.path))

        await cache.clearAll()
        let loadedAfterClear = await cache.weather(for: key)
        XCTAssertNil(loadedAfterClear)
        XCTAssertFalse(FileManager.default.fileExists(atPath: temporaryDirectory.path))

        await cache.clearAll()
        XCTAssertFalse(FileManager.default.fileExists(atPath: temporaryDirectory.path))
    }

    /// TTL が 0 以下の場合に保存を行わないことおよび既定キャッシュディレクトリ名を検証します。
    ///
    /// 責務: 無効な TTL 設定時の非保存挙動と `defaultCacheDirectoryURL()` のディレクトリ名を確認します。
    func testZeroTTLDoesNotStoreAndDefaultDirectoryNameMatches() async {
        let cache = LocalWeatherGridCache(cacheDirectory: temporaryDirectory, timeToLive: 0)
        let key = WeatherGridCacheKey(latitudeBucket: 1, longitudeBucket: 1, utcHourBucket: 1)
        await cache.store(makeWeather(), for: key)

        let loaded = await cache.weather(for: key)
        XCTAssertNil(loaded)
        XCTAssertFalse(FileManager.default.fileExists(atPath: temporaryDirectory.path))
        XCTAssertEqual(LocalWeatherGridCache.defaultCacheDirectoryURL().lastPathComponent, LocalWeatherGridCache.defaultDirectoryName)
    }
}
