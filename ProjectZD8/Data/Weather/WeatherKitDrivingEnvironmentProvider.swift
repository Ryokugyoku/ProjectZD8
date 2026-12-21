import CoreLocation
import Foundation
import WeatherKit
import ZD8Domain

/// WeatherKit とローカル格子キャッシュを用いてサンプリング地点列の気象データを取得するプロバイダです。
///
/// `import WeatherKit` はこのファイル内にのみ隔離し、1 リクエストあたり最大 10 点上限を厳守します。
nonisolated struct WeatherKitDrivingEnvironmentProvider: DrivingEnvironmentWeatherProviderPort {
    /// 1 回の取得で許可される最大サンプリング地点数。
    static let maximumPointCount = 10

    /// 1 地点分の時間別気象データを取得する非同期フェッチャー型。
    typealias HourlyWeatherFetcher = @Sendable (
        _ coordinate: GeoCoordinate,
        _ startDate: Date,
        _ endDate: Date,
        _ observedAt: Date
    ) async throws -> LocalWeatherGridCache.CachedWeather

    /// 約 5 km × 1 時間ローカルキャッシュ。
    private let cache: LocalWeatherGridCache
    /// 風向投影ポリシー。
    private let windProjectionPolicy: DrivingEnvironmentWindProjectionPolicy
    /// 実際の時間別気象データ取得処理。
    private let hourlyWeatherFetcher: HourlyWeatherFetcher

    /// 標準の `WeatherService.shared` を使用するプロバイダを生成します。
    ///
    /// 責務: ローカルキャッシュと風向投影ポリシーを結び付け、WeatherKit 時間別クエリ実行経路を構築します。
    /// - Parameters:
    ///   - cache: 約 5 km × 1 時間ローカルキャッシュ。
    ///   - windProjectionPolicy: 風向投影計算ポリシー。
    init(
        cache: LocalWeatherGridCache,
        windProjectionPolicy: DrivingEnvironmentWindProjectionPolicy = .init()
    ) {
        self.init(
            cache: cache,
            windProjectionPolicy: windProjectionPolicy,
            hourlyWeatherFetcher: Self.fetchHourlyWeatherFromService
        )
    }

    /// 取得処理クロージャを差し替え可能なプロバイダを生成します（単体テスト用）。
    ///
    /// 責務: 実通信を行わずにキャッシュ制御・点数上限・風向投影・エラー伝播を検証できる境界を提供します。
    /// - Parameters:
    ///   - cache: 約 5 km × 1 時間ローカルキャッシュ。
    ///   - windProjectionPolicy: 風向投影計算ポリシー。
    ///   - hourlyWeatherFetcher: キャッシュミス時に呼ばれる取得クロージャ。
    init(
        cache: LocalWeatherGridCache,
        windProjectionPolicy: DrivingEnvironmentWindProjectionPolicy = .init(),
        hourlyWeatherFetcher: @escaping HourlyWeatherFetcher
    ) {
        self.cache = cache
        self.windProjectionPolicy = windProjectionPolicy
        self.hourlyWeatherFetcher = hourlyWeatherFetcher
    }

    /// サンプリング地点列に対応する気象観測サンプル列を取得します。
    ///
    /// 責務: 点数制限（1〜10 点）を検証し、キャッシュヒット時は WeatherKit を呼ばず、
    /// 全必須地点が取得できた場合のみ風向投影付きの結果を返します。
    /// - Parameter points: 取得対象のサンプリング地点列（1〜10 点）。
    /// - Returns: 各地点に対応する `DrivingEnvironmentSample` 配列。
    /// - Throws: `DrivingEnvironmentError` または `CancellationError`。
    func fetchWeather(at points: [DrivingEnvironmentSamplePoint]) async throws -> [DrivingEnvironmentSample] {
        guard !points.isEmpty else {
            throw DrivingEnvironmentError.insufficientLocationSamples
        }
        guard points.count <= Self.maximumPointCount else {
            throw DrivingEnvironmentError.weatherFetchFailed
        }

        var samples: [DrivingEnvironmentSample] = []
        samples.reserveCapacity(points.count)
        for point in points {
            try Task.checkCancellation()
            let cached = try await resolveCachedWeather(for: point)
            samples.append(makeSample(for: point, weather: cached))
        }
        return samples
    }

    /// 1 地点分の気象観測値をキャッシュ優先で解決します。
    ///
    /// 責務: キャッシュヒット時は外部通信を行わず即返し、ミス時のみ UTC 1 時間バケットで取得して保存します。
    /// - Parameter point: サンプリング地点。
    /// - Returns: 解決した気象観測値。
    private func resolveCachedWeather(
        for point: DrivingEnvironmentSamplePoint
    ) async throws -> LocalWeatherGridCache.CachedWeather {
        let key = WeatherGridCacheKey(coordinate: point.coordinate, observedAt: point.observedAt)
        if let cached = await cache.weather(for: key) {
            return cached
        }
        let fetched = try await fetchWithMappedError(
            coordinate: point.coordinate,
            startDate: key.utcHourStartDate,
            endDate: key.utcHourEndDate,
            observedAt: point.observedAt
        )
        try Task.checkCancellation()
        await cache.store(fetched, for: key)
        return fetched
    }

    /// フェッチャーを実行し、失敗をドメインエラーへ変換します。
    ///
    /// 責務: `CancellationError` を透過し、通信不能・権限拒否・その他失敗を適切な `DrivingEnvironmentError` へ写像します。
    /// - Parameters:
    ///   - coordinate: 対象座標。
    ///   - startDate: UTC 1 時間バケット開始時刻。
    ///   - endDate: UTC 1 時間バケット終了時刻。
    ///   - observedAt: 実際の走行観測時刻。
    /// - Returns: 取得した気象観測値。
    private func fetchWithMappedError(
        coordinate: GeoCoordinate,
        startDate: Date,
        endDate: Date,
        observedAt: Date
    ) async throws -> LocalWeatherGridCache.CachedWeather {
        do {
            return try await hourlyWeatherFetcher(coordinate, startDate, endDate, observedAt)
        } catch {
            throw Self.mapFetchError(error)
        }
    }

    /// サンプリング地点と気象観測値から風向投影済みの環境サンプルを生成します。
    ///
    /// 責務: 地点ごとの進行方位に基づいて向かい風／横風投影を算出し、`DrivingEnvironmentSample` を組み立てます。
    /// - Parameters:
    ///   - point: サンプリング地点。
    ///   - weather: 気象観測値。
    /// - Returns: 構築した環境サンプル。
    private func makeSample(
        for point: DrivingEnvironmentSamplePoint,
        weather: LocalWeatherGridCache.CachedWeather
    ) -> DrivingEnvironmentSample {
        let projection = windProjectionPolicy.project(
            headingDegrees: point.headingDegrees,
            windSpeedMetersPerSecond: weather.windSpeedMetersPerSecond,
            windDirectionDegrees: weather.windDirectionDegrees
        )
        return DrivingEnvironmentSample(
            sequence: point.sequence,
            coordinate: point.coordinate,
            observedAt: point.observedAt,
            distanceFromStartMeters: point.distanceFromStartMeters,
            headingDegrees: point.headingDegrees,
            temperatureCelsius: weather.temperatureCelsius,
            humidityRatio: weather.humidityRatio,
            pressureHectopascals: weather.pressureHectopascals,
            precipitationIntensityMillimetersPerHour: weather.precipitationIntensityMillimetersPerHour,
            windSpeedMetersPerSecond: weather.windSpeedMetersPerSecond,
            windDirectionDegrees: weather.windDirectionDegrees,
            conditionCode: weather.conditionCode,
            symbolName: weather.symbolName,
            windProjection: projection
        )
    }

    /// `WeatherService.shared` から UTC 1 時間バケット範囲の時間別予報を取得して変換します。
    ///
    /// 責務: `[startDate, endDate)` の `.hourly` クエリを発行し、最も近い時刻の `HourWeather` を抽出します。
    /// - Parameters:
    ///   - coordinate: 対象座標。
    ///   - startDate: バケット開始時刻。
    ///   - endDate: バケット終了時刻（`startDate < endDate`）。
    ///   - observedAt: 実際の走行観測時刻。
    /// - Returns: 抽出した気象観測値。
    private static func fetchHourlyWeatherFromService(
        coordinate: GeoCoordinate,
        startDate: Date,
        endDate: Date,
        observedAt: Date
    ) async throws -> LocalWeatherGridCache.CachedWeather {
        let queryStart = startDate
        let queryEnd = endDate > startDate ? endDate : startDate.addingTimeInterval(WeatherGridCacheKey.bucketDurationSeconds)
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let forecast = try await WeatherService.shared.weather(
            for: location,
            including: .hourly(startDate: queryStart, endDate: queryEnd)
        )
        guard let nearestHour = selectNearestHour(from: forecast.forecast, to: observedAt) else {
            throw DrivingEnvironmentError.weatherFetchFailed
        }
        return makeCachedWeather(from: nearestHour)
    }

    /// `HourWeather` 配列から対象観測時刻に最も近い要素を選びます。
    ///
    /// 責務: 時間別データ列が空の場合は `nil` を返し、それ以外は時刻差最小の要素を選択します。
    /// - Parameters:
    ///   - hours: WeatherKit が返した時間別気象配列。
    ///   - targetDate: 対象の観測時刻。
    /// - Returns: 最も時刻が近い `HourWeather`。空配列なら `nil`。
    static func selectNearestHour(from hours: [HourWeather], to targetDate: Date) -> HourWeather? {
        hours.min { lhs, rhs in
            abs(lhs.date.timeIntervalSince(targetDate)) < abs(rhs.date.timeIntervalSince(targetDate))
        }
    }

    /// `HourWeather` をキャッシュ用の純粋値オブジェクトへ変換します。
    ///
    /// 責務: 各物理単位を SI／規約単位（°C, hPa, mm/h, m/s, 0..<360°）へ換算し、非有限値を除去します。
    /// - Parameter hour: WeatherKit の時間別気象。
    /// - Returns: キャッシュ保存可能な気象観測値。
    static func makeCachedWeather(from hour: HourWeather) -> LocalWeatherGridCache.CachedWeather {
        let tempCelsius = finiteOrNil(hour.temperature.converted(to: .celsius).value)
        let humidity = finiteOrNil(hour.humidity)
        let pressure = finiteOrNil(hour.pressure.converted(to: .hectopascals).value)
        let precipitation = finiteOrNil(hour.precipitationAmount.converted(to: .millimeters).value)
        let windSpeed = finiteOrNil(hour.wind.speed.converted(to: .metersPerSecond).value)
        let windDirection = normalizedAngleDegrees(hour.wind.direction.converted(to: .degrees).value)
        return LocalWeatherGridCache.CachedWeather(
            temperatureCelsius: tempCelsius,
            humidityRatio: humidity,
            pressureHectopascals: pressure,
            precipitationIntensityMillimetersPerHour: precipitation,
            windSpeedMetersPerSecond: windSpeed,
            windDirectionDegrees: windDirection,
            conditionCode: hour.condition.rawValue,
            symbolName: hour.symbolName
        )
    }

    /// 発生したエラーを `DrivingEnvironmentError` へ写像します。
    ///
    /// 責務: キャンセルと既に変換済みのドメインエラーをそのまま通し、オフライン／権限制限と一般失敗を区別します。
    /// - Parameter error: 捕捉したエラー。
    /// - Returns: 呼び出し元へ送出するエラー。
    static func mapFetchError(_ error: any Error) -> any Error {
        if error is CancellationError || error is DrivingEnvironmentError {
            return error
        }
        if let weatherError = error as? WeatherError, weatherError == .permissionDenied {
            return DrivingEnvironmentError.weatherProviderUnavailable
        }
        if let urlError = error as? URLError, isOfflineURLError(urlError) {
            return DrivingEnvironmentError.weatherProviderUnavailable
        }
        return DrivingEnvironmentError.weatherFetchFailed
    }

    /// ネットワーク未接続・通信不可に分類される `URLError` かを判定します。
    ///
    /// 責務: オフラインや通信制限に起因する URL エラーコードを切り分けます。
    /// - Parameter error: 判定対象の `URLError`。
    /// - Returns: オフライン／プロバイダ到達不能系なら `true`。
    private static func isOfflineURLError(_ error: URLError) -> Bool {
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
            return true
        default:
            return false
        }
    }

    /// 有限な `Double` のみを通過させます。
    ///
    /// 責務: `NaN` や無限大を `nil` として弾きます。
    /// - Parameter value: 検査対象の値。
    /// - Returns: 有限であればその値、非有限であれば `nil`。
    private static func finiteOrNil(_ value: Double) -> Double? {
        value.isFinite ? value : nil
    }

    /// 方位角を `0.0..<360.0` の範囲へ正規化します。
    ///
    /// 責務: 360° や負値を含む角度を風向投影ポリシーが受け付ける `0..<360` へ丸めます。
    /// - Parameter rawDegrees: 正規化前の角度（度）。
    /// - Returns: `0..<360` の有効角度。非有限時は `nil`。
    private static func normalizedAngleDegrees(_ rawDegrees: Double) -> Double? {
        guard rawDegrees.isFinite else { return nil }
        let remainder = rawDegrees.truncatingRemainder(dividingBy: 360.0)
        let positive = remainder < 0 ? remainder + 360.0 : remainder
        return positive >= 360.0 ? 0.0 : positive
    }
}
