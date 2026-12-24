import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// インメモリ GRDB 上で 100 セッション規模の横断読込（環境スナップショット・位置サンプル・PID絞り込み Raw ログ）の性能と件数整合を検証します。
@MainActor
final class GRDBCrossSessionAnalysisQueryBenchmarkTests: XCTestCase {
    private static let sessionCount = 100
    private static let otherAccountNoiseSessionCount = 20
    private static let environmentSamplesPerSession = 10
    private static let locationSamplesPerSession = 60
    private static let rawRowsPerSession = 600
    private static let targetRawRowsPerSession = 550
    private static let rawLogBatchSize = 512

    private static let targetRequests: Set<OBDPIDRequest> = [
        OBDPIDRequest(service: 0x01, pid: 0x0C),
        OBDPIDRequest(service: 0x01, pid: 0x0D),
        OBDPIDRequest(service: 0x01, pid: 0x05),
        OBDPIDRequest(service: 0x01, pid: 0x5C)
    ]

    /// 100 セッション分の環境スナップショット一括読込・位置サマリー一括読込・512件ページング Raw 読込が実用上限内に収まることを検証します。
    ///
    /// 責務: 既存ローカル DB に触れずインメモリ SQLite 上で他アカウント混在下の横断読込性能と全件取得・隔離の正確性を確認します。
    func testInMemory100SessionsCrossQueryBenchmarkWithinPracticalBudget() throws {
        let queue = try DatabaseQueue()
        let sessions = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let locations = try GRDBConnectionSessionLocationRepository(databaseQueue: queue)
        let environments = try GRDBDrivingEnvironmentSnapshotRepository(databaseQueue: queue)

        let sessionIDs = (0..<Self.sessionCount).map { _ in ConnectionSessionID() }
        let otherAccountSessionIDs = (0..<Self.otherAccountNoiseSessionCount).map { _ in ConnectionSessionID() }
        try seedBenchmarkDataset(sessionIDs: sessionIDs, accountIdentifier: "bench-account", into: queue)
        try seedBenchmarkDataset(sessionIDs: otherAccountSessionIDs, accountIdentifier: "other-account", into: queue)

        let clock = ContinuousClock()

        let envStart = clock.now
        let envSnapshots = try environments.snapshots(
            for: sessionIDs + otherAccountSessionIDs,
            accountIdentifier: "bench-account"
        )
        let envDuration = clock.now - envStart

        let locStart = clock.now
        let locationSummaries = try locations.altitudeAndSpeedSummaries(for: sessionIDs)
        let locDuration = clock.now - locStart

        let rawStart = clock.now
        let rawPagesBySession = try fetchMatchedRawPages(sessionIDs: sessionIDs, sessions: sessions)
        let rawDuration = clock.now - rawStart

        let totalSeconds = seconds(from: envDuration + locDuration + rawDuration)
        let summary = String(
            format: "[C4 Benchmark] 100 sessions: env=%.3fms loc=%.3fms raw(512-paging)=%.3fms total=%.3fms",
            seconds(from: envDuration) * 1_000,
            seconds(from: locDuration) * 1_000,
            seconds(from: rawDuration) * 1_000,
            totalSeconds * 1_000
        )
        print(summary)
        XCTContext.runActivity(named: summary) { activity in
            let attachment = XCTAttachment(string: summary)
            attachment.name = "c4-benchmark-summary"
            attachment.lifetime = .keepAlways
            activity.add(attachment)
        }

        XCTAssertEqual(Set(envSnapshots.keys), Set(sessionIDs))
        XCTAssertEqual(envSnapshots.values.reduce(0) { $0 + $1.samples.count }, Self.sessionCount * Self.environmentSamplesPerSession)
        XCTAssertEqual(Set(locationSummaries.keys), Set(sessionIDs))
        XCTAssertEqual(locationSummaries.values.reduce(0) { $0 + $1.count }, Self.sessionCount * Self.locationSamplesPerSession)

        // 各セッションは 600 行（先頭 550 行が 4 対象 PID 循環、末尾 50 行が対象外 PID 0x0F）。
        // 512 件ページングで [512, 38] の 2 ページが返り、100 セッション合計 55,000 行となる。
        try verifyMatchedRawPages(rawPagesBySession, expectedSessionIDs: sessionIDs)
        XCTAssertLessThan(totalSeconds, 10.0)
    }

