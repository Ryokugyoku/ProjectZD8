import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `RouteAnalysisModel` における走行環境読込・閲覧時再通信禁止・再試行・OBD 外気温合成・世代管理を検証します。
@MainActor
final class RouteAnalysisModelEnvironmentTests: XCTestCase {
    private typealias Values = RouteAnalysisModelTestValues

    /// 走行ルート読込ポートの Fake です。
    private let trackPort = RouteAnalysisTrackPortFake()
    /// 走行環境ポートの Fake です。
    private let environmentPort = SessionEnvironmentWeatherPortFake()
    /// 検証対象モデルです。
    private lazy var model = RouteAnalysisModel(
        trackPort: trackPort,
        layerBuilder: RouteAnalysisMapLayerBuilder(legendBuilder: RouteAnalysisLegendBuilder(locale: Locale(identifier: "en_US"))),
        environmentPort: environmentPort
    )

    /// 責務: ゲートで停止したタスクを必ず解放します。
    override func tearDown() async throws {
        trackPort.gate.releaseAll()
        environmentPort.gate.releaseAll()
        try await super.tearDown()
    }

    /// 検証用のスナップショットを生成します。
    ///
    /// 責務: 指定セッション用の 2 サンプル入り環境スナップショットを返します。
    private func makeSnapshot(for session: ConnectionSession) throws -> DrivingEnvironmentSnapshot {
        let coord0 = try XCTUnwrap(GeoCoordinate(latitude: 35.68, longitude: 139.76))
        let coord1 = try XCTUnwrap(GeoCoordinate(latitude: 35.69, longitude: 139.77))
        let samples = [
            DrivingEnvironmentSample(
                sequence: 0,
                coordinate: coord0,
                observedAt: DrivingRouteTestValues.date(0),
                distanceFromStartMeters: 0,
                headingDegrees: 0,
                temperatureCelsius: 14.0,
                humidityRatio: 0.50,
                precipitationIntensityMillimetersPerHour: 1.5,
                windSpeedMetersPerSecond: 4.0,
                windDirectionDegrees: 180,
                conditionCode: "rain",
                symbolName: "cloud.rain",
                windProjection: DrivingEnvironmentWindProjection(
                    headwindMetersPerSecond: -4.0,
                    crosswindMetersPerSecond: 0,
                    relativeAngleDegrees: 180
                )
            ),
            DrivingEnvironmentSample(
                sequence: 1,
                coordinate: coord1,
                observedAt: DrivingRouteTestValues.date(5),
                distanceFromStartMeters: 500,
                headingDegrees: 0,
                temperatureCelsius: 16.0,
                humidityRatio: 0.60,
                precipitationIntensityMillimetersPerHour: 0.0,
                windSpeedMetersPerSecond: 6.0,
                windDirectionDegrees: 0,
                conditionCode: "clear",
                symbolName: "sun.max",
                windProjection: DrivingEnvironmentWindProjection(
                    headwindMetersPerSecond: 6.0,
                    crosswindMetersPerSecond: 0,
                    relativeAngleDegrees: 0
                )
            )
        ]
        return try XCTUnwrap(
            DrivingEnvironmentSnapshot(
                sessionID: session.id,
                accountIdentifier: Values.account,
                fetchedAt: DrivingRouteTestValues.date(10),
                samplingStrategy: .everyFiveKilometers,
                totalDistanceMeters: 500,
                samples: samples
            )
        )
    }

    /// 責務: セッション表示時は `loadSaved` のみを呼び `fetchAndSaveIfMissing` を呼ばず、未取得状態を維持することを確かめます。
    func testSessionShownOnlyLoadsSavedWithoutFetchingWeather() async {
        let session = DrivingRouteTestValues.session()
        trackPort.results[session.id] = .available(Values.route(pointCount: 6), noticeKeys: [])
        environmentPort.savedResults[session.id] = .unavailable(.notFetchedYet)
        model.send(.accountIdentifierChanged(Values.account))

        model.send(.sessionShown(session))
        await model.waitUntilIdle()

        XCTAssertEqual(environmentPort.calls.map(\.method), [.loadSaved])
        XCTAssertEqual(model.state.environmentSummary?.phase, .unavailable(.notFetchedYet))
        let envOption = model.state.colorSourceOptions.first { $0.source == .environment }
        XCTAssertEqual(envOption?.isEnabled, false)
        XCTAssertEqual(envOption?.disabledReasonKey, "analysis.route.environment.unavailable")
    }

    /// 責務: `retryEnvironmentRequested` で取得成功後は `.environment` 色分けと矢印・OBD 外気温合成が有効になり、再度の再試行は無視されることを確かめます。
    func testRetryEnvironmentFetchesOnceAndEnablesEnvironmentLayerWithOBDAmbient() async throws {
        let session = DrivingRouteTestValues.session()
        let snapshot = try makeSnapshot(for: session)
        trackPort.results[session.id] = .available(Values.route(pointCount: 6), noticeKeys: [])
        environmentPort.savedResults[session.id] = .unavailable(.notFetchedYet)
        environmentPort.fetchResults[session.id] = .available(snapshot)
        model.send(.accountIdentifierChanged(Values.account))
        model.send(.sessionShown(session))
        model.send(.timelineLoaded(session.id, Values.samples(pid: 0x46, values: [20.5, 22.5], unit: "°C")))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.environmentSummary?.phase, .unavailable(.notFetchedYet))
        XCTAssertEqual(try XCTUnwrap(model.state.environmentSummary?.obdAmbientCelsius), 21.5, accuracy: 0.001)

