import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// Phase 6 の `GRDBConnectionSessionRepository` 検証で共有するダイヤモンドFK付きテストデータ生成部品です。
@MainActor
struct GRDBConnectionSessionRepositoryPhase6Fixture {
    /// 共有するインメモリ SQLite Queue です。
    let queue: DatabaseQueue
    /// 検証対象のセッション Repository です。
    let repository: GRDBConnectionSessionRepository
    /// 取得証跡を作成する Repository です。
    let acquisition: GRDBConnectionSessionAcquisitionRepository

    /// 指定クロックを注入した空 DB 上の Repository 組を生成します。
    ///
    /// 責務: 同一 Queue を共有するセッション・取得証跡 Repository を用意します。
    /// - Parameter now: 後付け車両更新日時などに使用する現在時刻生成処理。
    init(now: @escaping @Sendable () -> Date = Date.init) throws {
        queue = try DatabaseQueue()
        repository = try GRDBConnectionSessionRepository(databaseQueue: queue, now: now)
        acquisition = try GRDBConnectionSessionAcquisitionRepository(databaseQueue: queue)
    }

    /// `ordered_pids`・`batches`・`pid_requests`（`responded`/`timedOut`混在）・`raw_logs`・位置サンプルを全保有する終了済みセッションを作成します。
    ///
    /// 責務: ダイヤモンド型外部キー制約を持つ実 DB セッションを正規Repository経路で構築します。
    /// - Parameters:
    ///   - id: 作成するセッションID。
    ///   - account: 所有アカウント識別子。
    ///   - startedAt: 開始日時。
    ///   - vehicle: 設定する車両。
    ///   - vehicleUpdatedAt: 車両更新日時。
    ///   - observedVIN: 観測VIN。
    ///   - metadataPendingPublish: 再公開待ちフラグ。
    /// - Returns: 保存済みの終了済みセッション。
    @discardableResult
    func seedEndedDiamondSession(
        id: ConnectionSessionID = ConnectionSessionID(),
        account: String = "account",
        startedAt: Date = Date(timeIntervalSince1970: 100),
        vehicle: ConnectionSessionVehicle? = nil,
        vehicleUpdatedAt: Date? = nil,
        observedVIN: String? = nil,
        metadataPendingPublish: Bool = false
    ) throws -> ConnectionSession {
        let open = ConnectionSession(
            id: id,
            accountIdentifier: account,
            startedAt: startedAt,
            vehicle: vehicle,
            observedVIN: observedVIN,
            vehicleUpdatedAt: vehicleUpdatedAt
        )
        try repository.save(open)
        try saveDiamondAcquisitionEvidence(for: id, startedAt: startedAt)
        try insertLocationSample(for: id)

        var ended = open
        ended.endedAt = startedAt.addingTimeInterval(20)
        ended.endReason = .userDisconnected
        ended.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 1,
            byteCount: 2,
            localState: .available,
            cloudState: .notUploaded,
            manifestDigest: nil,
            macImportReceipt: nil,
            lastAccessedAt: nil
        )
        try repository.save(ended)
        if metadataPendingPublish {
            try updatePendingPublish(true, sessionID: id)
        }
        return ended
    }

    /// 指定テーブル内の該当セッション行数を返します。
    ///
    /// 責務: セッション削除やローカルRaw削除後に子表の残存件数を直接検証します。
    /// - Parameters:
    ///   - table: 照会するテーブル名。
    ///   - sessionID: 絞り込むセッションID。
    /// - Returns: 該当行数。
    func rowCount(in table: String, sessionID: ConnectionSessionID) throws -> Int {
        try queue.read { database in
            let column = table == ConnectionSessionRecord.databaseTableName ? "id" : "sessionID"
            return try Int.fetchOne(
                database,
                sql: "SELECT COUNT(*) FROM \(table) WHERE \(column) = ?",
                arguments: [sessionID.rawValue.uuidString.lowercased()]
            ) ?? 0
        }
    }

    /// DB に保存された生レコードを取得します。
    ///
    /// 責務: `metadataPendingPublish` や `vehicleUpdatedAt` 等の永続列を直接検証します。
    /// - Parameter sessionID: 取得対象のセッションID。
    /// - Returns: 保存済み `ConnectionSessionRecord`。
    func storedRecord(_ sessionID: ConnectionSessionID) throws -> ConnectionSessionRecord {
        let key = sessionID.rawValue.uuidString.lowercased()
        return try XCTUnwrap(try queue.read { try ConnectionSessionRecord.fetchOne($0, key: key) })
    }

    /// `metadataPendingPublish` 列を直接更新します。
    ///
    /// 責務: 再公開待ち状態の前提条件を DB 上に直接セットします。
    /// - Parameters:
    ///   - pending: 設定する真偽値。
    ///   - sessionID: 対象セッションID。
    func updatePendingPublish(_ pending: Bool, sessionID: ConnectionSessionID) throws {
        try queue.write { database in
            _ = try ConnectionSessionRecord
                .filter(key: sessionID.rawValue.uuidString.lowercased())
                .updateAll(database, Column("metadataPendingPublish").set(to: pending))
        }
    }

    /// SQLite の外部キー整合と integrity_check が問題ないことを検証します。
    ///
    /// 責務: 操作後の DB に孤立レコードや外部キー違反が無いことを確認します。
    func assertDatabaseIntegrity() throws {
        try queue.read { database in
            XCTAssertTrue(try Row.fetchAll(database, sql: "PRAGMA foreign_key_check").isEmpty)
            XCTAssertEqual(try String.fetchOne(database, sql: "PRAGMA integrity_check"), "ok")
        }
    }

    // MARK: - Private Helpers

    /// manifest・ordered_pids・封印済みバッチ・混在 request・Raw ログを正規Repository経由で構築します。
    ///
    /// 責務: `responded`（Raw 0 参照）と `timedOut`（Raw なし）を混在させた完了バッチを保存します。
    /// - Parameters:
    ///   - sessionID: 親セッションID。
    ///   - startedAt: 開始日時。
    private func saveDiamondAcquisitionEvidence(for sessionID: ConnectionSessionID, startedAt: Date) throws {
        let manifest = try makeManifest()
        try acquisition.saveStartOnce(manifest: manifest, startedAt: startedAt.addingTimeInterval(1), for: sessionID)
        let batchIdentity = try AcquisitionBatchIdentity(ordinal: 0)
        let openBatch = try makeOpenBatch(startedAt: startedAt.addingTimeInterval(2))
        try acquisition.beginBatch(openBatch, for: sessionID)
        try acquisition.markRequestDispatchBegun(requestOrdinal: 0, in: batchIdentity, for: sessionID)
        try acquisition.markRequestDispatchBegun(requestOrdinal: 1, in: batchIdentity, for: sessionID)

        let observation = OBDRawResponseObservation(
            observedAt: startedAt.addingTimeInterval(3),
            batchElapsedNanoseconds: 200,
            request: OBDPIDRequest(service: 1, pid: 12),
            payload: [0x1F, 0x40]
        )
        let responded = try acquisition.saveRespondedRequest(
            observation: observation,
            valueOutcome: .decodedValid,
            elapsedNanoseconds: 200,
            reasonCode: nil,
            requestOrdinal: 0,
            in: batchIdentity,
            for: sessionID
        )
        let timedOut = try acquisition.saveNonRespondedRequest(
            outcome: .timedOut,
            elapsedNanoseconds: 300,
            reasonCode: "response_timeout",
            requestOrdinal: 1,
            in: batchIdentity,
            for: sessionID
        )
        let completedBatch = try AcquisitionBatchEvidence(
            identity: batchIdentity,
            generation: 1,
            policyTick: 0,
            isSelectionEvaluationComplete: true,
            startedAt: openBatch.startedAt,
            completionState: .completed,
            completedAt: startedAt.addingTimeInterval(4),
            failure: nil,
            requests: [responded, timedOut]
        )
        try acquisition.finishBatch(completedBatch, for: sessionID)
        try acquisition.appendEnd(at: startedAt.addingTimeInterval(19), reason: .userDisconnected, for: sessionID)
    }

    /// 位置サンプルを1件直接挿入します。
    ///
    /// 責務: 親削除時に位置テーブルも連動削除されることを検証できるようにします。
    /// - Parameter sessionID: 親セッションID。
    private func insertLocationSample(for sessionID: ConnectionSessionID) throws {
        try queue.write { database in
            try database.execute(
                sql: """
                    INSERT INTO connection_session_location_samples (
                        sessionID, sequence, observedAtMicroseconds, monotonicNanoseconds,
                        latitude, longitude, altitudeMeters, horizontalAccuracyMeters,
                        verticalAccuracyMeters, speedMetersPerSecond, courseDegrees
                    ) VALUES (?, 0, 1000000, 5000, 35.6812, 139.7671, 40.0, 5.0, 3.0, 12.5, 90.0)
                    """,
                arguments: [sessionID.rawValue.uuidString.lowercased()]
            )
        }
    }

    /// 2PID の完全 manifest を生成します。
    ///
    /// 責務: `responded` 用と `timedOut` 用の2つの PID 定義を持つ manifest を組み立てます。
    private func makeManifest() throws -> ConnectionSessionAcquisitionManifest {
        let requests = [OBDPIDRequest(service: 1, pid: 12), OBDPIDRequest(service: 1, pid: 13)]
        let definitions = try requests.map { request in
            try AcquisitionPIDDefinitionSnapshot(
                request: request,
                capabilitySupport: .supported,
                isCollectionEnabled: true,
                definitionRevision: 1,
                requiredByteCount: request.pid == 12 ? 2 : 1,
                definitionIdentity: AcquisitionPIDDefinitionIdentity(canonicalizationVersion: 1, expression: "A"),
                unit: "unit",
                validityRange: .notDeclared
            )
        }
        return try ConnectionSessionAcquisitionManifest(
            manifestVersion: 1,
            applicationVersion: AcquisitionApplicationVersion(marketingVersion: "1", buildVersion: "1"),
            schemaContractVersion: 1,
            pollingPolicyVersion: 1,
            orderedRequestedPIDs: OrderedAcquisitionPIDSet(requests: requests),
            pidDefinitions: definitions,
            acquisitionPlatform: .iPhone,
            modelInputManifestVersion: 1
        )
    }

    /// 2リクエスト（`selectedOnly`）を持つ未確定バッチを生成します。
    ///
    /// 責務: `responded` と `timedOut` を格納する前の open バッチを組み立てます。
    private func makeOpenBatch(startedAt: Date) throws -> AcquisitionBatchEvidence {
        let requests = try [0, 1].map { index in
            try PIDRequestEvidence(
                requestOrdinal: index,
                manifestPIDOrdinal: index,
                dispatchState: .selectedOnly,
                transportOutcome: nil,
                valueOutcome: .notEvaluated,
                rawSequence: nil,
                elapsedNanoseconds: nil,
                reasonCode: nil
            )
        }
        return try AcquisitionBatchEvidence(
            identity: AcquisitionBatchIdentity(ordinal: 0),
            generation: 1,
            policyTick: 0,
            isSelectionEvaluationComplete: true,
            startedAt: startedAt,
            completionState: nil,
            completedAt: nil,
            failure: nil,
            requests: requests
        )
    }
}
