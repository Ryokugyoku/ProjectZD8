import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `LoadAnalysisWorkspaceDataUseCase` の統合ロード・墓石/`.removed` 除外・PID 絞込・6 系統連携・再計算を検証します。
@MainActor
final class LoadAnalysisWorkspaceDataUseCaseTests: XCTestCase {
    private static let account = "workspace-loader-account"
    private let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

    private struct IntegrationFixture {
        let vehicle: VehicleProfile
        let vehicleRepo: AnalysisWorkspaceVehicleRepositoryFake
        let sessionRepo: MutableConnectionSessionRepositoryFake
        let rawRepo: ScriptedSessionLogRawRepository
        let capRepo: AnalysisCapabilityRepositoryFake
        let envRepo: AnalysisEnvironmentRepositoryFake
        let locRepo: AnalysisLocationRepositoryFake
        let maintPort: AnalysisMaintenanceReadPortFake
        let roadRegPort: AnalysisRoadRegulationSummaryPortFake
        let tombstoneID: ConnectionSessionID
        let availableID: ConnectionSessionID
    }

    /// 削除済み車両（`deletedAt != nil`）が除外されて `LoadError.vehicleNotFound` になることを検証します。
    func testExecuteThrowsVehicleNotFoundForDeletedOrMissingVehicle() async throws {
        let deleted = VehicleProfile(vin: "JF1ZD8LOAD0000001", name: "Deleted", deletedAt: baseDate)
        let active = VehicleProfile(vin: "JF1ZD8LOAD0000002", name: "Active")
        let vehicleRepo = AnalysisWorkspaceVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount[Self.account] = [deleted, active]

        let useCase = makeUseCase(vehicleRepo: vehicleRepo)
        for id in [deleted.id, VehicleID()] {
            do {
                _ = try await useCase.execute(vehicleID: id, accountIdentifier: Self.account)
                XCTFail("削除済みまたは不在車両ではエラーを送出すべきです")
            } catch let error as LoadAnalysisWorkspaceDataUseCase.LoadError {
                XCTAssertEqual(error, .vehicleNotFound)
            }
        }
    }

