import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `DecodeSessionLogTimelineUseCase` の 16bit DID・ヘッダー分離・`!isDeprecated` 優先・非クラッシュ辞書を検証します。
@MainActor
final class DecodeSessionLogTimelineExtendedTests: XCTestCase {
    /// 同一 `(service: 0x22, pid)` に別ヘッダーや廃止・新改訂定義が共存してもクラッシュせず正確に復号することを検証します。
    ///
    /// 責務: `definitionLookup` の `!isDeprecated` 優先・`revision` 降順解決、および `entry.request`（`header` 付き）照合を確認します。
    func testDecodesExtendedPIDEntriesWithHeaderIsolationAndNonCrashingLookup() async throws {
        let sessionID = ConnectionSessionID()
        let baseDate = Date(timeIntervalSince1970: 1_000)

        let deprecatedOld = makeDef(service: 0x22, pid: 0x1029, header: 0x7B0, formula: "A", isDeprecated: true, revision: 5)
        let activeRev1 = makeDef(service: 0x22, pid: 0x1029, header: 0x7B0, formula: "A", isDeprecated: false, revision: 1)
        let activeRev2 = makeDef(service: 0x22, pid: 0x1029, header: 0x7B0, formula: "s16(A, B)", isDeprecated: false, revision: 2)
        let otherHeader = makeDef(service: 0x22, pid: 0x1029, header: 0x7A3, formula: "A + 10", isDeprecated: false, revision: 1)
        let experimentalNilFormula = OBDPIDDefinition(
            service: 0x22, pid: 0x1024, header: 0x7B0, vehicleModelCode: "ZD8",
            nameKey: "pid.exp", requiredByteCount: nil, formula: nil, unit: "",
            minimumValue: nil, maximumValue: nil, verificationStatus: .experimental,
            sourceURI: "projectzd8://test", revision: 2
        )

        let lookup = DecodeSessionLogTimelineUseCase.definitionLookup(
            from: [deprecatedOld, activeRev1, activeRev2, otherHeader, experimentalNilFormula]
        )
        XCTAssertEqual(lookup[OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0)]?.revision, 2)
        XCTAssertEqual(lookup[OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7A3)]?.formula, "A + 10")

        let entries = [
            ConnectionSessionRawLogEntry(
                sequence: 0, observedAt: baseDate, batchElapsedNanoseconds: 10,
                service: 0x22, pid: 0x1029, header: 0x7B0, payload: [0xFF, 0xFE]
            ),
            ConnectionSessionRawLogEntry(
                sequence: 1, observedAt: baseDate.addingTimeInterval(1), batchElapsedNanoseconds: 20,
                service: 0x22, pid: 0x1029, header: 0x7A3, payload: [0x05, 0x00]
            ),
            ConnectionSessionRawLogEntry(
                sequence: 2, observedAt: baseDate.addingTimeInterval(2), batchElapsedNanoseconds: 30,
                service: 0x22, pid: 0x1024, header: 0x7B0, payload: [0x01, 0x02]
            )
        ]

        let rawRepo = ExtendedTimelineRawRepositoryFake(entries: entries)
        let defRepo = StubOBDPIDDefinitionRepository(
            definitions: [deprecatedOld, activeRev1, activeRev2, otherHeader, experimentalNilFormula]
        )
        let useCase = DecodeSessionLogTimelineUseCase(rawLogRepository: rawRepo, definitionRepository: defRepo)

        var decoded: [SessionLogAnalysisState.TimelineSample] = []
        try await useCase.execute(sessionID: sessionID, prepared: { _ in }, batchDecoded: { decoded.append(contentsOf: $0) })

        XCTAssertEqual(decoded.count, 3)
        XCTAssertEqual(decoded[0].request, OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0))
        XCTAssertEqual(decoded[0].value, -2)
        XCTAssertEqual(decoded[1].request, OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7A3))
        XCTAssertEqual(decoded[1].value, 15)
        XCTAssertEqual(decoded[2].decodingFailure, .unavailableFormula)
        XCTAssertEqual(decoded[2].verificationStatus, .experimental)
        XCTAssertEqual(decoded[2].rawPayload, [0x01, 0x02])
        XCTAssertNil(decoded[0].rawPayload)
    }

    /// 車両属性考慮オーバーロードが適合定義を選択し、`.experimental` のみ `rawPayload` を保持し、一切の書込を行わないことを検証します。
    ///
    /// 責務: `definitionMap(...)` と `execute(...)` の車両属性フィルタ、サンプル来歴メタデータ付与、および読み取り専用動作を確認します。
    func testVehicleScopedDecodePopulatesMetadataRetainsExperimentalRawOnlyAndIsReadOnly() async throws {
        let sessionID = ConnectionSessionID()
        let baseDate = Date(timeIntervalSince1970: 2_000)

        let mtDef = OBDPIDDefinition(
            service: 0x22, pid: 0x10D2, header: 0x7A3, vehicleModelCode: "ZD8",
            canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
            transmissionType: .mt, modelYearFrom: 2022, modelYearTo: 2024, vinPrefix: "JF1ZD8",
            nameKey: "atf.mt", requiredByteCount: 1, formula: "A-50", unit: "°C",
            minimumValue: -40, maximumValue: 215, verificationStatus: .verified,
            masterSource: .bundled, sourceURI: "test://mt", revision: 9
        )
        let atDef = OBDPIDDefinition(
            service: 0x22, pid: 0x10D2, header: 0x7A3, vehicleModelCode: "ZD8",
            canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
            transmissionType: .at, modelYearFrom: 2022, modelYearTo: 2024, vinPrefix: "JF1ZD8",
            nameKey: "atf.at", requiredByteCount: 1, formula: "A-40", unit: "°C",
            minimumValue: -40, maximumValue: 215, verificationStatus: .verified,
            masterSource: .cloudkitPublic, sourceURI: "test://at", revision: 4
        )
        let expDef = OBDPIDDefinition(
            service: 0x22, pid: 0x1099, header: 0x7B0, vehicleModelCode: "ZD8",
            nameKey: "exp.pid", requiredByteCount: 1, formula: "A", unit: "raw",
            minimumValue: nil, maximumValue: nil, verificationStatus: .experimental,
            masterSource: .cloudkitPublic, sourceURI: "test://exp", revision: 2
        )

        let entries = [
            ConnectionSessionRawLogEntry(
                sequence: 0, observedAt: baseDate, batchElapsedNanoseconds: 10,
                service: 0x22, pid: 0x10D2, header: 0x7A3, payload: [0x8C]
            ),
            ConnectionSessionRawLogEntry(
                sequence: 1, observedAt: baseDate.addingTimeInterval(1), batchElapsedNanoseconds: 20,
                service: 0x22, pid: 0x1099, header: 0x7B0, payload: [0x2A, 0xFF]
            )
        ]

        let rawRepo = ExtendedTimelineRawRepositoryFake(entries: entries)
        let defRepo = RecordingDefinitionRepositoryFake(storedDefinitions: [mtDef, atDef, expDef])
        let useCase = DecodeSessionLogTimelineUseCase(rawLogRepository: rawRepo, definitionRepository: defRepo)

        let scopedMap = try useCase.definitionMap(
            vehicleModelCode: "ZD8",
            modelYear: 2023,
            vinPrefix: "JF1ZD8AA1P",
            transmissionType: .at
        )
        XCTAssertEqual(scopedMap[OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)]?.revision, 4)

        var decoded: [SessionLogAnalysisState.TimelineSample] = []
        try await useCase.execute(
            sessionID: sessionID,
            vehicleModelCode: "ZD8",
            modelYear: 2023,
            vinPrefix: "JF1ZD8AA1P",
            transmissionType: .at,
            metricPreferences: [:],
            prepared: { _ in },
            batchDecoded: { decoded.append(contentsOf: $0) }
        )

        XCTAssertEqual(decoded.count, 2)
        XCTAssertEqual(decoded[0].value, 100)
        XCTAssertEqual(decoded[0].appliedDefinitionRevision, 4)
        XCTAssertEqual(decoded[0].verificationStatus, .verified)
        XCTAssertEqual(decoded[0].canonicalMetricKey, CanonicalMetricKey.atFluidTemperature.rawValue)
        XCTAssertEqual(decoded[0].masterSource, .cloudkitPublic)
        XCTAssertNil(decoded[0].rawPayload)

        XCTAssertEqual(decoded[1].value, 42)
        XCTAssertEqual(decoded[1].appliedDefinitionRevision, 2)
        XCTAssertEqual(decoded[1].verificationStatus, .experimental)
        XCTAssertEqual(decoded[1].masterSource, .cloudkitPublic)
        XCTAssertEqual(decoded[1].rawPayload, [0x2A, 0xFF])
        XCTAssertEqual(rawRepo.mutatingCallCount, 0)
        XCTAssertEqual(defRepo.upsertCount, 0)
    }

    private func makeDef(
        service: UInt8,
        pid: UInt16,
        header: UInt16,
        formula: String,
        isDeprecated: Bool,
        revision: Int
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: service, pid: pid, header: header, vehicleModelCode: "ZD8",
            nameKey: "pid.\(pid)", requiredByteCount: 2, formula: formula, unit: "u",
            minimumValue: nil, maximumValue: nil, isDeprecated: isDeprecated,
            sourceURI: "projectzd8://test", revision: revision
        )
    }
}

