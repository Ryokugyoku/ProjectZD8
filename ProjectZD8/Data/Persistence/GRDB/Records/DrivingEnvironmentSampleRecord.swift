import Foundation
import GRDB
import ZD8Domain

/// GRDB へ保存する走行環境観測サンプルの永続化表現です。
nonisolated struct DrivingEnvironmentSampleRecord: Codable, FetchableRecord, PersistableRecord {
    /// 走行環境サンプル表名です。
    static let databaseTableName = "driving_environment_samples"

    /// 親接続セッション UUID の小文字文字列表現です。
    let sessionID: String
    /// 0 始まりのサンプリング連番です。
    let sequence: Int64
    /// 緯度（度）です。
    let latitude: Double
    /// 経度（度）です。
    let longitude: Double
    /// 走行観測時刻のマイクロ秒表現です。
    let observedAtMicroseconds: Int64
    /// 開始地点からの累積移動距離（m）です。
    let distanceFromStartMeters: Double
    /// 進行方位（度、0..<360）です。
    let headingDegrees: Double?
    /// WeatherKit 外気温（°C）です。
    let temperatureCelsius: Double?
    /// 相対湿度（0...1）です。
    let humidityRatio: Double?
    /// 気圧（hPa）です。
    let pressureHectopascals: Double?
    /// 降水強度（mm/h）です。
    let precipitationIntensityMillimetersPerHour: Double?
    /// 風速（m/s）です。
    let windSpeedMetersPerSecond: Double?
    /// 風向（度、0..<360）です。
    let windDirectionDegrees: Double?
    /// 天気状態識別子です。
    let conditionCode: String?
    /// SF Symbols 名です。
    let symbolName: String?
    /// 向かい風成分（m/s）です。
    let headwindMetersPerSecond: Double?
    /// 符号付き横風成分（m/s）です。
    let crosswindMetersPerSecond: Double?
    /// 進行方位と風向の絶対角度差（度、0...180）です。
    let relativeAngleDegrees: Double?

    /// Domain の環境サンプルから GRDB 保存レコードを生成します。
    ///
    /// 責務: 1 地点の座標・気象・風向投影を列指向の永続化表現へ変換します。
    /// - Parameters:
    ///   - sample: 永続化する環境サンプル。
    ///   - sessionID: 親接続セッション識別子。
    /// - Throws: 連番・距離・時刻が永続化制約に違反する場合は `DrivingEnvironmentError.integrityConflict`。
    init(sample: DrivingEnvironmentSample, sessionID: ConnectionSessionID) throws {
        guard sample.sequence >= 0,
              sample.distanceFromStartMeters.isFinite,
              sample.distanceFromStartMeters >= 0
        else {
            throw DrivingEnvironmentError.integrityConflict
        }
        self.sessionID = sessionID.rawValue.uuidString.lowercased()
        sequence = Int64(sample.sequence)
        latitude = sample.coordinate.latitude
        longitude = sample.coordinate.longitude
        observedAtMicroseconds = try DrivingEnvironmentSnapshotRecord.microseconds(for: sample.observedAt)
        distanceFromStartMeters = sample.distanceFromStartMeters
        headingDegrees = sample.headingDegrees
        temperatureCelsius = sample.temperatureCelsius
        humidityRatio = sample.humidityRatio
        pressureHectopascals = sample.pressureHectopascals
        precipitationIntensityMillimetersPerHour = sample.precipitationIntensityMillimetersPerHour
        windSpeedMetersPerSecond = sample.windSpeedMetersPerSecond
        windDirectionDegrees = sample.windDirectionDegrees
        conditionCode = sample.conditionCode
        symbolName = sample.symbolName
        headwindMetersPerSecond = sample.windProjection?.headwindMetersPerSecond
        crosswindMetersPerSecond = sample.windProjection?.crosswindMetersPerSecond
        relativeAngleDegrees = sample.windProjection?.relativeAngleDegrees
    }

    /// GRDB 列から Domain の環境サンプルを復元します。
    ///
    /// 責務: 連番・座標・距離および風向投影の組整合性を検証して Domain へ復元します。
    /// - Returns: 復元した環境サンプル。
    /// - Throws: 範囲外の値や不完全な風向投影列は `DrivingEnvironmentError.integrityConflict`。
    func makeDomainSample() throws -> DrivingEnvironmentSample {
        guard let intSequence = Int(exactly: sequence),
              intSequence >= 0,
              distanceFromStartMeters.isFinite,
              distanceFromStartMeters >= 0,
              let coordinate = GeoCoordinate(latitude: latitude, longitude: longitude)
        else {
            throw DrivingEnvironmentError.integrityConflict
        }
        let windProjection = try makeWindProjection()
        return DrivingEnvironmentSample(
            sequence: intSequence,
            coordinate: coordinate,
            observedAt: ConnectionSessionMicrosecondTimestamp.date(fromMicroseconds: observedAtMicroseconds),
            distanceFromStartMeters: distanceFromStartMeters,
            headingDegrees: headingDegrees,
            temperatureCelsius: temperatureCelsius,
            humidityRatio: humidityRatio,
            pressureHectopascals: pressureHectopascals,
            precipitationIntensityMillimetersPerHour: precipitationIntensityMillimetersPerHour,
            windSpeedMetersPerSecond: windSpeedMetersPerSecond,
            windDirectionDegrees: windDirectionDegrees,
            conditionCode: conditionCode,
            symbolName: symbolName,
            windProjection: windProjection
        )
    }

    /// 3 列の風向投影カラムから値オブジェクトを復元します。
    ///
    /// 責務: すべて `nil` なら `nil`、すべて有限値なら投影結果、一部欠落や非有限値は整合性エラーとします。
    /// - Returns: 復元した風向投影結果、または未設定時は `nil`。
    /// - Throws: 一部列のみの欠落や非有限値が含まれる場合は `DrivingEnvironmentError.integrityConflict`。
    private func makeWindProjection() throws -> DrivingEnvironmentWindProjection? {
        if headwindMetersPerSecond == nil,
           crosswindMetersPerSecond == nil,
           relativeAngleDegrees == nil {
            return nil
        }
        guard let headwindMetersPerSecond,
              let crosswindMetersPerSecond,
              let relativeAngleDegrees,
              headwindMetersPerSecond.isFinite,
              crosswindMetersPerSecond.isFinite,
              relativeAngleDegrees.isFinite
        else {
            throw DrivingEnvironmentError.integrityConflict
        }
        return DrivingEnvironmentWindProjection(
            headwindMetersPerSecond: headwindMetersPerSecond,
            crosswindMetersPerSecond: crosswindMetersPerSecond,
            relativeAngleDegrees: relativeAngleDegrees
        )
    }
}
