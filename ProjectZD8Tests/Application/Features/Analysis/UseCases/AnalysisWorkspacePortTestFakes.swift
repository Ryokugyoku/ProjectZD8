import Foundation
@testable import ProjectZD8
import ZD8Domain

/// `nonisolated` な複数セッション位置標高サマリー取得を記録するテスト用 Fake です。
nonisolated final class AnalysisLocationRepositoryFake: ConnectionSessionLocationRepository, @unchecked Sendable {
    var elevationBySessionID: [ConnectionSessionID: [SessionElevationSpeedSample]] = [:]
    var error: Error?
    private(set) var batchRequestedSessionIDs: [[ConnectionSessionID]] = []

    func appendSample(_ fix: LocationFix, for sessionID: ConnectionSessionID) throws {}
    func samples(for sessionID: ConnectionSessionID) throws -> [ConnectionSessionLocationSample] { [] }

    nonisolated func altitudeAndSpeedSummaries(
        for sessionIDs: [ConnectionSessionID]
    ) throws -> [ConnectionSessionID: [SessionElevationSpeedSample]] {
        batchRequestedSessionIDs.append(sessionIDs)
        if let error { throw error }
        return sessionIDs.reduce(into: [:]) { partial, id in
            if let items = elevationBySessionID[id] { partial[id] = items }
        }
    }

    func appendEvent(_ kind: ConnectionSessionLocationEventKind, occurredAt: Date, for sessionID: ConnectionSessionID) throws {}
    func events(for sessionID: ConnectionSessionID) throws -> [ConnectionSessionLocationEvent] { [] }
}

/// `AnalysisMaintenanceReadPort` のテスト用 Fake です。
nonisolated final class AnalysisMaintenanceReadPortFake: AnalysisMaintenanceReadPort, @unchecked Sendable {
    var summary: AnalysisMaintenanceSummary = .empty
    var error: Error?
    private(set) var requestedOdometers: [Double?] = []

    func loadSummary(
        vehicleID: VehicleID,
        accountIdentifier: String,
        currentOdometerKilometers: Double?,
        referenceDate: Date
    ) async throws -> AnalysisMaintenanceSummary {
        requestedOdometers.append(currentOdometerKilometers)
        if let error { throw error }
        return summary
    }
}

/// `AnalysisRoadRegulationSummaryPort` のテスト用 Fake です。
@MainActor
final class AnalysisRoadRegulationSummaryPortFake: AnalysisRoadRegulationSummaryPort {
    var summary: AnalysisRoadRegulationSummary = .empty
    var error: Error?
    private(set) var requestedSessionIDLists: [[ConnectionSessionID]] = []

    func summarize(sessions: [ConnectionSession]) async throws -> AnalysisRoadRegulationSummary {
        requestedSessionIDLists.append(sessions.map(\.id))
        if let error { throw error }
        return summary
    }
}

/// `VehiclePIDCapabilityRepository` のテスト用 Fake です。
@MainActor
final class AnalysisCapabilityRepositoryFake: VehiclePIDCapabilityRepository {
    var capabilitiesByVehicleID: [VehicleID: [VehiclePIDCapability]] = [:]

    func capabilities(for vehicleID: VehicleID) throws -> [VehiclePIDCapability] {
        capabilitiesByVehicleID[vehicleID] ?? []
    }

    func insertInitial(_ capabilities: [VehiclePIDCapability], for vehicleID: VehicleID) throws {}
    func mergeDiscovered(_ capabilities: [VehiclePIDCapability], for vehicleID: VehicleID) throws {}
    func setCollectionEnabled(_ isEnabled: Bool, for request: OBDPIDRequest, vehicleID: VehicleID) throws {}
}
