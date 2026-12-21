import os
import WeatherKit
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `WeatherKitDrivingEnvironmentProvider` の点数制限・キャッシュ連携・エラー変換・風向投影統合を検証します。
final class WeatherKitDrivingEnvironmentProviderTests: XCTestCase {
    /// フェッチャー呼び出し引数の記録用レコードです。
    private nonisolated struct FetchCall: Equatable, Sendable {
        let coordinate: GeoCoordinate
        let startDate: Date
        let endDate: Date
        let observedAt: Date
    }

    /// テスト用エラー型です。
    private nonisolated struct StubFailure: Error {}

    private var temporaryDirectory: URL!
    private let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

    override func setUp() async throws {
        try await super.setUp()
        temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WeatherKitProviderTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() async throws {
        if let temporaryDirectory, FileManager.default.fileExists(atPath: temporaryDirectory.path) {
            try? FileManager.default.removeItem(at: temporaryDirectory)
        }
        temporaryDirectory = nil
        try await super.tearDown()
    }

    /// テスト用の `DrivingEnvironmentSamplePoint` を生成します。
    ///
    /// 責務: 連番・座標・観測時刻・進行方位を指定したサンプリング地点を構築します。
    private func makePoint(
        sequence: Int = 0,
        latitude: Double = 35.015,
        longitude: Double = 139.00,
        secondsOffset: TimeInterval = 0,
        headingDegrees: Double? = 90.0
    ) throws -> DrivingEnvironmentSamplePoint {
        let coordinate = try XCTUnwrap(GeoCoordinate(latitude: latitude, longitude: longitude))
        return DrivingEnvironmentSamplePoint(
            sequence: sequence,
            coordinate: coordinate,
            observedAt: baseDate.addingTimeInterval(secondsOffset),
            distanceFromStartMeters: Double(sequence) * 5_000.0,
            headingDegrees: headingDegrees
        )
    }

    /// テスト用の `CachedWeather` を生成します。
    ///
    /// 責務: 気象値および風向投影検証に必要なキャッシュ済み気象観測値を構築します。
    private func makeCachedWeather(
        temperatureCelsius: Double? = 20.0,
        windSpeedMetersPerSecond: Double? = 10.0,
        windDirectionDegrees: Double? = 90.0
    ) -> LocalWeatherGridCache.CachedWeather {
        LocalWeatherGridCache.CachedWeather(
            temperatureCelsius: temperatureCelsius,
            humidityRatio: 0.5,
            pressureHectopascals: 1012.5,
            precipitationIntensityMillimetersPerHour: 1.2,
            windSpeedMetersPerSecond: windSpeedMetersPerSecond,
            windDirectionDegrees: windDirectionDegrees,
            conditionCode: "rain",
            symbolName: "cloud.rain"
        )
    }

    /// 空の地点配列に対して `.insufficientLocationSamples` を送出することを検証します。
    ///
    /// 責務: 0 点入力でフェッチャーを呼ばず失敗することを確かめます。
    func testEmptyPointsThrowsInsufficientLocationSamplesWithoutCallingFetcher() async {
        let cache = LocalWeatherGridCache(cacheDirectory: temporaryDirectory)
        let calls = OSAllocatedUnfairLock(initialState: [FetchCall]())
        let provider = WeatherKitDrivingEnvironmentProvider(cache: cache) { coord, start, end, observedAt in
            calls.withLock { $0.append(FetchCall(coordinate: coord, startDate: start, endDate: end, observedAt: observedAt)) }
            return LocalWeatherGridCache.CachedWeather(
                temperatureCelsius: 20, humidityRatio: 0.5, pressureHectopascals: 1013,
                precipitationIntensityMillimetersPerHour: 0, windSpeedMetersPerSecond: 0,
                windDirectionDegrees: 0, conditionCode: "clear", symbolName: "sun.max"
            )
        }

        do {
            _ = try await provider.fetchWeather(at: [])
            XCTFail("空入力でエラーが送出されませんでした")
        } catch let error as DrivingEnvironmentError {
            XCTAssertEqual(error, .insufficientLocationSamples)
        } catch {
            XCTFail("想定外のエラー型: \(error)")
        }
        XCTAssertTrue(calls.withLock { $0.isEmpty })
    }

    /// 10 点を超える地点配列に対して `.weatherFetchFailed` を送出することを検証します。
    ///
    /// 責務: 11 点入力でフェッチャーを呼ばず上限エラーになることと、10 点ちょうどは成功することを確かめます。
    func testTenPointUpperBoundEnforcement() async throws {
        let cache = LocalWeatherGridCache(cacheDirectory: temporaryDirectory)
        let callCount = OSAllocatedUnfairLock(initialState: 0)
        let weather = makeCachedWeather()
        let provider = WeatherKitDrivingEnvironmentProvider(cache: cache) { _, _, _, _ in
            callCount.withLock { $0 += 1 }
            return weather
        }

        let elevenPoints = try (0..<11).map { try makePoint(sequence: $0, latitude: 35.015 + Double($0) * 0.1) }
        do {
            _ = try await provider.fetchWeather(at: elevenPoints)
            XCTFail("11 点入力でエラーが送出されませんでした")
        } catch let error as DrivingEnvironmentError {
            XCTAssertEqual(error, .weatherFetchFailed)
        }
        XCTAssertEqual(callCount.withLock { $0 }, 0)

        let tenPoints = Array(elevenPoints.prefix(10))
        let result = try await provider.fetchWeather(at: tenPoints)
        XCTAssertEqual(result.count, 10)
        XCTAssertEqual(callCount.withLock { $0 }, 10)
    }

    /// キャッシュヒット時にフェッチャーを呼ばず、同一格子・同時間帯の重複点もキャッシュ共有することを検証します。
    ///
    /// 責務: 事前キャッシュ済み地点のフェッチャー非呼出、および同一リクエスト内 2 点目のキャッシュヒットを確かめます。
    func testCacheHitSkipsFetcherAndReusesWithinSameGridBucket() async throws {
        let cache = LocalWeatherGridCache(cacheDirectory: temporaryDirectory, nowProvider: { [baseDate] in baseDate })
        let cachedPoint = try makePoint(sequence: 0, latitude: 35.015, longitude: 139.00, secondsOffset: 60)
        let preStoredKey = WeatherGridCacheKey(coordinate: cachedPoint.coordinate, observedAt: cachedPoint.observedAt)
        let preStoredWeather = makeCachedWeather(temperatureCelsius: 15.0)
        await cache.store(preStoredWeather, for: preStoredKey)

        let freshPointA = try makePoint(sequence: 1, latitude: 36.015, longitude: 139.00, secondsOffset: 100)
        let freshPointB = try makePoint(sequence: 2, latitude: 36.030, longitude: 139.01, secondsOffset: 200)
        let fetchedWeather = makeCachedWeather(temperatureCelsius: 25.0)
        let calls = OSAllocatedUnfairLock(initialState: [FetchCall]())

        let provider = WeatherKitDrivingEnvironmentProvider(cache: cache) { coord, start, end, observedAt in
            calls.withLock { $0.append(FetchCall(coordinate: coord, startDate: start, endDate: end, observedAt: observedAt)) }
            return fetchedWeather
        }

        let samples = try await provider.fetchWeather(at: [cachedPoint, freshPointA, freshPointB])
        XCTAssertEqual(samples.count, 3)
        XCTAssertEqual(samples[0].temperatureCelsius, 15.0)
        XCTAssertEqual(samples[1].temperatureCelsius, 25.0)
        XCTAssertEqual(samples[2].temperatureCelsius, 25.0)

        let recordedCalls = calls.withLock { $0 }
        XCTAssertEqual(recordedCalls.count, 1)
        XCTAssertEqual(recordedCalls[0].coordinate, freshPointA.coordinate)
    }

    /// キャッシュミス時に UTC 1 時間バケット範囲でフェッチャーが呼ばれ、取得結果がキャッシュへ保存されることを検証します。
    ///
    /// 責務: `utcHourStartDate` / `utcHourEndDate` 引数とキャッシュ永続化（再実行時の非呼出）を確かめます。
    func testCacheMissQueriesUTCHourRangeAndPersistsResult() async throws {
        let now = baseDate
        let cache = LocalWeatherGridCache(cacheDirectory: temporaryDirectory, nowProvider: { now })
        let point = try makePoint(sequence: 0, latitude: 35.5, longitude: 139.5, secondsOffset: 1_234)
        let expectedKey = WeatherGridCacheKey(coordinate: point.coordinate, observedAt: point.observedAt)
        let expectedWeather = makeCachedWeather(temperatureCelsius: 28.4)
        let calls = OSAllocatedUnfairLock(initialState: [FetchCall]())

        let provider = WeatherKitDrivingEnvironmentProvider(cache: cache) { coord, start, end, observedAt in
            calls.withLock { $0.append(FetchCall(coordinate: coord, startDate: start, endDate: end, observedAt: observedAt)) }
            return expectedWeather
        }

        let samples = try await provider.fetchWeather(at: [point])
        XCTAssertEqual(samples.count, 1)
        let recorded = try XCTUnwrap(calls.withLock { $0.first })
        XCTAssertEqual(recorded.startDate, expectedKey.utcHourStartDate)
        XCTAssertEqual(recorded.endDate, expectedKey.utcHourEndDate)
        XCTAssertEqual(recorded.endDate.timeIntervalSince(recorded.startDate), 3_600.0, accuracy: 1e-9)
        XCTAssertEqual(recorded.observedAt, point.observedAt)

        let cachedAfter = await cache.weather(for: expectedKey)
        XCTAssertEqual(cachedAfter, expectedWeather)
    }

    /// `CancellationError` およびタスクキャンセルを握りつぶさず伝播することを検証します。
    ///
    /// 責務: キャンセルが `.weatherFetchFailed` 等へ変換されず `CancellationError` として送出されることを確かめます。
    func testPropagatesCancellationErrorWithoutSwallowing() async throws {
        let cache = LocalWeatherGridCache(cacheDirectory: temporaryDirectory)
        let point = try makePoint()

        let throwingProvider = WeatherKitDrivingEnvironmentProvider(cache: cache) { _, _, _, _ in
            throw CancellationError()
        }
        do {
            _ = try await throwingProvider.fetchWeather(at: [point])
            XCTFail("CancellationError が伝播しませんでした")
        } catch is CancellationError {
            // 期待どおり
        } catch {
            XCTFail("CancellationError 以外のエラーに変換されました: \(error)")
        }

        let (gateStream, gateContinuation) = AsyncStream<Void>.makeStream()
        let preCancelledTask = Task {
            for await _ in gateStream { break }
            let provider = WeatherKitDrivingEnvironmentProvider(cache: cache) { _, _, _, _ in
                XCTFail("事前キャンセル済みタスクで fetcher が呼ばれてはなりません")
                return LocalWeatherGridCache.CachedWeather(
                    temperatureCelsius: nil, humidityRatio: nil, pressureHectopascals: nil,
                    precipitationIntensityMillimetersPerHour: nil, windSpeedMetersPerSecond: nil,
                    windDirectionDegrees: nil, conditionCode: nil, symbolName: nil
                )
            }
            return try await provider.fetchWeather(at: [point])
        }
        preCancelledTask.cancel()
        gateContinuation.finish()
        do {
            _ = try await preCancelledTask.value
            XCTFail("キャンセル済みタスクが成功しました")
        } catch is CancellationError {
            // 期待どおり
        }
    }

    /// フェッチャーの各種失敗を適切な `DrivingEnvironmentError` へ変換し無風・晴れ等へ潰さないことを検証します。
    ///
    /// 責務: 権限拒否・オフライン系 `URLError` を `.weatherProviderUnavailable`、その他失敗を `.weatherFetchFailed` へ写像することを確かめます。
    func testMapsFetcherErrorsToDrivingEnvironmentError() async throws {
        try await assertMappedError(WeatherError.permissionDenied, expected: .weatherProviderUnavailable)
        try await assertMappedError(URLError(.notConnectedToInternet), expected: .weatherProviderUnavailable)
        try await assertMappedError(URLError(.networkConnectionLost), expected: .weatherProviderUnavailable)
        try await assertMappedError(URLError(.dataNotAllowed), expected: .weatherProviderUnavailable)
        try await assertMappedError(URLError(.internationalRoamingOff), expected: .weatherProviderUnavailable)

        try await assertMappedError(WeatherError.unknown, expected: .weatherFetchFailed)
        try await assertMappedError(URLError(.timedOut), expected: .weatherFetchFailed)
        try await assertMappedError(StubFailure(), expected: .weatherFetchFailed)
        try await assertMappedError(DrivingEnvironmentError.invalidSession, expected: .invalidSession)
    }

    /// 風向投影統合と進行方位または風データ欠損時の `nil` 維持を検証します。
    ///
    /// 責務: 進行方位 90°・風向 180°・風速 10 m/s で右横風 10 m/s が投影され、方位欠損時は `windProjection == nil` となることを確かめます。
    func testIntegratesWindProjectionAndPreservesNilWhenHeadingOrWindMissing() async throws {
        let cache = LocalWeatherGridCache(cacheDirectory: temporaryDirectory, nowProvider: { [baseDate] in baseDate })
        let pointWithHeading = try makePoint(sequence: 0, latitude: 35.0, longitude: 139.0, headingDegrees: 90.0)
        let pointWithoutHeading = try makePoint(sequence: 1, latitude: 36.0, longitude: 139.0, headingDegrees: nil)
        let pointWithMissingWind = try makePoint(sequence: 2, latitude: 37.0, longitude: 139.0, headingDegrees: 45.0)

        let windyWeather = makeCachedWeather(temperatureCelsius: 18.0, windSpeedMetersPerSecond: 10.0, windDirectionDegrees: 180.0)
        let calmMissingWindWeather = makeCachedWeather(temperatureCelsius: 12.0, windSpeedMetersPerSecond: nil, windDirectionDegrees: 180.0)

        let provider = WeatherKitDrivingEnvironmentProvider(cache: cache) { coord, _, _, _ in
            coord.latitude >= 36.5 ? calmMissingWindWeather : windyWeather
        }

        let samples = try await provider.fetchWeather(at: [pointWithHeading, pointWithoutHeading, pointWithMissingWind])
        XCTAssertEqual(samples.count, 3)

        let firstProjection = try XCTUnwrap(samples[0].windProjection)
        XCTAssertEqual(firstProjection.headwindMetersPerSecond, 0.0, accuracy: 1e-9)
        XCTAssertEqual(firstProjection.crosswindMetersPerSecond, 10.0, accuracy: 1e-9)
        XCTAssertEqual(firstProjection.relativeAngleDegrees, 90.0, accuracy: 1e-9)
        XCTAssertEqual(samples[0].conditionCode, "rain")
        XCTAssertEqual(samples[0].symbolName, "cloud.rain")
        XCTAssertEqual(samples[0].pressureHectopascals, 1012.5)
        XCTAssertEqual(samples[0].humidityRatio, 0.5)
        XCTAssertEqual(samples[0].precipitationIntensityMillimetersPerHour, 1.2)

        XCTAssertNil(samples[1].windProjection)
        XCTAssertEqual(samples[1].temperatureCelsius, 18.0)

        XCTAssertNil(samples[2].windProjection)
        XCTAssertEqual(samples[2].temperatureCelsius, 12.0)
    }

    /// `selectNearestHour(from:to:)` が空配列に対して `nil` を返すことを検証します。
    ///
    /// 責務: 時間別予報が空のときにクラッシュせず `nil` を返すことを確かめます。
    func testSelectNearestHourReturnsNilForEmptyArray() {
        XCTAssertNil(WeatherKitDrivingEnvironmentProvider.selectNearestHour(from: [], to: baseDate))
    }

    /// フェッチャーが指定エラーを送出した場合に期待する `DrivingEnvironmentError` へ変換されることを検証します。
    ///
    /// 責務: 単一エラー変換ケースの検証を共通化し、非キャッシュ保存とエラー種別の一致を確かめます。
    private func assertMappedError(_ thrownError: any Error, expected: DrivingEnvironmentError) async throws {
        let dir = temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let cache = LocalWeatherGridCache(cacheDirectory: dir)
        let point = try makePoint()
        let provider = WeatherKitDrivingEnvironmentProvider(cache: cache) { _, _, _, _ in
            throw thrownError
        }

        do {
            _ = try await provider.fetchWeather(at: [point])
            XCTFail("エラー \(thrownError) が握りつぶされました")
        } catch let error as DrivingEnvironmentError {
            XCTAssertEqual(error, expected)
        } catch {
            XCTFail("期待しないエラー型: \(error)")
        }
        let key = WeatherGridCacheKey(coordinate: point.coordinate, observedAt: point.observedAt)
        let stored = await cache.weather(for: key)
        XCTAssertNil(stored)
    }
}
