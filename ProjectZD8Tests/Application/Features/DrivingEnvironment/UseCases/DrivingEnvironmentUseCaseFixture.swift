import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `FetchSessionDrivingEnvironmentUseCase` と `LoadSessionDrivingEnvironmentUseCase` テスト用の共通フィクスチャです。
@MainActor
final class DrivingEnvironmentUseCaseFixture {
    nonisolated static let defaultAccount = "account-1"
    nonisolated static let defaultNow = Date(timeIntervalSince1970: 1_800_000_500)

    let repository = DrivingEnvironmentSnapshotRepositoryFake()
    let remoteStore = DrivingEnvironmentRemoteStoreFake()
    let weatherProvider = DrivingEnvironmentWeatherProviderFake()
    let locationTrackPort = DrivingEnvironmentLocationTrackFake()
    let settingsPort = DrivingEnvironmentSettingsFake(defaultEnabled: true)
    let deletionPort = DrivingEnvironmentSessionDeletionFake()

    /// 初期化します。
    ///
    /// 責務: すべてのポート Fake を既定状態で組み立てます。
    init() {}

    /// 待機中ゲートをすべて解放します。
    ///
    /// 責務: テスト終了時に宙吊りの非同期タスクが残らないようすべてのゲートを解放します。
    func releaseAll() {
        weatherProvider.gate.releaseAll()
        remoteStore.saveGate.releaseAll()
        remoteStore.fetchGate.releaseAll()
    }

    /// `FetchSessionDrivingEnvironmentUseCase` を生成します。
    ///
    /// 責務: テストダブル群を注入した取得ユースケースを返します。
    func makeFetchUseCase() -> FetchSessionDrivingEnvironmentUseCase {
        let fixedNow = Self.defaultNow
        return FetchSessionDrivingEnvironmentUseCase(
            repository: repository,
            remoteStore: remoteStore,
            weatherProvider: weatherProvider,
            locationTrackPort: locationTrackPort,
            settingsPort: settingsPort,
            deletionPort: deletionPort,
            now: { fixedNow }
        )
    }

    /// `LoadSessionDrivingEnvironmentUseCase` を生成します。
    ///
    /// 責務: テストダブル群を注入した読込・重複排除ユースケースを返します。
    func makeLoadUseCase() -> LoadSessionDrivingEnvironmentUseCase {
        LoadSessionDrivingEnvironmentUseCase(fetchUseCase: makeFetchUseCase())
    }

    /// 有効な位置軌跡（2 点）を生成して設定します。
    ///
    /// 責務: サンプリングポリシーを通過する標準的な位置観測列を作成・登録します。
    func configureValidTrack(for sessionID: ConnectionSessionID) throws {
        let fix0 = try XCTUnwrap(
            LocationFix(
                latitude: 35.6800,
                longitude: 139.7600,
                altitudeMeters: 40,
                horizontalAccuracyMeters: 5,
                verticalAccuracyMeters: 3,
                speedMetersPerSecond: 12,
                courseDegrees: 0,
                observedAt: DrivingRouteTestValues.date(0),
                monotonicNanoseconds: 1_000_000_000
            )
        )
        let fix1 = try XCTUnwrap(
            LocationFix(
                latitude: 35.6900,
                longitude: 139.7600,
                altitudeMeters: 42,
                horizontalAccuracyMeters: 5,
                verticalAccuracyMeters: 3,
                speedMetersPerSecond: 12,
                courseDegrees: 0,
                observedAt: DrivingRouteTestValues.date(60),
                monotonicNanoseconds: 61_000_000_000
            )
        )
        locationTrackPort.setTrack([fix0, fix1], for: sessionID)
    }

    /// 検証用の環境スナップショットを生成します。
    ///
    /// 責務: 不変条件を満たすサンプル 1 点入りの `DrivingEnvironmentSnapshot` を返します。
    func makeSnapshot(
        sessionID: ConnectionSessionID = ConnectionSessionID(),
        accountIdentifier: String = defaultAccount,
        temperatureCelsius: Double = 20.0
    ) throws -> DrivingEnvironmentSnapshot {
        let coordinate = try XCTUnwrap(GeoCoordinate(latitude: 35.68, longitude: 139.76))
        let sample = DrivingEnvironmentSample(
            sequence: 0,
            coordinate: coordinate,
            observedAt: DrivingRouteTestValues.date(0),
            distanceFromStartMeters: 0,
            headingDegrees: 0,
            temperatureCelsius: temperatureCelsius,
            humidityRatio: 0.60,
            pressureHectopascals: 1013,
            precipitationIntensityMillimetersPerHour: 0,
            windSpeedMetersPerSecond: 3.0,
            windDirectionDegrees: 180,
            conditionCode: "clear",
            symbolName: "sun.max",
            windProjection: DrivingEnvironmentWindProjection(
                headwindMetersPerSecond: -3.0,
                crosswindMetersPerSecond: 0,
                relativeAngleDegrees: 180
            )
        )
        return try XCTUnwrap(
            DrivingEnvironmentSnapshot(
                sessionID: sessionID,
                accountIdentifier: accountIdentifier,
                fetchedAt: Self.defaultNow,
                samplingStrategy: .everyFiveKilometers,
                totalDistanceMeters: 1_100,
                samples: [sample]
            )
        )
    }
}