    /// 墓石セッション・`.removed`/`.empty` 除外、PID 絞込ページング、環境/標高/整備/交通規制/Capability 統合と
    /// 6 系統解析出力構築、およびキャッシュからの DB 不要再計算を検証します。
    func testExecuteIntegratesAllPortsFiltersTombstonesAndSupportsCacheRecompute() async throws {
        let fixture = try makeIntegrationFixture()
        var fetchedSessions: [ConnectionSessionID] = []
        fixture.rawRepo.onEntriesFetch = { id, _ in fetchedSessions.append(id) }

        let useCase = makeUseCase(
            vehicleRepo: fixture.vehicleRepo,
            sessionRepo: fixture.sessionRepo,
            rawRepo: fixture.rawRepo,
            capRepo: fixture.capRepo,
            envRepo: fixture.envRepo,
            locRepo: fixture.locRepo,
            maintPort: fixture.maintPort,
            roadRegPort: fixture.roadRegPort,
            deletedSessionIDsProvider: { _ in [fixture.tombstoneID] }
        )

        let output = try await useCase.execute(vehicleID: fixture.vehicle.id, accountIdentifier: Self.account)

        XCTAssertEqual(Set(fetchedSessions), [fixture.availableID])
        XCTAssertNil(output.cachedSessions[fixture.tombstoneID])
        XCTAssertEqual(output.snapshot.totalVehicleSessionCount, 3)
        XCTAssertEqual(output.snapshot.analyzedSessionCount, 1)
        XCTAssertEqual(output.snapshot.pendingDownloadEstimate.totalCount, 1)
        XCTAssertEqual(output.snapshot.pendingDownloadEstimate.totalEstimatedBytes, 4_096)

        XCTAssertEqual(fixture.maintPort.requestedOdometers, [12_030])
        XCTAssertEqual(output.snapshot.oilThermalResolution.profile, .preset(for: .highViscosity))
        XCTAssertEqual(output.snapshot.thermalManagement.oilThermalLoad?.maximumOilTemperatureCelsius, 105.0)
        XCTAssertEqual(output.snapshot.drivetrain.requestedMode, .stepped)
        XCTAssertEqual(output.snapshot.electricalHealth.overallDrivingAverageVoltageVolts, 14.0)
        XCTAssertEqual(output.snapshot.environmentAggregate.matchedSessionCount, 1)
        XCTAssertEqual(output.snapshot.roadRegulationSummary.speedLimitComplianceRate, 1.0)
        XCTAssertEqual(output.snapshot.hubSummary.maintenanceCareItemCount, 1)
        XCTAssertEqual(output.snapshot.hubSummary.maintenanceAttentionCount, 1)
        XCTAssertTrue(output.snapshot.supportsPID(service: 0x01, pid: 0x5C))
        XCTAssertFalse(output.snapshot.supportsPID(service: 0x21, pid: 0x17))

        fetchedSessions.removeAll()
        let second = try await useCase.execute(
            vehicleID: fixture.vehicle.id,
            accountIdentifier: Self.account,
            cachedSessions: output.cachedSessions
        )
        XCTAssertTrue(fetchedSessions.isEmpty)
        XCTAssertEqual(second.snapshot.analyzedSessionCount, 1)

        let recomputed = try await useCase.recomputeSnapshot(
            vehicle: fixture.vehicle,
            cachedSessions: output.cachedSessions,
            filter: AnalysisWorkspaceFilter(period: .all, weather: .rainOrWet, isWeatherCorrectionEnabled: false),
            maintenanceSummary: output.maintenanceSummary,
            roadRegulationSummary: output.roadRegulationSummary,
            capabilities: output.vehicleCapabilities
        )
        XCTAssertEqual(recomputed.filteredSessionCount, 0)
        XCTAssertEqual(recomputed.analyzedSessionCount, 0)
    }

    /// 期間フィルタの境界・ローカライズキー、未復号 PID 定義の 0 埋め防止、および同時刻セッション安定ソートを検証します。
    func testPeriodFilterAndSessionCacheBuilderEdgeCases() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(AnalysisPeriodFilter.all.localizationKey, "analysis.period_filter.all")
        XCTAssertEqual(AnalysisPeriodFilter.last30Days.localizationKey, "analysis.period_filter.last30Days")
        XCTAssertEqual(AnalysisPeriodFilter.last90Days.localizationKey, "analysis.period_filter.last90Days")
        XCTAssertEqual(AnalysisPeriodFilter.last1Year.localizationKey, "analysis.period_filter.last1Year")
        XCTAssertNil(AnalysisPeriodFilter.all.cutoffDate(from: now))
        XCTAssertTrue(AnalysisPeriodFilter.last30Days.includes(now.addingTimeInterval(-86_400 * 10), referenceDate: now))
        XCTAssertFalse(AnalysisPeriodFilter.last30Days.includes(now.addingTimeInterval(-86_400 * 40), referenceDate: now))
        XCTAssertTrue(AnalysisPeriodFilter.last90Days.includes(now.addingTimeInterval(-86_400 * 60), referenceDate: now))
        XCTAssertTrue(AnalysisPeriodFilter.last1Year.includes(now.addingTimeInterval(-86_400 * 300), referenceDate: now))

