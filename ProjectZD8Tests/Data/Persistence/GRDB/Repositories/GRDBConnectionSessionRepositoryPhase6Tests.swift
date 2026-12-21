import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// Phase 6 の `GRDBConnectionSessionRepository`（ダイヤモンドFK削除、Raw整理、車両同期・競合解決、CAS、Unavailable）を検証します。
@MainActor
final class GRDBConnectionSessionRepositoryPhase6Tests: XCTestCase {
    /// 車両A（辞書順小）の固定インスタンスです。
    private static let vehicleA = ConnectionSessionVehicle(
        id: VehicleID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!),
        name: "BRZ",
        displayIdentifier: "ZD8-A"
    )
    /// 車両B（辞書順大）の固定インスタンスです。
    private static let vehicleB = ConnectionSessionVehicle(
        id: VehicleID(rawValue: UUID(uuidString: "ffffffff-0000-0000-0000-000000000002")!),
        name: "GR86",
        displayIdentifier: "ZN8-B"
    )

    /// 検証対象となる全関連テーブル名です。
    private static let sessionChildTables = [
        "connection_session_raw_logs",
        "connection_session_acquisition_manifests",
        "connection_session_acquisition_pid_definitions",
        "connection_session_acquisition_ordered_pids",
        "connection_session_acquisition_raw_boundaries",
        "connection_session_acquisition_batches",
        "connection_session_acquisition_pid_requests",
        "connection_session_location_samples"
    ]

    // MARK: - Diamond FK Deletion

    /// `ordered_pids`・`batches`・混在 `pid_requests`・`raw_logs` を持つセッションへの `deleteSession` が FK 違反なく全表を削除します。
    ///
    /// 責務: ダイヤモンド型外部キー構成を持つ親セッションの単一削除が正常完了し、他セッションを傷つけないことを実測検証します。
    func testDeleteSessionSucceedsWithDiamondForeignKeysAndPreservesOtherSession() throws {
        let fixture = try GRDBConnectionSessionRepositoryPhase6Fixture()
        let targetID = ConnectionSessionID()
        let survivorID = ConnectionSessionID()
        try fixture.seedEndedDiamondSession(id: targetID, account: "account")
        try fixture.seedEndedDiamondSession(id: survivorID, account: "account")

        try fixture.repository.deleteSession(targetID, for: "account")

        XCTAssertEqual(try fixture.rowCount(in: "connection_sessions", sessionID: targetID), 0)
        for table in Self.sessionChildTables {
            XCTAssertEqual(try fixture.rowCount(in: table, sessionID: targetID), 0, "table: \(table)")
            XCTAssertGreaterThan(try fixture.rowCount(in: table, sessionID: survivorID), 0, "survivor: \(table)")
        }
        try fixture.assertDatabaseIntegrity()
    }

    /// ダイヤモンドFK構成セッションを含むアカウント単位削除 `deleteSessions(for:)` が FK 違反なく完了します。
    ///
    /// 責務: アカウント削除時の複数セッション一括削除でダイヤモンドFKが解消され、他アカウントが残ることを確認します。
    func testDeleteSessionsForAccountSucceedsWithDiamondForeignKeys() throws {
        let fixture = try GRDBConnectionSessionRepositoryPhase6Fixture()
        let firstID = ConnectionSessionID()
        let secondID = ConnectionSessionID()
        let otherAccountID = ConnectionSessionID()
        try fixture.seedEndedDiamondSession(id: firstID, account: "account-a")
        try fixture.seedEndedDiamondSession(id: secondID, account: "account-a")
        try fixture.seedEndedDiamondSession(id: otherAccountID, account: "account-b")

        try fixture.repository.deleteSessions(for: "account-a")

        XCTAssertEqual(try fixture.rowCount(in: "connection_sessions", sessionID: firstID), 0)
        XCTAssertEqual(try fixture.rowCount(in: "connection_sessions", sessionID: secondID), 0)
        for table in Self.sessionChildTables {
            XCTAssertEqual(try fixture.rowCount(in: table, sessionID: firstID), 0)
            XCTAssertEqual(try fixture.rowCount(in: table, sessionID: secondID), 0)
            XCTAssertGreaterThan(try fixture.rowCount(in: table, sessionID: otherAccountID), 0)
        }
        try fixture.assertDatabaseIntegrity()
    }

    // MARK: - removeLocalEntries & Eviction

    /// `removeLocalEntries(for:)` が FK 違反なく `batches`/`pid_requests`/`raw_logs` を整理し、manifest と受領証を維持します。
    ///
    /// 責務: `responded`/`timedOut` 混在バッチの歯抜け防止とセッション概要の `.removed` 遷移を確認します。
    func testRemoveLocalEntriesWithBatchesPreservesManifestAndMacReceipt() throws {
        let fixture = try GRDBConnectionSessionRepositoryPhase6Fixture()
        let session = try fixture.seedEndedDiamondSession()
        try fixture.repository.markCloudUploaded(sessionID: session.id, manifestDigest: "digest-1")
        let receipt = ConnectionSessionMacImportReceipt(
            deviceID: "mac-1",
            deviceName: "MacBook Pro",
            importedAt: Date(timeIntervalSince1970: 500),
            manifestDigest: "digest-1"
        )
        try fixture.repository.markMacImported(receipt, sessionID: session.id)

        try fixture.repository.removeLocalEntries(for: session.id)

        XCTAssertEqual(try fixture.rowCount(in: "connection_session_raw_logs", sessionID: session.id), 0)
        XCTAssertEqual(try fixture.rowCount(in: "connection_session_acquisition_batches", sessionID: session.id), 0)
        XCTAssertEqual(try fixture.rowCount(in: "connection_session_acquisition_pid_requests", sessionID: session.id), 0)
        XCTAssertEqual(try fixture.rowCount(in: "connection_session_acquisition_manifests", sessionID: session.id), 1)
        XCTAssertEqual(try fixture.rowCount(in: "connection_session_acquisition_ordered_pids", sessionID: session.id), 2)
        let loaded = try XCTUnwrap(fixture.repository.sessions(for: "account").first)
        XCTAssertEqual(loaded.rawLogSummary.localState, .removed)
        XCTAssertEqual(loaded.rawLogSummary.cloudState, .uploaded)
        XCTAssertEqual(loaded.rawLogSummary.macImportReceipt, receipt)
        try fixture.assertDatabaseIntegrity()
    }

    /// 3日自動退避ユースケースがダイヤモンドFK保有セッションのバッチ・Rawを FK 違反なく退避します。
    ///
    /// 責務: `EvictStaleConnectionSessionRawLogsUseCase` 連携で3日経過済みセッションのみ退避し概要を保つことを確認します。
    func testEvictStaleRawLogsRemovesBatchesWithoutFKErrorAndPreservesSummary() throws {
        let fixture = try GRDBConnectionSessionRepositoryPhase6Fixture()
        let base = Date(timeIntervalSince1970: 1_000)
        let session = try fixture.seedEndedDiamondSession(startedAt: base)
        try fixture.repository.markCloudUploaded(sessionID: session.id, manifestDigest: "digest-evict")
        try fixture.repository.markRawLogAccessed(at: base.addingTimeInterval(30), sessionID: session.id)
        let useCase = EvictStaleConnectionSessionRawLogsUseCase(
            sessionRepository: fixture.repository,
            rawLogRepository: fixture.repository,
            now: { base.addingTimeInterval(30 + 3 * 24 * 60 * 60 + 1) }
        )

        try useCase.execute(accountIdentifier: "account")

        XCTAssertEqual(try fixture.rowCount(in: "connection_session_raw_logs", sessionID: session.id), 0)
        XCTAssertEqual(try fixture.rowCount(in: "connection_session_acquisition_batches", sessionID: session.id), 0)
        XCTAssertEqual(try fixture.rowCount(in: "connection_session_acquisition_pid_requests", sessionID: session.id), 0)
        XCTAssertEqual(try fixture.rowCount(in: "connection_session_acquisition_manifests", sessionID: session.id), 1)
        let loaded = try XCTUnwrap(fixture.repository.sessions(for: "account").first)
        XCTAssertEqual(loaded.rawLogSummary.localState, .removed)
        try fixture.assertDatabaseIntegrity()
    }

    // MARK: - restoreVerifiedTransfer

    /// `localState == .available` で一致 Raw が渡された場合は削除をスキップし取得証跡と車両同期状態を保護します。
    ///
    /// 責務: 1ms 以内の日時丸め誤差を含む一致時に `batches`/`pid_requests` と既存車両同期列が失われないことを確認します。
    func testRestoreVerifiedTransferOnAvailableMatchSkipsDeletionAndProtectsBatches() throws {
        let fixture = try GRDBConnectionSessionRepositoryPhase6Fixture()
        let startedAt = Date(timeIntervalSince1970: 100)
        let updatedAt = Date(timeIntervalSince1970: 9_000)
        let session = try fixture.seedEndedDiamondSession(
            startedAt: startedAt,
            vehicle: Self.vehicleA,
            vehicleUpdatedAt: updatedAt,
            metadataPendingPublish: true
        )
        let matchingEntry = ConnectionSessionRawLogEntry(
            sequence: 0,
            observedAt: startedAt.addingTimeInterval(3.000_4),
            batchElapsedNanoseconds: 200,
            service: 1,
            pid: 12,
            payload: [0x1F, 0x40]
        )
        var stalePackageSession = session
        stalePackageSession.vehicle = nil
        stalePackageSession.vehicleUpdatedAt = nil
        let transfer = VerifiedConnectionSessionTransfer(
            package: ConnectionSessionTransferPackage(session: stalePackageSession, entries: [matchingEntry]),
            manifestDigest: "digest-match"
        )

        try fixture.repository.restoreVerifiedTransfer(transfer)

        XCTAssertEqual(try fixture.acquisition.batches(for: session.id).count, 1)
        XCTAssertEqual(try fixture.rowCount(in: "connection_session_acquisition_pid_requests", sessionID: session.id), 2)
        let record = try fixture.storedRecord(session.id)
        XCTAssertEqual(record.vehicleID, Self.vehicleA.id.rawValue.uuidString.lowercased())
        XCTAssertEqual(record.vehicleUpdatedAt, updatedAt)
        XCTAssertTrue(record.metadataPendingPublish)
    }

    /// `localState == .available` で不一致 Raw が渡された場合は `batches` 事前削除により歯抜けを防ぎ、車両同期状態を維持します。
    ///
    /// 責務: Raw 置換時に `ON DELETE CASCADE` で `pid_requests` 歯抜け（`invalidRequestOrdinal`）を残さず既存車両を保つことを確認します。
    func testRestoreVerifiedTransferOnMismatchClearsBatchesAndPreservesVehicleSync() throws {
        let fixture = try GRDBConnectionSessionRepositoryPhase6Fixture()
        let updatedAt = Date(timeIntervalSince1970: 9_500)
        let session = try fixture.seedEndedDiamondSession(
            vehicle: Self.vehicleA,
            vehicleUpdatedAt: updatedAt,
            metadataPendingPublish: true
        )
        let replacedEntry = ConnectionSessionRawLogEntry(
            sequence: 0,
            observedAt: Date(timeIntervalSince1970: 105),
            batchElapsedNanoseconds: 500,
            service: 1,
            pid: 12,
            payload: [0xAA, 0xBB]
        )
        var stalePackageSession = session
        stalePackageSession.vehicle = Self.vehicleB
        stalePackageSession.vehicleUpdatedAt = Date(timeIntervalSince1970: 10)
        let transfer = VerifiedConnectionSessionTransfer(
            package: ConnectionSessionTransferPackage(session: stalePackageSession, entries: [replacedEntry]),
            manifestDigest: "digest-replaced"
        )

        try fixture.repository.restoreVerifiedTransfer(transfer)

        XCTAssertEqual(try fixture.acquisition.batches(for: session.id), [])
        XCTAssertEqual(try fixture.rowCount(in: "connection_session_acquisition_pid_requests", sessionID: session.id), 0)
        XCTAssertEqual(try fixture.repository.entries(for: session.id).map(\.payload), [[0xAA, 0xBB]])
        let record = try fixture.storedRecord(session.id)
        XCTAssertEqual(record.vehicleID, Self.vehicleA.id.rawValue.uuidString.lowercased())
        XCTAssertEqual(record.vehicleUpdatedAt, updatedAt)
        XCTAssertTrue(record.metadataPendingPublish)
        try fixture.assertDatabaseIntegrity()
    }

    // MARK: - metadataPendingPublish & CAS & assignVehicle

    /// `save(_:)` と `importCloudMetadata(_:)` が既存の `metadataPendingPublish == true` を `false` で上書きしません。
    ///
    /// 責務: 新規保存は `false`、既存の全列保存・メタデータ取込では既存フラグが保持されることを確認します。
    func testSaveAndImportCloudMetadataDoNotOverwriteMetadataPendingPublish() throws {
        let fixture = try GRDBConnectionSessionRepositoryPhase6Fixture()
        let updatedAt = Date(timeIntervalSince1970: 2_000)
        var session = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            vehicle: Self.vehicleA,
            vehicleUpdatedAt: updatedAt
        )
        session.endedAt = Date(timeIntervalSince1970: 120)
        session.endReason = .userDisconnected
        try fixture.repository.save(session)
        XCTAssertFalse(try fixture.storedRecord(session.id).metadataPendingPublish)

        try fixture.updatePendingPublish(true, sessionID: session.id)
        session.startingOdometerKilometers = 123
        try fixture.repository.save(session)
        XCTAssertTrue(try fixture.storedRecord(session.id).metadataPendingPublish)

        try fixture.repository.importCloudMetadata(
            ConnectionSessionCloudMetadata(session: session, manifestDigest: "digest-keep")
        )
        XCTAssertTrue(try fixture.storedRecord(session.id).metadataPendingPublish)
    }

    /// `clearMetadataPendingPublish` が CAS 条件（一致時のみ解除・不一致時は維持）で動作します。
    ///
    /// 責務: 日時不一致・`nil` 不一致では解除されず、1ms 以内一致および両者 `nil` 一致時のみ `false` になることを確認します。
    func testClearMetadataPendingPublishCompareAndSwap() throws {
        let fixture = try GRDBConnectionSessionRepositoryPhase6Fixture()
        let updatedAt = Date(timeIntervalSince1970: 5_000)
        let session = try fixture.seedEndedDiamondSession(
            vehicle: Self.vehicleA,
            vehicleUpdatedAt: updatedAt,
            metadataPendingPublish: true
        )

        try fixture.repository.clearMetadataPendingPublish(sessionID: session.id, expectedVehicleUpdatedAt: nil)
        XCTAssertTrue(try fixture.storedRecord(session.id).metadataPendingPublish)

        try fixture.repository.clearMetadataPendingPublish(
            sessionID: session.id,
            expectedVehicleUpdatedAt: updatedAt.addingTimeInterval(0.002)
        )
        XCTAssertTrue(try fixture.storedRecord(session.id).metadataPendingPublish)

        try fixture.repository.clearMetadataPendingPublish(
            sessionID: session.id,
            expectedVehicleUpdatedAt: updatedAt.addingTimeInterval(0.000_5)
        )
        XCTAssertFalse(try fixture.storedRecord(session.id).metadataPendingPublish)

        let nilDateSession = try fixture.seedEndedDiamondSession(metadataPendingPublish: true)
        try fixture.repository.clearMetadataPendingPublish(sessionID: nilDateSession.id, expectedVehicleUpdatedAt: nil)
        XCTAssertFalse(try fixture.storedRecord(nilDateSession.id).metadataPendingPublish)
    }

    /// VIN 一致紐付け・車両不明手動紐付けの双方で `vehicleUpdatedAt` と `metadataPendingPublish == true` が設定されます。
    ///
    /// 責務: 注入クロック時刻の記録と `pendingMetadataPublishSessionIDs(for:)` への反映を確認します。
    func testAssignVehicleWithObservedVINAndUnknownSessionsSetsSyncColumns() throws {
        let fixedNow = Date(timeIntervalSince1970: 7_777)
        let fixture = try GRDBConnectionSessionRepositoryPhase6Fixture(now: { fixedNow })
        let vinSession = try fixture.seedEndedDiamondSession(observedVIN: "JF1ZD8ABC12345678")
        let unknownSession = try fixture.seedEndedDiamondSession(observedVIN: nil)
        let untouchedSession = try fixture.seedEndedDiamondSession(observedVIN: nil)

        let vinCount = try fixture.repository.assignVehicle(
            Self.vehicleA,
            toUnassignedSessionsWithObservedVIN: "jf1zd8abc12345678",
            for: "account"
        )
        let unknownCount = try fixture.repository.assignVehicle(
            Self.vehicleB,
            toVehicleUnknownSessions: [unknownSession.id],
            for: "account"
        )

        XCTAssertEqual(vinCount, 1)
        XCTAssertEqual(unknownCount, 1)
        let vinRecord = try fixture.storedRecord(vinSession.id)
        XCTAssertEqual(vinRecord.vehicleUpdatedAt, fixedNow)
        XCTAssertTrue(vinRecord.metadataPendingPublish)
        let unknownRecord = try fixture.storedRecord(unknownSession.id)
        XCTAssertEqual(unknownRecord.vehicleUpdatedAt, fixedNow)
        XCTAssertTrue(unknownRecord.metadataPendingPublish)
        XCTAssertFalse(try fixture.storedRecord(untouchedSession.id).metadataPendingPublish)
        XCTAssertEqual(
            try fixture.repository.pendingMetadataPublishSessionIDs(for: "account"),
            [vinSession.id, unknownSession.id]
        )
    }

    // MARK: - reconcileVehicle

    /// `reconcileVehicle` が片側未設定・両側未設定・同一車両の各パターンを仕様通り統合します。
    ///
    /// 責務: 車両未設定が既設定を上書きせず、同一車両時は新しい更新日時を保持することを確認します。
    func testReconcileVehicleHandlesUnsetAndMatchingVehicles() {
        let t1 = Date(timeIntervalSince1970: 100)
        let t2 = Date(timeIntervalSince1970: 200)

        let someNone = GRDBConnectionSessionMetadataReconciler.reconcileVehicle(
            existing: makeSession(vehicle: Self.vehicleA, vehicleUpdatedAt: t1),
            transferred: makeSession(vehicle: nil, vehicleUpdatedAt: nil)
        )
        XCTAssertEqual(someNone.vehicle, Self.vehicleA)
        XCTAssertEqual(someNone.vehicleUpdatedAt, t1)

        let noneSome = GRDBConnectionSessionMetadataReconciler.reconcileVehicle(
            existing: makeSession(vehicle: nil, vehicleUpdatedAt: nil),
            transferred: makeSession(vehicle: Self.vehicleB, vehicleUpdatedAt: t2)
        )
        XCTAssertEqual(noneSome.vehicle, Self.vehicleB)
        XCTAssertEqual(noneSome.vehicleUpdatedAt, t2)

        let noneNone = GRDBConnectionSessionMetadataReconciler.reconcileVehicle(
            existing: makeSession(vehicle: nil, vehicleUpdatedAt: nil),
            transferred: makeSession(vehicle: nil, vehicleUpdatedAt: t1)
        )
        XCTAssertNil(noneNone.vehicle)
        XCTAssertEqual(noneNone.vehicleUpdatedAt, t1)

        let sameVehicle = GRDBConnectionSessionMetadataReconciler.reconcileVehicle(
            existing: makeSession(vehicle: Self.vehicleA, vehicleUpdatedAt: t1),
            transferred: makeSession(vehicle: Self.vehicleA, vehicleUpdatedAt: t2)
        )
        XCTAssertEqual(sameVehicle.vehicle, Self.vehicleA)
        XCTAssertEqual(sameVehicle.vehicleUpdatedAt, t2)
    }

    /// 異なる非 `nil` 車両同士の競合を日時有無・LWW・1ms 精度内/両者 `nil` UUID 降順タイブレークで解決します。
    ///
    /// 責務: `reconcileVehicle` のすべての競合分岐が決定的に勝者を選択することを確認します。
    func testReconcileVehicleResolvesConflictingVehiclesDeterministically() {
        let older = Date(timeIntervalSince1970: 1_000)
        let newer = Date(timeIntervalSince1970: 1_000.002)

        let dateWinsNil = GRDBConnectionSessionMetadataReconciler.reconcileVehicle(
            existing: makeSession(vehicle: Self.vehicleA, vehicleUpdatedAt: older),
            transferred: makeSession(vehicle: Self.vehicleB, vehicleUpdatedAt: nil)
        )
        XCTAssertEqual(dateWinsNil.vehicle, Self.vehicleA)
        XCTAssertEqual(dateWinsNil.vehicleUpdatedAt, older)

        let nilLosesToDate = GRDBConnectionSessionMetadataReconciler.reconcileVehicle(
            existing: makeSession(vehicle: Self.vehicleB, vehicleUpdatedAt: nil),
            transferred: makeSession(vehicle: Self.vehicleA, vehicleUpdatedAt: older)
        )
        XCTAssertEqual(nilLosesToDate.vehicle, Self.vehicleA)
        XCTAssertEqual(nilLosesToDate.vehicleUpdatedAt, older)

        let lwwRemoteWins = GRDBConnectionSessionMetadataReconciler.reconcileVehicle(
            existing: makeSession(vehicle: Self.vehicleB, vehicleUpdatedAt: older),
            transferred: makeSession(vehicle: Self.vehicleA, vehicleUpdatedAt: newer)
        )
        XCTAssertEqual(lwwRemoteWins.vehicle, Self.vehicleA)
        XCTAssertEqual(lwwRemoteWins.vehicleUpdatedAt, newer)

        let within1msTie = GRDBConnectionSessionMetadataReconciler.reconcileVehicle(
            existing: makeSession(vehicle: Self.vehicleA, vehicleUpdatedAt: older),
            transferred: makeSession(vehicle: Self.vehicleB, vehicleUpdatedAt: older.addingTimeInterval(0.000_5))
        )
        XCTAssertEqual(within1msTie.vehicle, Self.vehicleB)

        let bothNilTie = GRDBConnectionSessionMetadataReconciler.reconcileVehicle(
            existing: makeSession(vehicle: Self.vehicleA, vehicleUpdatedAt: nil),
            transferred: makeSession(vehicle: Self.vehicleB, vehicleUpdatedAt: nil)
        )
        XCTAssertEqual(bothNilTie.vehicle, Self.vehicleB)
        XCTAssertNil(bothNilTie.vehicleUpdatedAt)
    }

    /// `importCloudMetadata(_:)` が異なる車両でも `integrityConflict` を起こさず LWW で勝者車両へ統合します。
    ///
    /// 責務: 実 DB 上で後付け車両・リモートの異なる車両・片側 `nil` が矛盾エラーなく統合されることを確認します。
    func testImportCloudMetadataAppliesReconcileVehicleWithoutIntegrityConflict() throws {
        let fixture = try GRDBConnectionSessionRepositoryPhase6Fixture()
        let older = Date(timeIntervalSince1970: 1_000)
        let newer = Date(timeIntervalSince1970: 2_000)
        let session = try fixture.seedEndedDiamondSession(
            vehicle: Self.vehicleA,
            vehicleUpdatedAt: older,
            metadataPendingPublish: true
        )
        var remote = session
        remote.vehicle = Self.vehicleB
        remote.vehicleUpdatedAt = newer

        try fixture.repository.importCloudMetadata(
            ConnectionSessionCloudMetadata(session: remote, manifestDigest: "digest-lww")
        )

        let loaded = try XCTUnwrap(fixture.repository.sessions(for: "account").first)
        XCTAssertEqual(loaded.vehicle, Self.vehicleB)
        XCTAssertEqual(loaded.vehicleUpdatedAt, newer)
        XCTAssertTrue(try fixture.storedRecord(session.id).metadataPendingPublish)
    }

    // MARK: - Error & Unavailable Paths

    /// 不正な UUID 文字列行がある場合、`pendingMetadataPublishSessionIDs` が `integrityConflict` を投げます。
    ///
    /// 責務: DB 上の破損したセッションIDを無視せず型付き整合性エラーとして検出することを確認します。
    func testPendingMetadataPublishSessionIDsThrowsIntegrityConflictOnInvalidUUID() throws {
        let fixture = try GRDBConnectionSessionRepositoryPhase6Fixture()
        try fixture.queue.write { database in
            try database.execute(sql: "PRAGMA ignore_check_constraints = ON")
            try database.execute(
                sql: """
                    INSERT INTO connection_sessions (id, accountIdentifier, startedAt, metadataPendingPublish)
                    VALUES ('not-a-uuid', 'account', ?, 1)
                    """,
                arguments: [Date(timeIntervalSince1970: 100)]
            )
            try database.execute(sql: "PRAGMA ignore_check_constraints = OFF")
        }

        assertThrowsError(ConnectionSessionRepositoryError.integrityConflict) {
            _ = try fixture.repository.pendingMetadataPublishSessionIDs(for: "account")
        }
    }

    /// `UnavailableConnectionSessionRepository` の車両同期関連メソッドが `unavailable` エラーを返します。
    ///
    /// 責務: `pendingMetadataPublishSessionIDs` と `clearMetadataPendingPublish` が利用不能を空成功に潰さないことを確認します。
    func testUnavailableRepositoryPendingPublishMethodsThrowUnavailable() {
        let repository = UnavailableConnectionSessionRepository()

        assertThrowsError(ConnectionSessionRepositoryError.unavailable) {
            _ = try repository.pendingMetadataPublishSessionIDs(for: "account")
        }
        assertThrowsError(ConnectionSessionRepositoryError.unavailable) {
            try repository.clearMetadataPendingPublish(
                sessionID: ConnectionSessionID(),
                expectedVehicleUpdatedAt: Date(timeIntervalSince1970: 100)
            )
        }
    }

    // MARK: - Helper

    /// `reconcileVehicle` 検証用のセッションを生成します。
    ///
    /// 責務: 車両と更新日時だけを差し替えた終了済みセッションを返します。
    private func makeSession(
        vehicle: ConnectionSessionVehicle?,
        vehicleUpdatedAt: Date?
    ) -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            vehicle: vehicle,
            vehicleUpdatedAt: vehicleUpdatedAt
        )
        session.endedAt = Date(timeIntervalSince1970: 120)
        session.endReason = .userDisconnected
        return session
    }
}
