import Foundation
import ZD8Domain

/// 約 5 km 四方の空間格子と UTC 1 時間バケットで気象キャッシュを一意に識別するキーです。
nonisolated struct WeatherGridCacheKey: Hashable, Codable, Sendable {
    /// 緯度方向の量子化ステップ（度）。約 5 km（1° ≒ 111.32 km）に相当します。
    static let latitudeGridStepDegrees = 0.045
    /// 高緯度で経度ステップが発散しないようにするための `cos(lat)` 下限クランプ値です。
    static let minimumCosineClamp = 0.1
    /// 1 時間バケットの長さ（秒）。
    static let bucketDurationSeconds: TimeInterval = 3_600.0

    /// 量子化された緯度格子インデックス。
    let latitudeBucket: Int
    /// 量子化された経度格子インデックス。
    let longitudeBucket: Int
    /// 1970-01-01 00:00:00 UTC からの 1 時間単位バケット番号。
    let utcHourBucket: Int64

    /// 座標と観測時刻から空間格子×UTC 1 時間バケットキーを生成します。
    ///
    /// 責務: 緯度 0.045° 刻み・高緯度コサイン補正付き経度刻みと UTC 1 時間単位のバケットへ座標と時刻を丸めます。
    /// - Parameters:
    ///   - coordinate: 対象地点の地理座標。
    ///   - observedAt: 対象の観測時刻。
    init(coordinate: GeoCoordinate, observedAt: Date) {
        let latBucket = Int(floor(coordinate.latitude / Self.latitudeGridStepDegrees))
        let longitudeStep = Self.longitudeGridStepDegrees(forLatitudeBucket: latBucket)
        let lonBucket = Int(floor(coordinate.longitude / longitudeStep))
        let hourBucket = Int64(floor(observedAt.timeIntervalSince1970 / Self.bucketDurationSeconds))
        self.latitudeBucket = latBucket
        self.longitudeBucket = lonBucket
        self.utcHourBucket = hourBucket
    }

    /// テストや復元のために格子インデックスを直接指定してキーを生成します。
    ///
    /// 責務: 指定された緯度・経度・UTC 時間バケット番号をそのまま保持します。
    /// - Parameters:
    ///   - latitudeBucket: 緯度格子インデックス。
    ///   - longitudeBucket: 経度格子インデックス。
    ///   - utcHourBucket: UTC 1 時間バケット番号。
    init(latitudeBucket: Int, longitudeBucket: Int, utcHourBucket: Int64) {
        self.latitudeBucket = latitudeBucket
        self.longitudeBucket = longitudeBucket
        self.utcHourBucket = utcHourBucket
    }

    /// 当該 UTC 1 時間バケットの開始時刻（含む）を返します。
    ///
    /// 責務: WeatherKit 時間別クエリへ渡す開始境界時刻を算出します。
    var utcHourStartDate: Date {
        Date(timeIntervalSince1970: TimeInterval(utcHourBucket) * Self.bucketDurationSeconds)
    }

    /// 当該 UTC 1 時間バケットの終了時刻（開始 + 3600 秒）を返します。
    ///
    /// 責務: `startDate == endDate` を避けた `[hourStart, hourStart + 3600)` 範囲の終了境界時刻を算出します。
    var utcHourEndDate: Date {
        utcHourStartDate.addingTimeInterval(Self.bucketDurationSeconds)
    }

    /// ディスクキャッシュ保存時に使用する決定論的なファイル名を返します。
    ///
    /// 責務: 格子座標と UTC 時間バケットから衝突しない JSON ファイル名を生成します。
    var storageFileName: String {
        "grid_\(latitudeBucket)_\(longitudeBucket)_\(utcHourBucket).json"
    }

    /// 緯度バケットに対応する経度方向の量子化ステップ（度）を算出します。
    ///
    /// 責務: 同一緯度帯内で一貫した経度ステップを計算し、高緯度では `minimumCosineClamp` でクランプします。
    /// - Parameter latitudeBucket: 緯度格子インデックス。
    /// - Returns: 経度量子化ステップ（度）。
    static func longitudeGridStepDegrees(forLatitudeBucket latitudeBucket: Int) -> Double {
        let centerLatitude = min(
            max((Double(latitudeBucket) + 0.5) * latitudeGridStepDegrees, -90.0),
            90.0
        )
        let latRadians = centerLatitude * Double.pi / 180.0
        let clampedCos = max(cos(latRadians), minimumCosineClamp)
        return latitudeGridStepDegrees / clampedCos
    }
}
