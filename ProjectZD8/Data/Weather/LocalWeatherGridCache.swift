import Foundation
import OSLog

/// 約 5 km × 1 時間格子単位の気象観測値をメモリとディスクに保持するローカルキャッシュです。
actor LocalWeatherGridCache {
    /// 格子単位でキャッシュする WeatherKit 由来の気象観測値です。
    nonisolated struct CachedWeather: Equatable, Codable, Sendable {
        /// 外気温（°C）。
        let temperatureCelsius: Double?
        /// 相対湿度（0...1）。
        let humidityRatio: Double?
        /// 気圧（hPa）。
        let pressureHectopascals: Double?
        /// 降水強度相当（mm/h）。
        let precipitationIntensityMillimetersPerHour: Double?
        /// 風速（m/s）。
        let windSpeedMetersPerSecond: Double?
        /// 風向（風が吹いてくる方位・度、0..<360）。
        let windDirectionDegrees: Double?
        /// 天気状態識別子。
        let conditionCode: String?
        /// SF Symbols 名。
        let symbolName: String?

        /// キャッシュ用の気象観測値を生成します。
        ///
        /// 責務: 進行方位や連番に依存しない純粋な気象観測項目を保持します。
        init(
            temperatureCelsius: Double?,
            humidityRatio: Double?,
            pressureHectopascals: Double?,
            precipitationIntensityMillimetersPerHour: Double?,
            windSpeedMetersPerSecond: Double?,
            windDirectionDegrees: Double?,
            conditionCode: String?,
            symbolName: String?
        ) {
            self.temperatureCelsius = temperatureCelsius
            self.humidityRatio = humidityRatio
            self.pressureHectopascals = pressureHectopascals
            self.precipitationIntensityMillimetersPerHour = precipitationIntensityMillimetersPerHour
            self.windSpeedMetersPerSecond = windSpeedMetersPerSecond
            self.windDirectionDegrees = windDirectionDegrees
            self.conditionCode = conditionCode
            self.symbolName = symbolName
        }
    }

    /// ディスクおよびメモリ上で保持する TTL 付きレコードです。
    private struct CacheEnvelope: Codable, Sendable {
        /// キャッシュへ保存された時刻。
        let cachedAt: Date
        /// 気象観測値。
        let weather: CachedWeather
    }

    /// 既定のキャッシュ保存ディレクトリ名。
    static let defaultDirectoryName = "DrivingEnvironmentWeatherCache"
    /// 既定の有効期限（6 時間）。
    static let defaultTimeToLiveSeconds: TimeInterval = 6 * 3_600.0
    /// メモリ辞書へ保持する最大エントリ数。
    private static let maximumMemoryEntryCount = 512
    /// ディスク期限切れスイープの最小実行間隔（秒）。
    private static let maximumSweepIntervalSeconds: TimeInterval = 300.0

    /// キャッシュ操作診断用ロガー。
    private static let logger = Logger(subsystem: DiagnosticsLogSubsystem.identifier, category: "DrivingEnvironmentWeatherCache")

    /// ディスクキャッシュのルートディレクトリ URL。
    let cacheDirectory: URL
    /// エントリの有効期限（秒）。
    let timeToLive: TimeInterval
    /// 現在時刻を返すクロージャ（テスト差し替え用）。
    private let nowProvider: @Sendable () -> Date
    /// インメモリキャッシュ辞書。
    private var memoryEntries: [WeatherGridCacheKey: CacheEnvelope] = [:]
    /// 最後に期限切れディスクスイープを実行した時刻。
    private var lastSweepAt: Date?
    /// JSON エンコーダ。
    private let encoder = JSONEncoder()
    /// JSON デコーダ。
    private let decoder = JSONDecoder()

    /// ローカル気象格子キャッシュを初期化します。
    ///
    /// 責務: メモリ辞書とディスク保存先ディレクトリおよび TTL を設定します。
    /// - Parameters:
    ///   - cacheDirectory: ディスクキャッシュ保存先ディレクトリ。未指定時は `Library/Caches/DrivingEnvironmentWeatherCache/`。
    ///   - timeToLive: キャッシュ有効期限（秒）。
    ///   - nowProvider: 現在時刻の供給クロージャ。
    init(
        cacheDirectory: URL = LocalWeatherGridCache.defaultCacheDirectoryURL(),
        timeToLive: TimeInterval = LocalWeatherGridCache.defaultTimeToLiveSeconds,
        nowProvider: @escaping @Sendable () -> Date = Date.init
    ) {
        self.cacheDirectory = cacheDirectory
        self.timeToLive = timeToLive
        self.nowProvider = nowProvider
    }

    /// 既定のディスクキャッシュ保存先ディレクトリ URL を返します。
    ///
    /// 責務: システムの Caches ディレクトリ配下に `DrivingEnvironmentWeatherCache` のパスを構築します。
    /// - Returns: 既定キャッシュディレクトリの URL。
    static func defaultCacheDirectoryURL() -> URL {
        let baseURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return baseURL.appendingPathComponent(defaultDirectoryName, isDirectory: true)
    }

    /// 指定キーの有効なキャッシュ済み気象観測値を返します。
    ///
    /// 責務: メモリ辞書・ディスクの順に参照し、TTL 内であれば返却し、期限切れ・破損エントリは削除します。
    /// - Parameter key: 空間格子×UTC 1 時間バケットキー。
    /// - Returns: 有効期限内の気象観測値。未保存または期限切れ時は `nil`。
    func weather(for key: WeatherGridCacheKey) -> CachedWeather? {
        let now = nowProvider()
        if let memoryEnvelope = memoryEntries[key] {
            if isValid(memoryEnvelope, at: now) {
                return memoryEnvelope.weather
            }
            evictEntry(for: key)
            return nil
        }
        return loadFromDiskIfValid(for: key, at: now)
    }

    /// 指定キーの気象観測値をメモリとディスクへ保存します。
    ///
    /// 責務: 取得した気象観測値を現在時刻付きでメモリ辞書とディスクキャッシュへ永続化します。
    /// - Parameters:
    ///   - weather: 保存する気象観測値。
    ///   - key: 空間格子×UTC 1 時間バケットキー。
    func store(_ weather: CachedWeather, for key: WeatherGridCacheKey) {
        guard timeToLive > 0 else { return }
        let now = nowProvider()
        let envelope = CacheEnvelope(cachedAt: now, weather: weather)
        setMemoryEnvelope(envelope, for: key)
        writeEnvelopeToDisk(envelope, for: key)
        sweepExpiredEntriesIfNeeded(at: now, excludingFileName: key.storageFileName)
    }

    /// メモリとディスクに保持しているすべてのキャッシュを削除します。
    ///
    /// 責務: アカウント削除やログアウト時にローカル気象格子キャッシュを完全に消去します。
    func clearAll() {
        memoryEntries.removeAll()
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: cacheDirectory.path) else { return }
        do {
            try fileManager.removeItem(at: cacheDirectory)
        } catch {
            Self.logger.error("ローカル気象キャッシュディレクトリの削除に失敗しました: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// エンベロープが TTL 有効期限内かを判定します。
    ///
    /// 責務: TTL が正であり、経過時間が TTL 未満かつ未来時刻ずれが過剰でないかを検証します。
    /// - Parameters:
    ///   - envelope: 検証対象のキャッシュエンベロープ。
    ///   - now: 判定基準となる現在時刻。
    /// - Returns: 有効期限内なら `true`。
    private func isValid(_ envelope: CacheEnvelope, at now: Date) -> Bool {
        guard timeToLive > 0 else { return false }
        let elapsed = now.timeIntervalSince(envelope.cachedAt)
        return elapsed >= 0 && elapsed < timeToLive
    }

    /// メモリ辞書へ上限管理付きでエンベロープを格納します。
    ///
    /// 責務: メモリ保持上限を超える場合に最古のエントリを退避してから新しい値を格納します。
    /// - Parameters:
    ///   - envelope: 保存するエンベロープ。
    ///   - key: 対象キー。
    private func setMemoryEnvelope(_ envelope: CacheEnvelope, for key: WeatherGridCacheKey) {
        if memoryEntries.count >= Self.maximumMemoryEntryCount,
           memoryEntries[key] == nil,
           let oldestKey = memoryEntries.min(by: { $0.value.cachedAt < $1.value.cachedAt })?.key {
            memoryEntries.removeValue(forKey: oldestKey)
        }
        memoryEntries[key] = envelope
    }

    /// ディスクキャッシュからエンベロープを読み込み、有効期限内ならメモリへ昇格して返します。
    ///
    /// 責務: ディスクファイルの読込・復号・TTL 判定を行い、破損または期限切れファイルを掃除します。
    /// - Parameters:
    ///   - key: 対象キー。
    ///   - now: 判定基準の現在時刻。
    /// - Returns: 有効な気象観測値。無ければ `nil`。
    private func loadFromDiskIfValid(for key: WeatherGridCacheKey, at now: Date) -> CachedWeather? {
        let url = fileURL(for: key)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            let data = try Data(contentsOf: url)
            let envelope = try decoder.decode(CacheEnvelope.self, from: data)
            guard isValid(envelope, at: now) else {
                evictEntry(for: key)
                return nil
            }
            setMemoryEnvelope(envelope, for: key)
            return envelope.weather
        } catch {
            evictEntry(for: key)
            return nil
        }
    }

    /// 指定キーのエントリをメモリ辞書とディスク双方から削除します。
    ///
    /// 責務: 期限切れまたは破損したキャッシュエントリを確実に除去します。
    /// - Parameter key: 削除対象キー。
    private func evictEntry(for key: WeatherGridCacheKey) {
        memoryEntries.removeValue(forKey: key)
        let url = fileURL(for: key)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// エンベロープを JSON ファイルとしてディスクへ原子的に書き込みます。
    ///
    /// 責務: キャッシュディレクトリを用意し、対象キーのファイルを安全に保存します。
    /// - Parameters:
    ///   - envelope: 保存するエンベロープ。
    ///   - key: 対象キー。
    private func writeEnvelopeToDisk(_ envelope: CacheEnvelope, for key: WeatherGridCacheKey) {
        let fileManager = FileManager.default
        do {
            if !fileManager.fileExists(atPath: cacheDirectory.path) {
                try fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            }
            let data = try encoder.encode(envelope)
            try data.write(to: fileURL(for: key), options: .atomic)
        } catch {
            Self.logger.error("ローカル気象キャッシュの書込に失敗しました: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// 期限切れのディスク JSON ファイルおよびメモリエントリを軽量スイープで削除します。
    ///
    /// 責務: 前回スイープからの経過時間が閾値以上または初回保存時のみディレクトリ内の `.json` を点検し、`expiresAt <= now`（`!isValid`）および破損ファイルを除去します。
    /// - Parameters:
    ///   - now: 判定基準となる現在時刻。
    ///   - excludingFileName: 今保存したばかりのファイル名（スキップ対象）。
    private func sweepExpiredEntriesIfNeeded(at now: Date, excludingFileName: String) {
        let sweepCooldown = min(timeToLive, Self.maximumSweepIntervalSeconds)
        if let lastSweepAt, now.timeIntervalSince(lastSweepAt) >= 0, now.timeIntervalSince(lastSweepAt) < sweepCooldown {
            return
        }
        lastSweepAt = now
        memoryEntries = memoryEntries.filter { isValid($0.value, at: now) }
        let fileManager = FileManager.default
        guard let urls = try? fileManager.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return
        }
        for url in urls where url.pathExtension == "json" && url.lastPathComponent != excludingFileName {
            removeIfExpiredOrCorrupted(at: url, now: now, fileManager: fileManager)
        }
    }

    /// 指定ディスクファイルが期限切れまたはデコード不能な場合に削除します。
    ///
    /// 責務: TTL 超過または破損した単一 JSON ファイルを安全に除去します。
    private func removeIfExpiredOrCorrupted(at url: URL, now: Date, fileManager: FileManager) {
        guard let data = try? Data(contentsOf: url),
              let envelope = try? decoder.decode(CacheEnvelope.self, from: data),
              isValid(envelope, at: now)
        else {
            try? fileManager.removeItem(at: url)
            return
        }
    }

    /// 指定キーに対応するディスクファイル URL を返します。
    ///
    /// 責務: `cacheDirectory` 配下のファイルパスを構築します。
    /// - Parameter key: 対象キー。
    /// - Returns: ディスクファイル URL。
    private func fileURL(for key: WeatherGridCacheKey) -> URL {
        cacheDirectory.appendingPathComponent(key.storageFileName, isDirectory: false)
    }
}
