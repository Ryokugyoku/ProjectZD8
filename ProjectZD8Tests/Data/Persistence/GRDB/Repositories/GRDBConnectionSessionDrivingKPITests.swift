import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// マイグレーション #14、CHECK制約、原子的 `saveDrivingKPI`、CAS、`entries(matching:)`、`Unavailable` を検証します。
@MainActor
final class GRDBConnectionSessionDrivingKPITests: XCTestCase {
    /// マイグレーション #14 適用後の既存セッション行が `drivingKPI == nil` で読み出せ、後続のKPI保存ができることを検証します。
    ///
    /// 責務: #13 時点で挿入済みの行に対し #14 を適用しても破壊が起きず、未集計として読取・後から保存できることを確認します。
    func testMigration14PreservesExistingRowsAsUncomputedAndAllowsSubsequentKPISave() throws {
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(
            queue,
            upTo: "release_v1_add_driving_environment_snapshots"
        )
        let sessionID = ConnectionSessionID()
        try queue.write { database in
            try database.execute(
                sql: """
                    INSERT INTO connection_sessions
                    (id, accountIdentifier, startedAt, endedAt, endReason, rawRecordCount, rawByteCount, localRawState, cloudSyncState)
                    VALUES (?, 'account', '2026-01-01 00:00:00.000', '2026-01-01 00:10:00.000', 'userDisconnected', 0, 0, 'empty', 'notUploaded')
                    """,
                arguments: [sessionID.rawValue.uuidString.lowercased()]
            )
        }

        let repository = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let migrated = try XCTUnwrap(repository.sessions(for: "account").first { $0.id == sessionID })
        XCTAssertNil(migrated.drivingKPI)

        let kpi = ConnectionSessionDrivingKPI(maxRPM: 6_400, computedAt: Date(timeIntervalSince1970: 2_000))
        let updated = try XCTUnwrap(repository.saveDrivingKPI(kpi, for: sessionID, accountIdentifier: "account"))
        XCTAssertEqual(updated.drivingKPI, kpi)
    }

    /// SQLite CHECK制約が `drivingKPIComputedAt IS NULL` での数値列非NULLを拒否し、氷点下温度は許容することを検証します。
    ///
    /// 責務: 集計未確定状態での部分KPI破損書込をDB層で拒否し、`-40°C` 等の氷点下温度は正常保存できることを確認します。
    func testSQLiteCheckConstraintRejectsOrphanMetricValuesAndAllowsSubZeroTemperatures() throws {
        let fixture = try GRDBConnectionSessionRepositoryFixtures()
        let session = try fixture.seedEndedSession(rawCount: 0)
        let metricColumns = [
            "maxRPM",
            "maxSpeedKilometersPerHour",
            "maxOilTemperatureCelsius",
            "maxCoolantTemperatureCelsius"
        ]

        for column in metricColumns {
            XCTAssertThrowsError(
                try fixture.updateSessionRow([Column(column).set(to: 10.0)], id: session.id),
                "CHECK制約が \(column) の単独設定を拒否すべき"
            )
        }

        let subZeroKPI = ConnectionSessionDrivingKPI(
            maxOilTemperatureCelsius: -40.0,
            maxCoolantTemperatureCelsius: -18.5,
            computedAt: Date(timeIntervalSince1970: 3_000)
        )
        let saved = try XCTUnwrap(fixture.repository.saveDrivingKPI(subZeroKPI, for: session.id, accountIdentifier: "account"))
        XCTAssertEqual(saved.drivingKPI, subZeroKPI)
        XCTAssertEqual(try fixture.repository.sessions(for: "account").first?.drivingKPI, subZeroKPI)
    }

    /// `saveDrivingKPI` が終了済み・同一アカウント・未集計のみ原子的に更新し、常時 `metadataPendingPublish = true` にすることを検証します。
    ///
    /// 責務: 正常更新、全指標 `nil` 集計済み保存、および未終了・不存在・他アカウント・既集計での拒否（`nil` 返却）を確認します。
    func testSaveDrivingKPIAtomicityRejectionGuardsAndAlwaysSetsPendingPublish() throws {
        let fixture = try GRDBConnectionSessionRepositoryFixtures()
        let openID = ConnectionSessionID()
        try fixture.repository.save(ConnectionSession(id: openID, accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 50)))

        let endedSession = try fixture.seedEndedSession(rawCount: 1, account: "account")
        let emptyMetricSession = try fixture.seedEndedSession(rawCount: 0, account: "account")
        let firstKPI = ConnectionSessionDrivingKPI(
            maxRPM: 7_100,
            maxSpeedKilometersPerHour: 115,
            maxOilTemperatureCelsius: 121.5,
            maxCoolantTemperatureCelsius: 98.5,
            computedAt: Date(timeIntervalSince1970: 4_000)
        )
        let secondKPI = ConnectionSessionDrivingKPI(maxRPM: 9_999, computedAt: Date(timeIntervalSince1970: 5_000))