    // MARK: - Helpers

    /// インメモリ DB へ指定アカウント分の親セッション・環境・位置・Raw ログを 1 トランザクションで投入します。
    ///
    /// 責務: ベンチマーク対象および他アカウントノイズのテーブル行を高速かつ決定論的に準備します。
    private func seedBenchmarkDataset(
        sessionIDs: [ConnectionSessionID],
        accountIdentifier: String,
        into queue: DatabaseQueue
    ) throws {
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)
        let targetCycle: [UInt8] = [0x0C, 0x0D, 0x05, 0x5C]
        try queue.write { database in
            for (sessionIndex, id) in sessionIDs.enumerated() {
                let start = baseDate.addingTimeInterval(Double(sessionIndex * 1_000))
                var session = ConnectionSession(id: id, accountIdentifier: accountIdentifier, startedAt: start)
                session.endedAt = start.addingTimeInterval(600)
                session.endReason = .userDisconnected
                try ConnectionSessionRecord(session: session).insert(database)

                try seedEnvironment(sessionID: id, accountIdentifier: accountIdentifier, baseDate: start, into: database)
                try seedLocations(sessionID: id, baseDate: start, into: database)
                try seedRawLogs(sessionID: id, baseDate: start, targetCycle: targetCycle, into: database)
            }
        }
    }

    /// 1 セッション分の環境スナップショットと 10 件のサンプルを挿入します。
    ///
    /// 責務: `driving_environment_snapshots` と `driving_environment_samples` の 1 セッション分を構築します。
    private func seedEnvironment(
        sessionID: ConnectionSessionID,
        accountIdentifier: String,
        baseDate: Date,
        into database: Database
    ) throws {
        let samples = (0..<Self.environmentSamplesPerSession).map { seq in
            DrivingEnvironmentSample(
                sequence: seq,
                coordinate: GeoCoordinate(latitude: 35.6812, longitude: 139.7671)!,
                observedAt: baseDate.addingTimeInterval(Double(seq * 10)),
                distanceFromStartMeters: Double(seq * 5_000),
                temperatureCelsius: 20.0
            )
        }
        let snapshot = DrivingEnvironmentSnapshot(
            sessionID: sessionID,
            accountIdentifier: accountIdentifier,
            fetchedAt: baseDate.addingTimeInterval(700),
            samplingStrategy: .everyFiveKilometers,
            totalDistanceMeters: 45_000,
            samples: samples
        )!
        try DrivingEnvironmentSnapshotRecord(snapshot: snapshot, isPendingRemoteUpload: false).insert(database)
        for sample in samples {
            try DrivingEnvironmentSampleRecord(sample: sample, sessionID: sessionID).insert(database)
        }
    }

    /// 1 セッション分の 60 件の位置サンプルを挿入します。
    ///
    /// 責務: `connection_session_location_samples` の 1 セッション分を構築します。
    private func seedLocations(sessionID: ConnectionSessionID, baseDate: Date, into database: Database) throws {
        for seq in 0..<Self.locationSamplesPerSession {
            let fix = LocationFix(
                latitude: 35.68 + Double(seq) * 0.0001,
                longitude: 139.76 + Double(seq) * 0.0001,
                altitudeMeters: 40.0 + Double(seq) * 0.5,
                horizontalAccuracyMeters: 5.0,
                verticalAccuracyMeters: 3.0,
                speedMetersPerSecond: 15.0,
                courseDegrees: 90.0,
                observedAt: baseDate.addingTimeInterval(Double(seq)),
                monotonicNanoseconds: UInt64(seq + 1) * 1_000_000
            )!
            try ConnectionSessionLocationSampleRecord(fix: fix, sequence: Int64(seq), sessionID: sessionID).insert(database)
        }
    }

    /// 1 セッション分の 600 件の Raw ログ（550 件対象 PID + 50 件対象外 PID）を挿入します。
    ///
    /// 責務: 512 件ページングの複数ページ跨ぎと PID フィルタの両方が働く Raw ログ行を構築します。
    private func seedRawLogs(
        sessionID: ConnectionSessionID,
        baseDate: Date,
        targetCycle: [UInt8],
        into database: Database
    ) throws {
        for seq in 0..<Self.rawRowsPerSession {
            let pid: UInt8 = seq < Self.targetRawRowsPerSession ? targetCycle[seq % targetCycle.count] : 0x0F
            let entry = ConnectionSessionRawLogEntry(
                sequence: Int64(seq),
                observedAt: baseDate.addingTimeInterval(Double(seq) * 0.1),
                batchElapsedNanoseconds: UInt64(seq) * 100_000,
                service: 0x01,
                pid: UInt16(pid),
                payload: [0x10, 0x20],
                monotonicNanoseconds: UInt64(seq + 1) * 100_000,
                segmentOrdinal: 0
            )
            try ConnectionSessionRawLogRecord(entry: entry, sessionID: sessionID).insert(database)
        }
    }

    /// 全セッションに対して `entries(for:matching:after:limit:)`（`limit = 512`）を実行しページ単位の結果を返します。
    ///
    /// 責務: `LoadVehicleConditionSummaryUseCase` と同じカーソルページング方式で全対象 Raw 行を読み出します。
    private func fetchMatchedRawPages(
        sessionIDs: [ConnectionSessionID],
        sessions: GRDBConnectionSessionRepository
    ) throws -> [ConnectionSessionID: [[ConnectionSessionRawLogEntry]]] {
        var pagesBySession: [ConnectionSessionID: [[ConnectionSessionRawLogEntry]]] = [:]
        for sessionID in sessionIDs {
            var sessionPages: [[ConnectionSessionRawLogEntry]] = []
            var lastSequence: Int64?
            while true {
                let page = try sessions.entries(
                    for: sessionID,
                    matching: Self.targetRequests,
                    after: lastSequence,
                    limit: Self.rawLogBatchSize
                )
                guard !page.isEmpty else { break }
                sessionPages.append(page)
                lastSequence = page.last?.sequence
            }
            pagesBySession[sessionID] = sessionPages
        }
        return pagesBySession
    }

    /// 取得した全セッションのページ群が `[512, 38]` 件、対象 PID のみ、重複なし連番であることを検証します。
    ///
    /// 責務: ページ境界での重複・欠落および対象外 PID（`0x0F`）の非混入を全セッション分で確認します。
    private func verifyMatchedRawPages(
        _ pagesBySession: [ConnectionSessionID: [[ConnectionSessionRawLogEntry]]],
        expectedSessionIDs: [ConnectionSessionID]
    ) throws {
        let expectedSequences = (0..<Self.targetRawRowsPerSession).map(Int64.init)
        var totalCount = 0
        for sessionID in expectedSessionIDs {
            let pages = try XCTUnwrap(pagesBySession[sessionID])
            XCTAssertEqual(pages.map(\.count), [512, 38])
            let flattened = pages.flatMap { $0 }
            XCTAssertEqual(flattened.map(\.sequence), expectedSequences)
            XCTAssertTrue(flattened.allSatisfy { Self.targetRequests.contains(OBDPIDRequest(service: $0.service, pid: $0.pid)) })
            totalCount += flattened.count
        }
        XCTAssertEqual(totalCount, Self.sessionCount * Self.targetRawRowsPerSession)
    }

    /// `Duration` を秒単位の `Double` へ変換します。
    ///
    /// 責務: `ContinuousClock` の計測差分を実用上限アサートおよびログ出力用の秒数へ変換します。
    private func seconds(from duration: Duration) -> Double {
        let components = duration.components
        return Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}