        model.send(.retryEnvironmentRequested)
        await model.waitUntilIdle()

        XCTAssertEqual(environmentPort.calls.map(\.method), [.loadSaved, .fetchAndSaveIfMissing])
        XCTAssertEqual(model.state.environmentSummary?.phase, .available)
        XCTAssertEqual(model.state.environmentSummary?.temperatureSource, .obdAmbient)
        XCTAssertEqual(try XCTUnwrap(model.state.environmentSummary?.effectiveTemperatureCelsius), 21.5, accuracy: 0.001)

        model.send(.retryEnvironmentRequested)
        await LocationRecordingBoundedWaiter.settle()
        XCTAssertEqual(environmentPort.calls.map(\.method), [.loadSaved, .fetchAndSaveIfMissing])

        model.send(.colorSourceSelected(.environment))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.selectedColorSource, .environment)
        XCTAssertEqual(model.state.layers?.windArrows.count, 2)
        XCTAssertEqual(
            Set(model.state.layers?.lines.map(\.category) ?? []),
            [.environment(.lightRain), .environment(.strongHeadwind)]
        )
    }

    /// 責務: 軌跡ロード中に `retryEnvironmentRequested` を送った場合、軌跡ロード完了後に取得処理が走ることを確かめます。
    func testRetryEnvironmentWaitsForInFlightTrackLoad() async throws {
        let session = DrivingRouteTestValues.session()
        let snapshot = try makeSnapshot(for: session)
        trackPort.results[session.id] = .available(Values.route(pointCount: 6), noticeKeys: [])
        environmentPort.savedResults[session.id] = .unavailable(.notFetchedYet)
        environmentPort.fetchResults[session.id] = .available(snapshot)
        trackPort.gate.hold(session.id)
        model.send(.accountIdentifierChanged(Values.account))
        model.send(.sessionShown(session))
        await LocationRecordingBoundedWaiter.waitUntil("track gate") { self.trackPort.gate.waitingCount == 1 }
        await LocationRecordingBoundedWaiter.waitUntil("loadSaved done") {
            self.model.state.environmentSummary?.phase == .unavailable(.notFetchedYet)
        }

        model.send(.retryEnvironmentRequested)
        await LocationRecordingBoundedWaiter.settle()
        XCTAssertEqual(environmentPort.calls.map(\.method), [.loadSaved])

        trackPort.gate.release(session.id)
        await model.waitUntilIdle()

        XCTAssertEqual(environmentPort.calls.map(\.method), [.loadSaved, .fetchAndSaveIfMissing])
        XCTAssertEqual(model.state.environmentSummary?.phase, .available)
    }

    /// 責務: `retryEnvironment` 実行中に再度 `.retryEnvironmentRequested` を送っても `isFetching` ガードにより二重取得されないことを確かめます。
    func testRetryEnvironmentIgnoresDuplicateRequestWhileFetching() async throws {
        let session = DrivingRouteTestValues.session()
        let snapshot = try makeSnapshot(for: session)
        trackPort.results[session.id] = .available(Values.route(pointCount: 6), noticeKeys: [])
        environmentPort.savedResults[session.id] = .unavailable(.notFetchedYet)
        environmentPort.fetchResults[session.id] = .available(snapshot)
        model.send(.accountIdentifierChanged(Values.account))
        model.send(.sessionShown(session))
        await model.waitUntilIdle()

        environmentPort.gate.hold(session.id)
        model.send(.retryEnvironmentRequested)
        await LocationRecordingBoundedWaiter.waitUntil("fetch gate") { self.environmentPort.gate.waitingCount == 1 }
        XCTAssertEqual(environmentPort.calls.map(\.method), [.loadSaved, .fetchAndSaveIfMissing])

        model.send(.retryEnvironmentRequested)
        await LocationRecordingBoundedWaiter.settle()
        XCTAssertEqual(environmentPort.calls.map(\.method), [.loadSaved, .fetchAndSaveIfMissing])
        XCTAssertEqual(environmentPort.gate.waitingCount, 1)

        environmentPort.gate.release(session.id)
        await model.waitUntilIdle()

        XCTAssertEqual(environmentPort.calls.map(\.method), [.loadSaved, .fetchAndSaveIfMissing])
        XCTAssertEqual(model.state.environmentSummary?.phase, .available)
    }

    /// 責務: `sessionHidden` 時に遅延到着する古い環境結果を破棄し、状態を初期値へ戻すことを確かめます。
    func testSessionHiddenDiscardsStaleEnvironmentResult() async throws {
        let session = DrivingRouteTestValues.session()
        let snapshot = try makeSnapshot(for: session)
        trackPort.results[session.id] = .available(Values.route(pointCount: 4), noticeKeys: [])
        environmentPort.savedResults[session.id] = .available(snapshot)
        environmentPort.gate.hold(session.id)
        model.send(.accountIdentifierChanged(Values.account))
        model.send(.sessionShown(session))
        await LocationRecordingBoundedWaiter.waitUntil("env gate") { self.environmentPort.gate.waitingCount == 1 }

        model.send(.sessionHidden(session.id))
        XCTAssertEqual(model.state, RouteAnalysisState())

        environmentPort.gate.release(session.id)
        await LocationRecordingBoundedWaiter.settle()
        XCTAssertEqual(model.state, RouteAnalysisState())
    }
}