private final class ExtendedTimelineRawRepositoryFake: ConnectionSessionRawLogRepository, @unchecked Sendable {
    let entries: [ConnectionSessionRawLogEntry]
    private(set) var mutatingCallCount = 0

    init(entries: [ConnectionSessionRawLogEntry]) {
        self.entries = entries
    }

    func entries(for sessionID: ConnectionSessionID) throws -> [ConnectionSessionRawLogEntry] { entries }
    func entryCount(for sessionID: ConnectionSessionID) throws -> Int { entries.count }
    func entries(for sessionID: ConnectionSessionID, after sequence: Int64?, limit: Int) throws -> [ConnectionSessionRawLogEntry] {
        let filtered = sequence.map { seq in entries.filter { $0.sequence > seq } } ?? entries
        return Array(filtered.prefix(limit))
    }
    func entries(for vehicleID: VehicleID, accountIdentifier: String) throws -> [VehicleConnectionSessionRawLogEntry] { [] }
    func markCloudUploaded(sessionID: ConnectionSessionID, manifestDigest: String) throws { mutatingCallCount += 1 }
    func markCloudUploadFailed(sessionID: ConnectionSessionID) throws { mutatingCallCount += 1 }
    func markMacImported(_ receipt: ConnectionSessionMacImportReceipt, sessionID: ConnectionSessionID) throws { mutatingCallCount += 1 }
    func importVerifiedTransfer(_ transfer: VerifiedConnectionSessionTransfer) throws { mutatingCallCount += 1 }
    func restoreVerifiedTransfer(_ transfer: VerifiedConnectionSessionTransfer) throws { mutatingCallCount += 1 }
    func markRawLogAccessed(at date: Date, sessionID: ConnectionSessionID) throws { mutatingCallCount += 1 }
    func removeLocalEntries(for sessionID: ConnectionSessionID) throws { mutatingCallCount += 1 }
}

private final class RecordingDefinitionRepositoryFake: OBDPIDDefinitionRepository, @unchecked Sendable {
    let storedDefinitions: [OBDPIDDefinition]
    private(set) var upsertCount = 0

    init(storedDefinitions: [OBDPIDDefinition]) {
        self.storedDefinitions = storedDefinitions
    }

    func definitions() throws -> [OBDPIDDefinition] { storedDefinitions }
    func upsert(_ definition: OBDPIDDefinition) throws { upsertCount += 1 }
    func definition(service: UInt8, pid: UInt16, header: UInt16?) throws -> OBDPIDDefinition? {
        storedDefinitions.first { $0.service == service && $0.pid == pid && $0.header == header }
    }
}
