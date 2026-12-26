import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `GRDBConnectionSessionRepository` の Raw ログ一括集計（N+1 解消）を検証します。
@MainActor
final class GRDBConnectionSessionRepositoryRawSummaryBatchTests: XCTestCase {
    /// SQLite trace で `connection_session_raw_logs` への SELECT 回数を数えるテスト用DB環境です。
    private final class QueryCounter {
        /// 計測した `SELECT ... FROM connection_session_raw_logs` の発行回数です。
        var rawSelectCount = 0

        /// 計測対象の SQL 文を記録します。
        ///
        /// 責務: Rawログテーブルに対する SELECT 実行回数を加算します。
        /// - Parameter sql: 実行された SQL 文。
        func record(_ sql: String) {
            let lowered = sql.lowercased()
            if lowered.contains("from connection_session_raw_logs"), lowered.contains("select") {
                rawSelectCount += 1
            }
        }
    }

    /// 複数セッション取得時は通常Raw・拡張PID・0件・除去済みを正しく復元し、集計SELECTは1回で済みます。
    ///
    /// 責務: `sessions(for:)` の一括 `GROUP BY` 集計が意味論を維持しつつ N+1 クエリを発行しないことを確認します。
    func testSessionsBatchAggregatesRawSummariesInSingleQuery() throws {
        let (queue, repository, counter) = try makeInstrumentedRepository()
        let appender = GRDBConnectionSessionRawLogTestAppender(queue: queue)

        let standard = try seedSession(startedAt: 400, repository: repository)
        try appender.append(GRDBConnectionSessionRepositoryFixtures.observation(payload: [0x01, 0x02]), to: standard.id)
        try appender.append(GRDBConnectionSessionRepositoryFixtures.observation(payload: [0x03]), to: standard.id)

        let extended = try seedSession(startedAt: 300, repository: repository)
        let extObservation = OBDRawResponseObservation(
            observedAt: Date(timeIntervalSince1970: 1_000),
            batchElapsedNanoseconds: 1_000,
            request: OBDPIDRequest(service: 0x22, pid: 0x0105, header: 0x7E0),
            payload: [0xAA, 0xBB, 0xCC, 0xDD]
        )
        try appender.append(extObservation, to: extended.id)

        let empty = try seedSession(startedAt: 200, repository: repository)
        let removed = try seedSession(startedAt: 100, repository: repository)
        try queue.write { database in
            _ = try ConnectionSessionRecord
                .filter(key: removed.id.rawValue.uuidString.lowercased())
                .updateAll(
                    database,
                    Column("rawRecordCount").set(to: 9),
                    Column("rawByteCount").set(to: 90),
                    Column("localRawState").set(to: "removed")
                )
        }
        let extra = try seedSession(startedAt: 50, repository: repository)
        try appender.append(GRDBConnectionSessionRepositoryFixtures.observation(payload: [0x09]), to: extra.id)

        counter.rawSelectCount = 0
        let loaded = try repository.sessions(for: "account")

        XCTAssertEqual(counter.rawSelectCount, 1)
        let byID = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, $0) })
        XCTAssertEqual(byID[standard.id]?.rawLogSummary.recordCount, 2)
        XCTAssertEqual(byID[standard.id]?.rawLogSummary.byteCount, 3)
        XCTAssertEqual(byID[standard.id]?.rawLogSummary.localState, .available)
        XCTAssertEqual(byID[extended.id]?.rawLogSummary.recordCount, 1)
        XCTAssertEqual(byID[extended.id]?.rawLogSummary.byteCount, 4)
        XCTAssertEqual(byID[extended.id]?.requiresExtendedPIDFormat, true)
        XCTAssertEqual(byID[empty.id]?.rawLogSummary.recordCount, 0)
        XCTAssertEqual(byID[empty.id]?.rawLogSummary.byteCount, 0)
        XCTAssertEqual(byID[removed.id]?.rawLogSummary.recordCount, 9)
        XCTAssertEqual(byID[removed.id]?.rawLogSummary.byteCount, 90)
        XCTAssertEqual(byID[removed.id]?.rawLogSummary.localState, .removed)
        XCTAssertEqual(byID[extra.id]?.rawLogSummary.recordCount, 1)
    }

    /// 未紐付けVIN付き・車両不明一覧でも複数セッションのRaw集計が1回のSELECTで完了します。
    ///
    /// 責務: `unassignedSessionsWithObservedVIN(for:)` と `vehicleUnknownSessions(for:)` の N+1 解消を確認します。
    func testObservedVINAndVehicleUnknownSessionsAggregateInSingleQuery() throws {
        let (queue, repository, counter) = try makeInstrumentedRepository()
        let appender = GRDBConnectionSessionRawLogTestAppender(queue: queue)

        var vinIDs: [ConnectionSessionID] = []
        var unknownIDs: [ConnectionSessionID] = []
        for index in 0..<3 {
            let started = Date(timeIntervalSince1970: Double(100 + index * 10))
            let vinSession = ConnectionSession(accountIdentifier: "account", startedAt: started, observedVIN: "VIN\(index)")
            try repository.save(vinSession)
            try appender.append(GRDBConnectionSessionRepositoryFixtures.observation(payload: [0x01, 0x02]), to: vinSession.id)
            vinIDs.append(vinSession.id)

            var unknownSession = ConnectionSession(accountIdentifier: "account", startedAt: started)
            try repository.save(unknownSession)
            try appender.append(GRDBConnectionSessionRepositoryFixtures.observation(payload: [0x05]), to: unknownSession.id)
            unknownSession.endedAt = started.addingTimeInterval(5)
            unknownSession.endReason = .userDisconnected
            try repository.save(unknownSession)
            unknownIDs.append(unknownSession.id)
        }

        counter.rawSelectCount = 0
        let vinLoaded = try repository.unassignedSessionsWithObservedVIN(for: "account")
        XCTAssertEqual(counter.rawSelectCount, 1)
        XCTAssertEqual(Set(vinLoaded.map(\.id)), Set(vinIDs))
        XCTAssertTrue(vinLoaded.allSatisfy { $0.rawLogSummary.recordCount == 1 && $0.rawLogSummary.byteCount == 2 })

        counter.rawSelectCount = 0
        let unknownLoaded = try repository.vehicleUnknownSessions(for: "account")
        XCTAssertEqual(counter.rawSelectCount, 1)
        XCTAssertEqual(Set(unknownLoaded.map(\.id)), Set(unknownIDs))
        XCTAssertTrue(unknownLoaded.allSatisfy { $0.rawLogSummary.recordCount == 1 && $0.rawLogSummary.byteCount == 1 })
    }

    /// 一括集計は全セッションが `.removed` の場合に `connection_session_raw_logs` を照会しません。
    ///
    /// 責務: 対象キーが空の場合に不要な集計SQLを発行しないことを確認します。
    func testSessionsSkipRawSummaryQueryWhenAllRemoved() throws {
        let (queue, repository, counter) = try makeInstrumentedRepository()
        let session = try seedSession(startedAt: 100, repository: repository)
        try queue.write { database in
            _ = try ConnectionSessionRecord
                .filter(key: session.id.rawValue.uuidString.lowercased())
                .updateAll(database, Column("localRawState").set(to: "removed"))
        }

        counter.rawSelectCount = 0
        let loaded = try repository.sessions(for: "account")
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(counter.rawSelectCount, 0)
    }

    /// SQL トレース付きのインメモリ DB と検証対象 Repository を生成します。
    ///
    /// 責務: Rawログテーブルに対する SELECT 発行回数を計測できるテスト環境を組み立てます。
    /// - Returns: DB Queue、Repository、クエリカウンタの組。
    /// - Throws: DB作成またはMigrationの失敗。
    private func makeInstrumentedRepository() throws -> (DatabaseQueue, GRDBConnectionSessionRepository, QueryCounter) {
        let counter = QueryCounter()
        var configuration = Configuration()
        configuration.prepareDatabase { database in
            database.trace { event in
                if case let .statement(statement) = event {
                    counter.record(statement.sql)
                }
            }
        }
        let queue = try DatabaseQueue(configuration: configuration)
        let repository = try GRDBConnectionSessionRepository(databaseQueue: queue)
        return (queue, repository, counter)
    }

    /// 検証用セッションを保存して返します。
    ///
    /// 責務: 指定開始時刻の未終了セッションをテストDBへ登録します。
    /// - Parameters:
    ///   - startedAt: Unix epochからの開始秒。
    ///   - repository: 保存先Repository。
    /// - Returns: 保存済みセッション。
    /// - Throws: SQLite保存失敗。
    private func seedSession(
        startedAt: TimeInterval,
        repository: GRDBConnectionSessionRepository
    ) throws -> ConnectionSession {
        let session = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: startedAt)
        )
        try repository.save(session)
        return session
    }
}