        XCTAssertNil(try fixture.repository.saveDrivingKPI(firstKPI, for: openID, accountIdentifier: "account"))
        XCTAssertNil(try fixture.repository.saveDrivingKPI(firstKPI, for: ConnectionSessionID(), accountIdentifier: "account"))
        XCTAssertNil(try fixture.repository.saveDrivingKPI(firstKPI, for: endedSession.id, accountIdentifier: "other-account"))
        XCTAssertEqual(try fixture.repository.sessions(for: "account").count, 3)

        let saved = try XCTUnwrap(fixture.repository.saveDrivingKPI(firstKPI, for: endedSession.id, accountIdentifier: "account"))
        XCTAssertEqual(saved.drivingKPI, firstKPI)
        XCTAssertTrue(try fixture.storedRecord(endedSession.id).metadataPendingPublish)
        XCTAssertTrue(try fixture.repository.pendingMetadataPublishSessionIDs(for: "account").contains(endedSession.id))

        XCTAssertNil(try fixture.repository.saveDrivingKPI(secondKPI, for: endedSession.id, accountIdentifier: "account"))
        XCTAssertEqual(try fixture.repository.sessions(for: "account").first { $0.id == endedSession.id }?.drivingKPI, firstKPI)

        let emptyComputed = ConnectionSessionDrivingKPI(computedAt: Date(timeIntervalSince1970: 4_500))
        let savedEmpty = try XCTUnwrap(fixture.repository.saveDrivingKPI(emptyComputed, for: emptyMetricSession.id, accountIdentifier: "account"))
        XCTAssertEqual(savedEmpty.drivingKPI, emptyComputed)
        XCTAssertFalse(try XCTUnwrap(savedEmpty.drivingKPI?.hasAnyMetric))
    }

    /// `save(_:)` が既存 `drivingKPI` を `nil` で上書き消去せず、4引数 `clearMetadataPendingPublish` CAS がミリ秒精度で動作することを検証します。
    ///
    /// 責務: 既存KPI保護、ミリ秒精度一致でのCAS解除、ミリ秒超過不一致・3引数ブリッジでのCAS維持を確認します。
    func testSavePreservesExistingDrivingKPIAndClearMetadataPendingPublishUsesMillisecondCAS() throws {
        let fixture = try GRDBConnectionSessionRepositoryFixtures()
        let computedAt = Date(timeIntervalSince1970: 10_000.123)
        var session = try fixture.seedEndedSession(rawCount: 1)
        let kpi = ConnectionSessionDrivingKPI(maxRPM: 6_800, computedAt: computedAt)
        _ = try XCTUnwrap(fixture.repository.saveDrivingKPI(kpi, for: session.id, accountIdentifier: "account"))

        session.drivingKPI = nil
        session.observedVIN = "JF1ZD8TEST1234567"
        try fixture.repository.save(session)
        let reloaded = try XCTUnwrap(fixture.repository.sessions(for: "account").first { $0.id == session.id })
        XCTAssertEqual(reloaded.drivingKPI, kpi)
        XCTAssertEqual(reloaded.observedVIN, "JF1ZD8TEST1234567")
        XCTAssertTrue(try fixture.storedRecord(session.id).metadataPendingPublish)

        // 3引数ブリッジは expectedDrivingKPIComputedAt: nil 扱いなので KPI 計算済みのフラグを消さない
        try fixture.repository.clearMetadataPendingPublish(
            sessionID: session.id,
            expectedVehicleUpdatedAt: nil,
            expectedStopReviewDecision: nil
        )
        XCTAssertTrue(try fixture.storedRecord(session.id).metadataPendingPublish)

        // 4引数で時刻がずれる場合は解除しない
        try fixture.repository.clearMetadataPendingPublish(
            sessionID: session.id,
            expectedVehicleUpdatedAt: nil,
            expectedStopReviewDecision: nil,
            expectedDrivingKPIComputedAt: computedAt.addingTimeInterval(1.0)
        )
        XCTAssertTrue(try fixture.storedRecord(session.id).metadataPendingPublish)

        // 転送ミリ秒丸め誤差（0.0004秒）以内の一致で解除する
        try fixture.repository.clearMetadataPendingPublish(
            sessionID: session.id,
            expectedVehicleUpdatedAt: nil,
            expectedStopReviewDecision: nil,
            expectedDrivingKPIComputedAt: computedAt.addingTimeInterval(0.0004)
        )
        XCTAssertFalse(try fixture.storedRecord(session.id).metadataPendingPublish)
    }

    /// `entries(for:matching:after:limit:)` が指定4 PIDのみをカーソル順で絞り込み、境界引数で安全に空配列を返すことを検証します。
    ///
    /// 責務: 対象外PIDの除外、カーソルページング、空集合・`limit <= 0` 時の空返却を確認します。
    func testEntriesMatchingFiltersTargetPIDsAndPaginatesBySequence() throws {
        let fixture = try GRDBConnectionSessionRepositoryFixtures()
        let sessionID = ConnectionSessionID()
        try fixture.repository.save(ConnectionSession(id: sessionID, accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 100)))
        let pids: [(UInt8, [UInt8])] = [
            (0x04, [10]),       // 対象外
            (0x0C, [0x10, 0]),  // 対象 seq 1
            (0x0D, [60]),       // 対象 seq 2
            (0x0F, [50]),       // 対象外
            (0x5C, [130]),      // 対象 seq 3
            (0x05, [120])       // 対象 seq 4
        ]
        for (index, item) in pids.enumerated() {
            let obs = OBDRawResponseObservation(
                observedAt: Date(timeIntervalSince1970: TimeInterval(100 + index)),
                batchElapsedNanoseconds: UInt64(index * 1_000),
                request: OBDPIDRequest(service: 0x01, pid: UInt16(item.0)),
                payload: item.1
            )
            try fixture.rawAppender.append(obs, to: sessionID)
        }

        XCTAssertEqual(
            try fixture.repository.entries(for: sessionID, matching: [], after: nil, limit: 10),
            []
        )
        XCTAssertEqual(
            try fixture.repository.entries(for: sessionID, matching: ConnectionSessionDrivingKPIExtractor.targetRequests, after: nil, limit: 0),
            []
        )

        let page1 = try fixture.repository.entries(
            for: sessionID,
            matching: ConnectionSessionDrivingKPIExtractor.targetRequests,
            after: nil,
            limit: 2
        )
        XCTAssertEqual(page1.map(\.pid), [0x0C, 0x0D])

        let page2 = try fixture.repository.entries(
            for: sessionID,
            matching: ConnectionSessionDrivingKPIExtractor.targetRequests,
            after: page1.last?.sequence,
            limit: 2
        )
        XCTAssertEqual(page2.map(\.pid), [0x5C, 0x05])

        let page3 = try fixture.repository.entries(
            for: sessionID,
            matching: ConnectionSessionDrivingKPIExtractor.targetRequests,
            after: page2.last?.sequence,
            limit: 2
        )
        XCTAssertEqual(page3, [])
    }

    /// `finishSessionAcquisition` が `drivingKPI` 引継ぎ込みで `databaseDictionary` 一致検査を通過し、`Unavailable` が `.unavailable` を投げることを検証します。
    ///
    /// 責務: 終了証跡確定の回帰安全性と、DB利用不能時のKPI関連契約エラー送出を確認します。
    func testFinishSessionAcquisitionRegressionAndUnavailableRepositoryThrowsUnavailable() throws {
        let phase6 = try GRDBConnectionSessionRepositoryPhase6Fixture()
        let sessionID = ConnectionSessionID()
        let open = ConnectionSession(id: sessionID, accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 100))
        try phase6.repository.save(open)
        let ended = try phase6.acquisition.finishSessionAcquisition(open, endedAt: Date(timeIntervalSince1970: 200), reason: .userDisconnected)
        XCTAssertNil(ended.drivingKPI)
        XCTAssertEqual(ended.endedAt, Date(timeIntervalSince1970: 200))

        let unavailable = UnavailableConnectionSessionRepository()
        let kpi = ConnectionSessionDrivingKPI(maxRPM: 5_000, computedAt: Date(timeIntervalSince1970: 300))
        assertThrowsError(ConnectionSessionRepositoryError.unavailable) {
            _ = try unavailable.saveDrivingKPI(kpi, for: sessionID, accountIdentifier: "account")
        }
        assertThrowsError(ConnectionSessionRepositoryError.unavailable) {
            try unavailable.clearMetadataPendingPublish(
                sessionID: sessionID,
                expectedVehicleUpdatedAt: nil,
                expectedStopReviewDecision: nil,
                expectedDrivingKPIComputedAt: kpi.computedAt
            )
        }
        assertThrowsError(ConnectionSessionRepositoryError.unavailable) {
            _ = try unavailable.entries(
                for: sessionID,
                matching: ConnectionSessionDrivingKPIExtractor.targetRequests,
                after: nil,
                limit: 10
            )
        }
    }

    /// `importCloudMetadata` が `drivingKPI` 付き新規セッションを `.removed`・`metadataPendingPublish == false` で挿入することを検証します。
    ///
    /// 責務: V-2 の新規クラウドメタデータ取込時にKPI・氷点下温度が保存され、不要な再公開待ちフラグが立たないことを確認します。
    func testImportCloudMetadataInsertsNewSessionWithDrivingKPIAndZeroPendingPublish() throws {
        let fixture = try GRDBConnectionSessionRepositoryFixtures()
        let kpi = ConnectionSessionDrivingKPI(
            maxRPM: 7_200,
            maxSpeedKilometersPerHour: 118.5,
            maxOilTemperatureCelsius: -15,
            maxCoolantTemperatureCelsius: -40,
            computedAt: Date(timeIntervalSince1970: 6_000)
        )
        var remote = GRDBConnectionSessionRepositoryFixtures.endedSession(account: "account")
        remote.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 12,
            byteCount: 48,
            localState: .available,
            cloudState: .notUploaded,
            manifestDigest: nil,
            macImportReceipt: nil,
            lastAccessedAt: nil
        )
        remote.drivingKPI = kpi

        try fixture.repository.importCloudMetadata(
            ConnectionSessionCloudMetadata(session: remote, manifestDigest: "digest-new")
        )

        let stored = try XCTUnwrap(fixture.repository.sessions(for: "account").first { $0.id == remote.id })
        XCTAssertEqual(stored.drivingKPI, kpi)
        XCTAssertEqual(stored.rawLogSummary.localState, .removed)
        XCTAssertEqual(stored.rawLogSummary.cloudState, .uploaded)
        XCTAssertEqual(stored.rawLogSummary.manifestDigest, "digest-new")
        XCTAssertFalse(try fixture.storedRecord(remote.id).metadataPendingPublish)
    }

    /// `importCloudMetadata` が既存ローカルセッションの `drivingKPI` を非破壊補完し、`metadataPendingPublish` を誤って `true` にしないことを検証します。
    ///
    /// 責務: V-2 の既存セッション統合時にリモート補完で再公開待ちフラグを立てず、既に `true` なら維持することを確認します。
    func testImportCloudMetadataReconcilesDrivingKPIWithoutSettingMetadataPendingPublish() throws {
        let fixture = try GRDBConnectionSessionRepositoryFixtures()
        let older = Date(timeIntervalSince1970: 1_000)
        let newer = Date(timeIntervalSince1970: 2_000)

        // 1. ローカル部分保持 (metadataPendingPublish == false) へリモート補完しても false 維持
        var localPartial = try fixture.seedEndedSession(rawCount: 1, account: "account")
        let localKPI = ConnectionSessionDrivingKPI(maxRPM: 6_400, computedAt: older)
        localPartial.drivingKPI = localKPI
        try fixture.repository.save(localPartial)
        XCTAssertFalse(try fixture.storedRecord(localPartial.id).metadataPendingPublish)

        var remotePartial = localPartial
        remotePartial.drivingKPI = ConnectionSessionDrivingKPI(
            maxRPM: 4_000,
            maxSpeedKilometersPerHour: 110,
            maxOilTemperatureCelsius: 112,
            maxCoolantTemperatureCelsius: 95,
            computedAt: newer
        )
        try fixture.repository.importCloudMetadata(
            ConnectionSessionCloudMetadata(session: remotePartial, manifestDigest: "digest-partial")
        )

        let merged = try XCTUnwrap(fixture.repository.sessions(for: "account").first { $0.id == localPartial.id })
        XCTAssertEqual(
            merged.drivingKPI,
            ConnectionSessionDrivingKPI(
                maxRPM: 6_400,
                maxSpeedKilometersPerHour: 110,
                maxOilTemperatureCelsius: 112,
                maxCoolantTemperatureCelsius: 95,
                computedAt: newer
            )
        )
        XCTAssertFalse(try fixture.storedRecord(localPartial.id).metadataPendingPublish)

        // 2. ローカル側で既に metadataPendingPublish == true の場合は true を維持する
        let pendingSession = try fixture.seedEndedSession(rawCount: 1, account: "account")
        _ = try XCTUnwrap(
            fixture.repository.saveDrivingKPI(
                ConnectionSessionDrivingKPI(maxRPM: 6_800, computedAt: older),
                for: pendingSession.id,
                accountIdentifier: "account"
            )
        )
        XCTAssertTrue(try fixture.storedRecord(pendingSession.id).metadataPendingPublish)

        var remoteUncomputed = pendingSession
        remoteUncomputed.drivingKPI = nil
        try fixture.repository.importCloudMetadata(
            ConnectionSessionCloudMetadata(session: remoteUncomputed, manifestDigest: "digest-pending")
        )
        let preserved = try XCTUnwrap(fixture.repository.sessions(for: "account").first { $0.id == pendingSession.id })
        XCTAssertEqual(preserved.drivingKPI?.maxRPM, 6_800)
        XCTAssertTrue(try fixture.storedRecord(pendingSession.id).metadataPendingPublish)
    }
}
