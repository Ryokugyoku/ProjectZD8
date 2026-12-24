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

private struct ExtendedTimelineRawRepositoryFake: ConnectionSessionRawLogRepository {
    let entries: [ConnectionSessionRawLogEntry]

    func entries(for sessionID: ConnectionSessionID) throws -> [ConnectionSessionRawLogEntry] { entries }
    func entryCount(for sessionID: ConnectionSessionID) throws -> Int { entries.count }
    func entries(for sessionID: ConnectionSessionID, after sequence: Int64?, limit: Int) throws -> [ConnectionSessionRawLogEntry] {
        let filtered = sequence.map { seq in entries.filter { $0.sequence > seq } } ?? entries
        return Array(filtered.prefix(limit))
    }
    func entries(for vehicleID: VehicleID, accountIdentifier: String) throws -> [VehicleConnectionSessionRawLogEntry] { [] }
    func markCloudUploaded(sessionID: ConnectionSessionID, manifestDigest: String) throws {}
    func markCloudUploadFailed(sessionID: ConnectionSessionID) throws {}
    func markMacImported(_ receipt: ConnectionSessionMacImportReceipt, sessionID: ConnectionSessionID) throws {}
    func importVerifiedTransfer(_ transfer: VerifiedConnectionSessionTransfer) throws {}
    func restoreVerifiedTransfer(_ transfer: VerifiedConnectionSessionTransfer) throws {}
    func markRawLogAccessed(at date: Date, sessionID: ConnectionSessionID) throws {}
    func removeLocalEntries(for sessionID: ConnectionSessionID) throws {}
}