        let nonDecodableDef = OBDPIDDefinition(
            service: 0x22,
            pid: 0x10,
            nameKey: "obd.pid.22.10.name",
            requiredByteCount: nil,
            formula: nil,
            unit: "",
            minimumValue: nil,
            maximumValue: nil,
            sourceURI: "t://raw",
            revision: 1
        )
        let vehicle = VehicleProfile(vin: "JF1ZD8EDGE0000001", name: "Edge")
        let s1 = makeSession(vehicle: vehicle, offset: 0, localState: .available, endReason: .userDisconnected)
        let s2 = makeSession(vehicle: vehicle, offset: 0, localState: .available, endReason: .userDisconnected)
        let entry = makeEntry(sequence: 1, offset: 1, service: 0x22, pid: 0x10, payload: [0x01])
        let c1 = AnalysisSessionCacheBuilder.makeCachedSession(
            session: s1,
            rawEntries: [entry],
            snapshot: nil,
            elevations: [],
            definitions: [OBDPIDRequest(service: 0x22, pid: 0x10): nonDecodableDef],
            evaluator: OBDPIDFormulaEvaluator()
        )
        let c2 = AnalysisSessionCacheBuilder.makeCachedSession(
            session: s2,
            rawEntries: [],
            snapshot: nil,
            elevations: [],
            definitions: [:],
            evaluator: OBDPIDFormulaEvaluator()
        )
        XCTAssertEqual(c1.telemetrySamples.first?.isDecodable, false)
        XCTAssertNil(c1.telemetrySamples.first?.value)
        let sorted = AnalysisSessionCacheBuilder.sortedCachedSessions([c1, c2])
        XCTAssertEqual(sorted.count, 2)
        XCTAssertLessThan(sorted[0].session.id.rawValue.uuidString, sorted[1].session.id.rawValue.uuidString)
    }

    /// 墓石取得プロバイダが通常エラーを返した際は空集合へフォールバックし、`CancellationError` のみ再送出することを検証します。
    func testDeletedSessionIDsProviderErrorFallbacksToEmptyAndRethrowsCancellation() async throws {
        let fixture = try makeIntegrationFixture()
        enum TombstoneError: Error { case offline }

        let fallbackUseCase = makeUseCase(
            vehicleRepo: fixture.vehicleRepo,
            sessionRepo: fixture.sessionRepo,
            rawRepo: fixture.rawRepo,
            capRepo: fixture.capRepo,
            envRepo: fixture.envRepo,
            locRepo: fixture.locRepo,
            maintPort: fixture.maintPort,
            roadRegPort: fixture.roadRegPort,
            deletedSessionIDsProvider: { _ in throw TombstoneError.offline }
        )
        let fallbackOutput = try await fallbackUseCase.execute(vehicleID: fixture.vehicle.id, accountIdentifier: Self.account)
        XCTAssertEqual(fallbackOutput.snapshot.totalVehicleSessionCount, 4)

        let cancelUseCase = makeUseCase(
            vehicleRepo: fixture.vehicleRepo,
            sessionRepo: fixture.sessionRepo,
            rawRepo: fixture.rawRepo,
            deletedSessionIDsProvider: { _ in throw CancellationError() }
        )
        do {
            _ = try await cancelUseCase.execute(vehicleID: fixture.vehicle.id, accountIdentifier: Self.account)
            XCTFail("CancellationError は握りつぶさず再送出すべきです")
        } catch is CancellationError {}
    }

    private func makeIntegrationFixture() throws -> IntegrationFixture {
        let vehicle = VehicleProfile(
            vin: "JF1ZD8LOAD0000003",
            name: "BRZ ZD8",
            analysisPreferences: VehicleAnalysisPreferences(
                transmissionProfile: TransmissionAnalysisProfile(mode: .stepped)
            )
        )
        let vehicleRepo = AnalysisWorkspaceVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount[Self.account] = [vehicle]
        let sessionRepo = MutableConnectionSessionRepositoryFake()
        let rawRepo = ScriptedSessionLogRawRepository()

        let tombstoneSession = makeSession(vehicle: vehicle, offset: 10, localState: .available, endReason: .userDisconnected)
        let removedSession = makeSession(vehicle: vehicle, offset: 20, localState: .removed, endReason: .userDisconnected, byteCount: 4_096)
        let emptySession = makeSession(vehicle: vehicle, offset: 30, localState: .empty, endReason: .userDisconnected)
        var availableSession = makeSession(vehicle: vehicle, offset: 100, localState: .available, endReason: .userDisconnected)
        availableSession.startingOdometerKilometers = 12_000
        availableSession.endingOdometerKilometers = 12_030
        availableSession.rawLogSummary.recordCount = 7

        for session in [tombstoneSession, removedSession, emptySession, availableSession] {
            try sessionRepo.save(session)
        }
        rawRepo.entriesBySession[availableSession.id] = [
            makeEntry(sequence: 1, offset: 105.0, service: 0x01, pid: 0x0C, payload: [0x17, 0x70]),
            makeEntry(sequence: 2, offset: 105.1, service: 0x01, pid: 0x0D, payload: [0x3C]),
            makeEntry(sequence: 3, offset: 105.2, service: 0x01, pid: 0x05, payload: [0x82]),
            makeEntry(sequence: 4, offset: 105.3, service: 0x01, pid: 0x5C, payload: [0x91]),
            makeEntry(sequence: 5, offset: 105.4, service: 0x01, pid: 0x07, payload: [0x84]),
            makeEntry(sequence: 6, offset: 105.5, service: 0x01, pid: 0x42, payload: [0x36, 0xB0]),
            makeEntry(sequence: 7, offset: 105.6, service: 0x01, pid: 0x46, payload: [0x37])
        ]

        let envRepo = makeEnvironmentRepo(sessionID: availableSession.id)
        let locRepo = makeLocationRepo(sessionID: availableSession.id)
        let maintPort = makeMaintenancePort()
        let roadRegPort = makeRoadRegulationPort(availableID: availableSession.id, removedID: removedSession.id)
        let capRepo = AnalysisCapabilityRepositoryFake()
        capRepo.capabilitiesByVehicleID[vehicle.id] = [
            VehiclePIDCapability(
                vehicleID: vehicle.id,
                request: OBDPIDRequest(service: 0x01, pid: 0x5C),
                isCollectionEnabled: true,
                discoveredAt: baseDate
            )
        ]

        return IntegrationFixture(
            vehicle: vehicle,
            vehicleRepo: vehicleRepo,
            sessionRepo: sessionRepo,
            rawRepo: rawRepo,
            capRepo: capRepo,
            envRepo: envRepo,
            locRepo: locRepo,
            maintPort: maintPort,
            roadRegPort: roadRegPort,
            tombstoneID: tombstoneSession.id,
            availableID: availableSession.id
        )
    }

    private func makeEnvironmentRepo(sessionID: ConnectionSessionID) -> AnalysisEnvironmentRepositoryFake {
        let envRepo = AnalysisEnvironmentRepositoryFake()
        envRepo.snapshotsBySessionID[sessionID] = DrivingEnvironmentSnapshot(
            sessionID: sessionID,
            accountIdentifier: Self.account,
            fetchedAt: baseDate,
            samplingStrategy: .everyFiveKilometers,
            totalDistanceMeters: 5_000,
            samples: [
                DrivingEnvironmentSample(
                    sequence: 0,
                    coordinate: GeoCoordinate(latitude: 35.6, longitude: 139.7)!,
                    observedAt: baseDate.addingTimeInterval(105),
                    distanceFromStartMeters: 0,
                    temperatureCelsius: 22.0,
                    humidityRatio: 0.55,
                    pressureHectopascals: 1013.0,
                    precipitationIntensityMillimetersPerHour: 0.0,
                    windSpeedMetersPerSecond: 2.0,
                    windDirectionDegrees: 180.0,
                    conditionCode: "clear",
                    symbolName: "sun.max"
                )
            ]
        )!
        return envRepo
    }

    private func makeLocationRepo(sessionID: ConnectionSessionID) -> AnalysisLocationRepositoryFake {
        let locRepo = AnalysisLocationRepositoryFake()
        locRepo.elevationBySessionID[sessionID] = [
            SessionElevationSpeedSample(
                sequence: 1,
                observedAt: baseDate.addingTimeInterval(101),
                latitude: 35.68,
                longitude: 139.76,
                altitudeMeters: 40.0,
                verticalAccuracyMeters: 5.0,
                speedMetersPerSecond: 16.0
            )!,
            SessionElevationSpeedSample(
                sequence: 2,
                observedAt: baseDate.addingTimeInterval(121),
                latitude: 35.685,
                longitude: 139.765,
                altitudeMeters: 65.0,
                verticalAccuracyMeters: 5.0,
                speedMetersPerSecond: 16.0
            )!
        ]
        return locRepo
    }

    private func makeMaintenancePort() -> AnalysisMaintenanceReadPortFake {
        let maintPort = AnalysisMaintenanceReadPortFake()
        maintPort.summary = AnalysisMaintenanceSummary(
            dueItems: [
                AnalysisMaintenanceDueItem(
                    partID: MaintenanceCatalogPartID(rawValue: "engine.lubrication.engine_oil"),
                    domains: [.engine, .thermalManagement],
                    lastPerformedAt: baseDate.addingTimeInterval(-86_400),
                    lastOdometerKilometers: 10_000,
                    dueDate: baseDate.addingTimeInterval(86_400 * 10),
                    dueOdometerKilometers: 15_000,
                    remainingKilometers: 2_970,
                    remainingDays: 10,
                    level: .soon
                )
            ],
            recordItems: [],
            latestEngineOilMetadata: AnalysisOilMaintenanceMetadata(
                performedAt: baseDate.addingTimeInterval(-86_400),
                viscosityCode: "5w40",
                oilStandard: "API SP"
            )
        )
        return maintPort
    }

    private func makeRoadRegulationPort(
        availableID: ConnectionSessionID,
        removedID: ConnectionSessionID
    ) -> AnalysisRoadRegulationSummaryPortFake {
        let roadRegPort = AnalysisRoadRegulationSummaryPortFake()
        roadRegPort.summary = AnalysisRoadRegulationSummary.aggregate(
            sessionIDs: [availableID, removedID],
            hasActiveDatasets: true,
            sessionSummariesByID: [
                availableID: AnalysisRoadRegulationSessionSummary(
                    sessionID: availableID,
                    outcome: .evaluated,
                    speedLimitTotal: 4,
                    speedLimitCompliant: 4,
                    speedLimitExceeded: 0,
                    stopTotal: 1,
                    stopCompliant: 1,
                    stopNotStopped: 0
                ),
                removedID: AnalysisRoadRegulationSessionSummary(
                    sessionID: removedID,
                    outcome: .excludedRemoved
                )
            ]
        )
        return roadRegPort
    }

    private func makeUseCase(
        vehicleRepo: AnalysisWorkspaceVehicleRepositoryFake,
        sessionRepo: MutableConnectionSessionRepositoryFake? = nil,
        rawRepo: ScriptedSessionLogRawRepository? = nil,
        capRepo: AnalysisCapabilityRepositoryFake? = nil,
        envRepo: AnalysisEnvironmentRepositoryFake = AnalysisEnvironmentRepositoryFake(),
        locRepo: AnalysisLocationRepositoryFake = AnalysisLocationRepositoryFake(),
        maintPort: AnalysisMaintenanceReadPortFake = AnalysisMaintenanceReadPortFake(),
        roadRegPort: AnalysisRoadRegulationSummaryPortFake? = nil,
        deletedSessionIDsProvider: (@MainActor (String) async throws -> Set<ConnectionSessionID>)? = nil
    ) -> LoadAnalysisWorkspaceDataUseCase {
        let resolvedSessionRepo = sessionRepo ?? MutableConnectionSessionRepositoryFake()
        let resolvedRawRepo = rawRepo ?? ScriptedSessionLogRawRepository()
        let resolvedCapRepo = capRepo ?? AnalysisCapabilityRepositoryFake()
        let resolvedRoadRegPort = roadRegPort ?? AnalysisRoadRegulationSummaryPortFake()
        let definitions = [
            makeDefinition(pid: 0x0C, key: "obd.pid.01.0C.name", bytes: 2, formula: "((A*256)+B)/4", unit: "rpm", min: 0, max: 16_383.75),
            makeDefinition(pid: 0x0D, key: "obd.pid.01.0D.name", bytes: 1, formula: "A", unit: "km/h", min: 0, max: 255),
            makeDefinition(pid: 0x05, key: "obd.pid.01.05.name", bytes: 1, formula: "A-40", unit: "°C", min: -40, max: 215),
            makeDefinition(pid: 0x5C, key: "obd.pid.01.5C.name", bytes: 1, formula: "A-40", unit: "°C", min: -40, max: 210),
            makeDefinition(pid: 0x07, key: "obd.pid.01.07.name", bytes: 1, formula: "(A-128)*100/128", unit: "%", min: -100, max: 99.22),
            makeDefinition(pid: 0x42, key: "obd.pid.01.42.name", bytes: 2, formula: "((A*256)+B)/1000", unit: "V", min: 0, max: 65.535),
            makeDefinition(pid: 0x46, key: "obd.pid.01.46.name", bytes: 1, formula: "A-40", unit: "°C", min: -40, max: 215)
        ]
        return LoadAnalysisWorkspaceDataUseCase(
            vehicleRepository: vehicleRepo,
            sessionRepository: resolvedSessionRepo,
            rawLogRepository: resolvedRawRepo,
            definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: definitions),
            capabilityRepository: resolvedCapRepo,
            environmentRepository: envRepo,
            locationRepository: locRepo,
            maintenanceReadPort: maintPort,
            roadRegulationPort: resolvedRoadRegPort,
            deletedSessionIDsProvider: deletedSessionIDsProvider,
            rawLogBatchSize: 2,
            now: { [baseDate] in baseDate.addingTimeInterval(200) }
        )
    }

    private func makeDefinition(
        pid: UInt8,
        key: String,
        bytes: Int,
        formula: String,
        unit: String,
        min: Double,
        max: Double
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: 0x01,
            pid: UInt16(pid),
            nameKey: key,
            requiredByteCount: bytes,
            formula: formula,
            unit: unit,
            minimumValue: min,
            maximumValue: max,
            sourceURI: "t://\(pid)",
            revision: 1
        )
    }

    private func makeSession(
        vehicle: VehicleProfile,
        offset: TimeInterval,
        localState: ConnectionSessionLocalRawState,
        endReason: ConnectionSessionEndReason?,
        byteCount: Int64 = 512
    ) -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: Self.account,
            startedAt: baseDate.addingTimeInterval(offset),
            vehicle: ConnectionSessionVehicle(profile: vehicle)
        )
        session.endedAt = baseDate.addingTimeInterval(offset + 30)
        session.endReason = endReason
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: localState == .empty ? 0 : 1,
            byteCount: byteCount,
            localState: localState,
            cloudState: .uploaded,
            manifestDigest: nil,
            macImportReceipt: nil
        )
        return session
    }

    private func makeEntry(
        sequence: Int64,
        offset: TimeInterval,
        service: UInt8,
        pid: UInt8,
        payload: [UInt8]
    ) -> ConnectionSessionRawLogEntry {
        ConnectionSessionRawLogEntry(
            sequence: sequence,
            observedAt: baseDate.addingTimeInterval(offset),
            batchElapsedNanoseconds: UInt64(sequence * 100_000),
            service: service,
            pid: UInt16(pid),
            payload: payload
        )
    }
}
