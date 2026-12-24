import Foundation
import XCTest
@testable import ZD8Domain

/// Domain Repository プロトコル拡張の走行KPI関連デフォルト実装を検証します。
@MainActor
final class ConnectionSessionRepositoryDefaultsDrivingKPITests: XCTestCase {
    /// `ConnectionSessionRawLogRepository.entries(for:matching:after:limit:)` のデフォルト実装が非対象PID混在ページを跨いで正確に収集することを検証します。
    ///
    /// 責務: 空要求・`limit <= 0` 境界および複数ページ走査時のカーソル連続性・取りこぼしなし・上限途中終了を確認します。
    func testRawLogRepositoryDefaultEntriesMatchingPaginatesAcrossNonMatchingEntries() throws {
        let sessionID = ConnectionSessionID()
        let repo = MinimalRawLogRepository(entries: [
            rawEntry(seq: 1, pid: 0x04), // 非対象
            rawEntry(seq: 2, pid: 0x05), // 対象 1
            rawEntry(seq: 3, pid: 0x04), // 非対象
            rawEntry(seq: 4, pid: 0x0B), // 非対象
            rawEntry(seq: 5, pid: 0x0C), // 対象 2
            rawEntry(seq: 6, pid: 0x0D), // 対象 3
            rawEntry(seq: 7, pid: 0x5C)  // 対象 4
        ])

        XCTAssertEqual(
            try repo.entries(for: sessionID, matching: [], after: nil, limit: 2),
            []
        )
        XCTAssertEqual(
            try repo.entries(for: sessionID, matching: ConnectionSessionDrivingKPIExtractor.targetRequests, after: nil, limit: 0),
            []
        )

        let page1 = try repo.entries(
            for: sessionID,
            matching: ConnectionSessionDrivingKPIExtractor.targetRequests,
            after: nil,
            limit: 2
        )
        XCTAssertEqual(page1.map(\.sequence), [2, 5])

        let page2 = try repo.entries(
            for: sessionID,
            matching: ConnectionSessionDrivingKPIExtractor.targetRequests,
            after: page1.last?.sequence,
            limit: 2
        )
        XCTAssertEqual(page2.map(\.sequence), [6, 7])

        let page3 = try repo.entries(
            for: sessionID,
            matching: ConnectionSessionDrivingKPIExtractor.targetRequests,
            after: page2.last?.sequence,
            limit: 2
        )
        XCTAssertEqual(page3, [])
    }

    /// `ConnectionSessionRepository.saveDrivingKPI(_:for:accountIdentifier:)` のデフォルト実装がガード条件と保存を正しく行うことを検証します。
    ///
    /// 責務: 未終了・他アカウント・不在・既集計時は `nil` で `save` 未呼出、終了済み未集計時は `save` 経由で保存することを確認します。
    func testSessionRepositoryDefaultSaveDrivingKPIGuardsAndPersists() throws {
        let kpi = ConnectionSessionDrivingKPI(maxRPM: 6_300, computedAt: Date(timeIntervalSince1970: 500))
        let unended = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 10))
        var ended = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 20))
        ended.endedAt = Date(timeIntervalSince1970: 30)
        ended.endReason = .userDisconnected

        let repo = MinimalSessionRepository(sessions: [unended, ended])

        XCTAssertNil(try repo.saveDrivingKPI(kpi, for: unended.id, accountIdentifier: "account"))
        XCTAssertNil(try repo.saveDrivingKPI(kpi, for: ended.id, accountIdentifier: "other-account"))
        XCTAssertNil(try repo.saveDrivingKPI(kpi, for: ConnectionSessionID(), accountIdentifier: "account"))
        XCTAssertEqual(repo.saveCallCount, 0)

        let saved = try XCTUnwrap(repo.saveDrivingKPI(kpi, for: ended.id, accountIdentifier: "account"))
        XCTAssertEqual(saved.drivingKPI, kpi)
        XCTAssertEqual(repo.saveCallCount, 1)

        // 既集計済みへの再呼出は拒否され save されない
        XCTAssertNil(try repo.saveDrivingKPI(kpi, for: ended.id, accountIdentifier: "account"))
        XCTAssertEqual(repo.saveCallCount, 1)
    }

    private func rawEntry(seq: Int64, pid: UInt16) -> ConnectionSessionRawLogEntry {
        ConnectionSessionRawLogEntry(
            sequence: seq,
            observedAt: Date(timeIntervalSince1970: TimeInterval(seq)),
            batchElapsedNanoseconds: UInt64(seq) * 1_000,
            service: 0x01,
            pid: pid,
            payload: [0x10, 0x20]
        )
    }
}

private final class MinimalRawLogRepository: ConnectionSessionRawLogRepository {
    private let storedEntries: [ConnectionSessionRawLogEntry]

    init(entries: [ConnectionSessionRawLogEntry]) {
        self.storedEntries = entries
    }

    func entries(for sessionID: ConnectionSessionID) throws -> [ConnectionSessionRawLogEntry] { storedEntries }
    func entries(for vehicleID: VehicleID, accountIdentifier: String) throws -> [VehicleConnectionSessionRawLogEntry] { [] }
    func markCloudUploaded(sessionID: ConnectionSessionID, manifestDigest: String) throws {}
    func markCloudUploadFailed(sessionID: ConnectionSessionID) throws {}
    func markMacImported(_ receipt: ConnectionSessionMacImportReceipt, sessionID: ConnectionSessionID) throws {}
    func importVerifiedTransfer(_ transfer: VerifiedConnectionSessionTransfer) throws {}
    func removeLocalEntries(for sessionID: ConnectionSessionID) throws {}
}

private final class MinimalSessionRepository: ConnectionSessionRepository {
    private var storage: [ConnectionSessionID: ConnectionSession]
    private(set) var saveCallCount = 0

    init(sessions: [ConnectionSession]) {
        self.storage = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0) })
    }

    func save(_ session: ConnectionSession) throws {
        saveCallCount += 1
        storage[session.id] = session
    }

    func sessions(for accountIdentifier: String) throws -> [ConnectionSession] {
        storage.values.filter { $0.accountIdentifier == accountIdentifier }
    }
}
