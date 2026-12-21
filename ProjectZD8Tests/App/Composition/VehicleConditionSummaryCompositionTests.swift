import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleConditionSummaryComposition` の DI 組み立てと利用不能 DB フォールバックを検証します。
@MainActor
final class VehicleConditionSummaryCompositionTests: XCTestCase {
    private struct OpenFailure: Error {}

    /// 正常な DB 接続で `VehicleConditionSummaryModel` が組み立てられ、車両総括を読み込めることを検証します。
    ///
    /// 責務: 製品 DB 接続から各リポジトリ・AI ポートを注入したモデルが正常に `.loaded` へ遷移することを確認します。
    func testMakeModelLoadsVehicleSummaryFromDatabase() async throws {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)
        let spy = ProductDatabasePreparationDiagnosticsSpy()
        let database = ApplicationDatabaseConnection(openDatabaseQueue: { queue })
        let vehicleRepo = try GRDBVehicleRepository(databaseQueue: queue)
        let sessionRepo = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let definitionRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)

        let vehicle = VehicleProfile(
            vin: "JF1ZD8A11P9000001",
            name: "BRZ",
            powertrain: .combustion,
            energySources: [.gasolinePremium]
        )
        try await vehicleRepo.saveVehicle(vehicle, for: "user-comp")

        let model = VehicleConditionSummaryComposition.makeModel(
            database: database,
            vehicleRepository: vehicleRepo,
            storage: sessionRepo,
            definitionRepository: definitionRepo,
            narrativePort: nil,
            repositoryFactory: ProductDatabaseRepositoryFactory(diagnostics: spy),
            deletedSessionIDsProvider: { _ in [] }
        )

        model.send(.accountIdentifierChanged("user-comp"))
        model.send(.vehicleSelected(vehicle.id))
        await model.waitUntilIdle()

        XCTAssertTrue(spy.entries.isEmpty)
        XCTAssertEqual(model.state.phase, .loaded)
        XCTAssertEqual(model.state.vehicleProfile?.id, vehicle.id)
        XCTAssertEqual(model.state.profile?.analyzedSessionCount, 0)
    }

    /// DB に終了済みセッション・Raw ログ・環境スナップショット・整備記録を保存した状態で統合読込できることを検証します。
    ///
    /// 責務: `VehicleConditionSummaryComposition.makeModel` が GRDB 配下の全リポジトリを結合し、統計・環境・整備要約を集計することを確認します。
    func testMakeModelAggregatesPersistedSessionsRawLogsEnvironmentAndMaintenanceFromDatabase() async throws {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)
        let spy = ProductDatabasePreparationDiagnosticsSpy()
        let vehicle = VehicleProfile(
            vin: "JF1ZD8A11P9000002", name: "CompositionBRZ",
            powertrain: .combustion, energySources: [.gasolinePremium], note: "CompositionSecretNote"
        )
        let vehicleRepo = try GRDBVehicleRepository(databaseQueue: queue)
        let sessionRepo = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let definitionRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
        try await seedPersistedTelemetryData(
            queue: queue, vehicle: vehicle, vehicleRepo: vehicleRepo, sessionRepo: sessionRepo, definitionRepo: definitionRepo
        )

        let model = VehicleConditionSummaryComposition.makeModel(
            database: ApplicationDatabaseConnection(openDatabaseQueue: { queue }),
            vehicleRepository: vehicleRepo,
            storage: sessionRepo,
            definitionRepository: definitionRepo,
            narrativePort: nil,
            repositoryFactory: ProductDatabaseRepositoryFactory(diagnostics: spy),
            deletedSessionIDsProvider: { _ in [] }
        )
        model.send(.accountIdentifierChanged("user-comp"))
        model.send(.vehicleSelected(vehicle.id))
        await model.waitUntilIdle()

        XCTAssertTrue(spy.entries.isEmpty)
        XCTAssertEqual(model.state.phase, .loaded)
        let profile = try XCTUnwrap(model.state.profile)
        XCTAssertEqual(profile.analyzedSessionCount, 1)
        XCTAssertEqual(profile.environmentAggregate.availableSnapshotSessionCount, 1)
        XCTAssertEqual(profile.recentMaintenanceEvents.count, 1)
        XCTAssertEqual(profile.recentMaintenanceEvents.first?.workTypes, [.periodicReplacement])
        let drivetrain = try XCTUnwrap(profile.systemProfiles.first { $0.system == .drivetrainLoadThrottle })
        XCTAssertFalse(drivetrain.primaryMetrics.isEmpty)
    }

    /// GRDB へ車両・セッション・Raw ログ・PID 定義・環境スナップショット・整備記録を永続化します。
    ///
    /// 責務: 統合テスト用の全ストレージテーブルの初期状態を 1 回で構築します。
    private func seedPersistedTelemetryData(
        queue: DatabaseQueue,
        vehicle: VehicleProfile,
        vehicleRepo: GRDBVehicleRepository,
        sessionRepo: GRDBConnectionSessionRepository,
        definitionRepo: GRDBOBDPIDDefinitionRepository
    ) async throws {
        let envRepo = try GRDBDrivingEnvironmentSnapshotRepository(databaseQueue: queue)
        let maintRepo = try GRDBMaintenanceRecordRepository(databaseQueue: queue)
        try await vehicleRepo.saveVehicle(vehicle, for: "user-comp")
        try definitionRepo.upsert(OBDPIDDefinition(
            service: 0x01, pid: 0x0C, nameKey: "obd.pid.01.0C.name",
            requiredByteCount: 2, formula: "((A*256)+B)/4", unit: "rpm",
            minimumValue: 0, maximumValue: 16_383.75, sourceURI: "test://rpm", revision: 1
        ))

        let startedAt = Date(timeIntervalSince1970: 1_700_000_000)
        var session = ConnectionSession(
            accountIdentifier: "user-comp", startedAt: startedAt, vehicle: ConnectionSessionVehicle(profile: vehicle)
        )
        session.endedAt = startedAt.addingTimeInterval(300)
        session.endReason = .userDisconnected
        try sessionRepo.save(session)

        let rawEntries = [
            ConnectionSessionRawLogEntry(
                sequence: 1, observedAt: startedAt.addingTimeInterval(10),
                batchElapsedNanoseconds: 10, service: 0x01, pid: 0x0C, payload: [0x0F, 0xA0]
            ),
            ConnectionSessionRawLogEntry(
                sequence: 2, observedAt: startedAt.addingTimeInterval(20),
                batchElapsedNanoseconds: 20, service: 0x01, pid: 0x0C, payload: [0x1F, 0x40]
            )
        ]
        try await queue.write { database in
            for entry in rawEntries {
                try ConnectionSessionRawLogRecord(entry: entry, sessionID: session.id).insert(database)
            }
        }

        let envSample = DrivingEnvironmentSample(
            sequence: 0, coordinate: try XCTUnwrap(GeoCoordinate(latitude: 35.68, longitude: 139.76)),
            observedAt: startedAt.addingTimeInterval(15), distanceFromStartMeters: 500, headingDegrees: 0,
            temperatureCelsius: 19.0, humidityRatio: 0.5, pressureHectopascals: 1_013,
            precipitationIntensityMillimetersPerHour: 0.0, windSpeedMetersPerSecond: 2.0,
            windDirectionDegrees: 90, conditionCode: "clear", symbolName: "sun.max", windProjection: nil
        )
        let snapshot = try XCTUnwrap(DrivingEnvironmentSnapshot(
            sessionID: session.id, accountIdentifier: "user-comp", fetchedAt: startedAt.addingTimeInterval(300),
            samplingStrategy: .everyFiveKilometers, totalDistanceMeters: 5_000, samples: [envSample]
        ))
        try envRepo.save(snapshot, isPendingRemoteUpload: false)
        try await maintRepo.save(MaintenanceRecord(
            vehicleID: vehicle.id, title: "CompositionSecretMaint", performedAt: startedAt,
            notes: "CompositionSecretMemo", workItems: [MaintenanceWorkItem(workType: .periodicReplacement)]
        ), for: "user-comp")
    }

    /// DB を開けない場合でもクラッシュせず診断記録を残し、失敗を明示的に返すことを検証します。
    ///
    /// 責務: 環境・整備リポジトリの失敗時に空成功へ潰さず `.failed` と診断記録になることを確認します。
    func testMakeModelRecordsDiagnosticsAndFailsWhenDatabaseCannotOpen() async {
        let spy = ProductDatabasePreparationDiagnosticsSpy()
        let database = ApplicationDatabaseConnection(openDatabaseQueue: { throw OpenFailure() })

        let model = VehicleConditionSummaryComposition.makeModel(
            database: database,
            vehicleRepository: UnavailableVehicleRepository(),
            storage: UnavailableConnectionSessionRepository(),
            definitionRepository: UnavailableOBDPIDDefinitionRepository(),
            narrativePort: FoundationModelsSessionNarrativeGenerator(),
            repositoryFactory: ProductDatabaseRepositoryFactory(diagnostics: spy)
        )

        model.send(.accountIdentifierChanged("user-comp"))
        model.send(.vehicleSelected(VehicleID()))
        await model.waitUntilIdle()

        let kinds = Set(spy.entries.map(\.storage))
        XCTAssertTrue(kinds.contains(.drivingEnvironmentSnapshots))
        XCTAssertTrue(kinds.contains(.maintenanceRecords))
        XCTAssertEqual(model.state.phase, .failed)
    }
}
