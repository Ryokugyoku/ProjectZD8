import Foundation
@testable import ProjectZD8
import ZD8Domain

/// `DrivingEnvironmentWeatherProviderPort` のテストダブルです。
nonisolated final class DrivingEnvironmentWeatherProviderFake: DrivingEnvironmentWeatherProviderPort, @unchecked Sendable {
    private let lock = NSLock()
    let gate = DrivingEnvironmentAsyncGate()

    private var _requestedPointBatches: [[DrivingEnvironmentSamplePoint]] = []
    private var _fetchError: (any Error)?
    private var _customHandler: (@Sendable ([DrivingEnvironmentSamplePoint]) throws -> [DrivingEnvironmentSample])?
    private var _onAfterFetch: (@Sendable () -> Void)?

    /// 取得要求されたサンプリング地点列の履歴です。
    var requestedPointBatches: [[DrivingEnvironmentSamplePoint]] {
        lock.withLock { _requestedPointBatches }
    }

    /// 呼び出し回数です。
    var fetchCallCount: Int {
        lock.withLock { _requestedPointBatches.count }
    }

    /// 取得時に送出するエラーです。
    var fetchError: (any Error)? {
        get { lock.withLock { _fetchError } }
        set { lock.withLock { _fetchError = newValue } }
    }

    /// 任意のサンプル列またはエラーを返すカスタムハンドラです。
    var customHandler: (@Sendable ([DrivingEnvironmentSamplePoint]) throws -> [DrivingEnvironmentSample])? {
        get { lock.withLock { _customHandler } }
        set { lock.withLock { _customHandler = newValue } }
    }

    /// 気象取得結果返却直前に実行するフックです。
    var onAfterFetch: (@Sendable () -> Void)? {
        get { lock.withLock { _onAfterFetch } }
        set { lock.withLock { _onAfterFetch = newValue } }
    }

    /// 初期化します。
    ///
    /// 責務: 空の呼び出し履歴と既定応答で初期化します。
    init() {}

    /// 指定地点列の気象サンプルを取得します。
    ///
    /// 責務: 呼び出しを記録し、ゲート待機後にエラー送出またはサンプル列の生成を行います。
    func fetchWeather(at points: [DrivingEnvironmentSamplePoint]) async throws -> [DrivingEnvironmentSample] {
        lock.withLock {
            _requestedPointBatches.append(points)
        }
        try await gate.waitIfHeld()
        let (error, handler, afterHook) = lock.withLock { (_fetchError, _customHandler, _onAfterFetch) }
        defer { afterHook?() }
        if let error {
            throw error
        }
        if let handler {
            return try handler(points)
        }
        return points.map { point in
            DrivingEnvironmentSample(
                sequence: point.sequence,
                coordinate: point.coordinate,
                observedAt: point.observedAt,
                distanceFromStartMeters: point.distanceFromStartMeters,
                headingDegrees: point.headingDegrees,
                temperatureCelsius: 18.0,
                humidityRatio: 0.55,
                pressureHectopascals: 1013.0,
                precipitationIntensityMillimetersPerHour: 0.0,
                windSpeedMetersPerSecond: 3.5,
                windDirectionDegrees: 180.0,
                conditionCode: "clear",
                symbolName: "sun.max",
                windProjection: DrivingEnvironmentWindProjection(
                    headwindMetersPerSecond: -3.5,
                    crosswindMetersPerSecond: 0.0,
                    relativeAngleDegrees: 180.0
                )
            )
        }
    }
}
