import Foundation; import ZD8Domain
import GRDB
import XCTest
@testable import ProjectZD8

/// GRDB接続セッション保存先の往復変換とアカウント分離を検証します。
@MainActor
final class GRDBConnectionSessionRepositoryTests: XCTestCase {
    /// 製品DBでPID定義と接続履歴を同じ初期Migrationから利用できます。
    ///
    /// 責務: 異なるRepositoryが同じ製品版初期スキーマを再適用せず共有できることを確認します。
    func testSharedProductDatabaseAcceptsAllRepositories() throws {
        let queue = try DatabaseQueue()

        _ = try GRDBConnectionSessionRepository(databaseQueue: queue)
        _ = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
    }

    /// 取得証拠Repositoryを一切作らない新規DBでも接続セッションを保存して復元できます。
    ///
    /// 責務: セッションRepository単独の初期化が製品版スキーマ適用まで担うことを確認します。
    func testInitAppliesMigrationWithoutAcquisitionRepository() throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let session = ConnectionSession(accountIdentifier: "solo-account", startedAt: Date(timeIntervalSince1970: 300))

        try repository.save(session)
        let loaded = try repository.sessions(for: "solo-account")

        XCTAssertEqual(loaded.map(\.id), [session.id])
        XCTAssertEqual(loaded.first, session)
        XCTAssertTrue(try queue.read { try $0.tableExists("connection_session_acquisition_manifests") })
    }

    /// セッションRepositoryを先に作った共有Queueで取得証拠Repositoryも動作します。
    ///
    /// 責務: 生成順(セッション→取得証拠)に依らず同じDBを共有できることを確認します。
    func testSessionRepositoryThenAcquisitionRepositoryShareDatabase() throws {
        let queue = try DatabaseQueue()
        let sessionRepository = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let acquisitionRepository = try GRDBConnectionSessionAcquisitionRepository(databaseQueue: queue)

        try assertAcquisitionStartSavedForSavedSession(sessionRepository, acquisitionRepository)
    }

    /// 取得証拠Repositoryを先に作った共有Queueでセッション保存と証拠保存が動作します。
    ///
    /// 責務: 生成順(取得証拠→セッション)でも二重Migrationが問題なく共存することを確認します。
    func testAcquisitionRepositoryThenSessionRepositoryShareDatabase() throws {
        let queue = try DatabaseQueue()
        let acquisitionRepository = try GRDBConnectionSessionAcquisitionRepository(databaseQueue: queue)
        let sessionRepository = try GRDBConnectionSessionRepository(databaseQueue: queue)

        try assertAcquisitionStartSavedForSavedSession(sessionRepository, acquisitionRepository)
    }

    /// セッション保存後に取得開始証拠を保存し、両方が読めることを検証します。
    ///
    /// 責務: 共有DB上のセッションと取得証拠の親子関係が成立することを確認します。
    /// - Parameters:
    ///   - sessionRepository: セッションを保存するRepository。
    ///   - acquisitionRepository: 取得開始証拠を保存するRepository。
    /// - Throws: 保存または読込の失敗。
    private func assertAcquisitionStartSavedForSavedSession(
        _ sessionRepository: GRDBConnectionSessionRepository,
        _ acquisitionRepository: GRDBConnectionSessionAcquisitionRepository
    ) throws {
        let session = ConnectionSession(accountIdentifier: "shared-account", startedAt: Date(timeIntervalSince1970: 90))
        try sessionRepository.save(session)
        let request = OBDPIDRequest(service: 1, pid: 12)
        let definition = try AcquisitionPIDDefinitionSnapshot(
            request: request,
            capabilitySupport: .supported,
            isCollectionEnabled: true,
            definitionRevision: 7,
            requiredByteCount: 2,
            definitionIdentity: AcquisitionPIDDefinitionIdentity(canonicalizationVersion: 51, expression: "(A * 256 + B) / 4"),
            unit: "rpm",
            validityRange: .notDeclared
        )
        let manifest = try ConnectionSessionAcquisitionManifest(
            manifestVersion: 11,
            applicationVersion: AcquisitionApplicationVersion(marketingVersion: "fixture-marketing", buildVersion: "fixture-build"),
            schemaContractVersion: 31,
            pollingPolicyVersion: 21,
            orderedRequestedPIDs: OrderedAcquisitionPIDSet(requests: [request]),
            pidDefinitions: [definition],
            acquisitionPlatform: .iPad,
            modelInputManifestVersion: 41
        )

        try acquisitionRepository.saveStartOnce(
            manifest: manifest,
            startedAt: Date(timeIntervalSince1970: 100),
            for: session.id
        )

        XCTAssertEqual(try sessionRepository.sessions(for: "shared-account").map(\.id), [session.id])
        let stored = try acquisitionRepository.manifest(for: session.id)
        XCTAssertEqual(stored.manifestVersion, 11)
        XCTAssertEqual(stored.orderedRequestedPIDs?.requests, [request])
        XCTAssertEqual(stored.pidDefinitions.map(\.request), [request])
        XCTAssertEqual(try acquisitionRepository.boundaryEvidence(for: session.id).count, 1)
    }

    /// 車両と終了原因を含むセッションを安定IDのまま保存して復元します。
    ///
    /// 責務: 1件の完了済み接続セッションがGRDB境界を欠落なく往復することを確認します。
    func testSaveAndLoadRoundTripPreservesVehicleAndEndReason() throws {
        let repository = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let vehicle = VehicleProfile(vin: "TESTVIN", name: "ZD8")
        var session = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            vehicle: ConnectionSessionVehicle(profile: vehicle),
            acquisitionDevice: ConnectionSessionAcquisitionDevice(platform: .macOS, name: "MacBook Pro")
        )
        session.endedAt = Date(timeIntervalSince1970: 200)
        session.endReason = .userDisconnected
        session.startingOdometerKilometers = 98_765.4
        session.endingOdometerKilometers = 98_767.9
        session.distanceSourceModelCode = "ZD8"

        try repository.save(session)
        let loaded = try XCTUnwrap(repository.sessions(for: "account").first)

        XCTAssertEqual(loaded, session)
        XCTAssertEqual(loaded.status, .completed)
        XCTAssertEqual(loaded.acquisitionDevice, session.acquisitionDevice)
        XCTAssertEqual(loaded.distanceSourceModelCode, "ZD8")
        XCTAssertEqual(try XCTUnwrap(loaded.recordedDistanceKilometers), 2.5, accuracy: 0.000_1)
        XCTAssertTrue(try repository.sessions(for: "different-account").isEmpty)
    }

    /// ユーザー確認済み停止を元終了理由と独立して永続化します。
    ///
    /// 責務: 1件の確認済み接続喪失セッションが終了理由と確認結果を欠落なく往復することを確認します。
    func testSaveAndLoadPreservesUserInitiatedStopReview() throws {
        let repository = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        var session = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 100))
        session.endedAt = Date(timeIntervalSince1970: 200)
        session.endReason = .connectionLost
        session.stopReviewDecision = .userInitiated

        try repository.save(session)
        let loaded = try XCTUnwrap(repository.sessions(for: "account").first)

        XCTAssertEqual(loaded.endReason, .connectionLost)
        XCTAssertEqual(loaded.stopReviewDecision, .userInitiated)
        XCTAssertEqual(loaded.status, .completed)
    }

    /// Rawログ追記後にライフサイクル保存しても集計と車両関連付けを保持します。
    ///
    /// 責務: 取得中のRaw応答と終了更新が同じセッションの永続状態として共存することを確認します。
    func testRawEntriesSurviveSessionFinalizationAndRemainVehicleScoped() throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let rawAppender = GRDBConnectionSessionRawLogTestAppender(queue: queue)
        let vehicle = VehicleProfile(vin: "TESTVIN-ZD8", name: "BRZ")
        var session = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            vehicle: ConnectionSessionVehicle(profile: vehicle)
        )
        try repository.save(session)

        try rawAppender.append(
            OBDRawResponseObservation(
                observedAt: Date(timeIntervalSince1970: 101),
                batchElapsedNanoseconds: 4_200_000,
                request: OBDPIDRequest(service: 0x01, pid: 0x0C),
                payload: [0x1A, 0xF8]
            ),
            to: session.id
        )
        try rawAppender.append(
            OBDRawResponseObservation(
                observedAt: Date(timeIntervalSince1970: 102),
                batchElapsedNanoseconds: 5_100_000,
                request: OBDPIDRequest(service: 0x01, pid: 0x05),
                payload: [0x85]
            ),
            to: session.id
        )
        session.endedAt = Date(timeIntervalSince1970: 110)
        session.endReason = .userDisconnected
        try repository.save(session)

        let loaded = try XCTUnwrap(repository.sessions(for: "account").first)
        let entries = try repository.entries(for: session.id)

        XCTAssertEqual(loaded.vehicle?.displayIdentifier, "TESTVIN-ZD8")
        XCTAssertEqual(loaded.rawLogSummary.recordCount, 2)
        XCTAssertEqual(loaded.rawLogSummary.byteCount, 3)
        XCTAssertEqual(loaded.rawLogSummary.localState, .available)
        XCTAssertEqual(loaded.rawLogSummary.cloudState, .pending)
        XCTAssertEqual(entries.map(\.sequence), [0, 1])
        XCTAssertEqual(entries.map(\.payload), [[0x1A, 0xF8], [0x85]])
    }

    /// 一覧表示のRaw集計は壊れた概要列ではなく実際の子ログ行を使用します。
    ///
    /// 責務: ローカルRaw保有セッションの表示件数と容量を実ログから復元できることを確認します。
    func testSessionsUseActualRawRowsForLocalSummary() throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let rawAppender = GRDBConnectionSessionRawLogTestAppender(queue: queue)
        let session = ConnectionSession(accountIdentifier: "account")
        try repository.save(session)
        try rawAppender.append(
            OBDRawResponseObservation(
                observedAt: Date(),
                batchElapsedNanoseconds: 1,
                request: OBDPIDRequest(service: 0x01, pid: 0x0C),
                payload: [0x01, 0x02, 0x03]
            ),
            to: session.id
        )
        try queue.write { database in
            try database.execute(
                sql: "UPDATE connection_sessions SET rawRecordCount = 99, rawByteCount = 999, localRawState = 'empty' WHERE id = ?",
                arguments: [session.id.rawValue.uuidString.lowercased()]
            )
        }

        let loaded = try XCTUnwrap(repository.sessions(for: "account").first)

        XCTAssertEqual(loaded.rawLogSummary.recordCount, 1)
        XCTAssertEqual(loaded.rawLogSummary.byteCount, 3)
        XCTAssertEqual(loaded.rawLogSummary.localState, .available)
    }

    /// セッション単位削除は所有者を確認して子Rawログも物理削除します。
    ///
    /// 責務: 1件の所有者確認済みセッション削除が別アカウントを保持してCascade削除することを確認します。
    func testDeleteSessionRemovesOnlyOwnedSessionAndRawEntries() throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let rawAppender = GRDBConnectionSessionRawLogTestAppender(queue: queue)
        let deleted = ConnectionSession(accountIdentifier: "account")
        let retained = ConnectionSession(accountIdentifier: "other")
        try repository.save(deleted)
        try repository.save(retained)
        try rawAppender.append(
            OBDRawResponseObservation(
                observedAt: Date(),
                batchElapsedNanoseconds: 1,
                request: OBDPIDRequest(service: 0x01, pid: 0x0D),
                payload: [0x20]
            ),
            to: deleted.id
        )

        XCTAssertThrowsError(try repository.deleteSession(deleted.id, for: "other"))
        try repository.deleteSession(deleted.id, for: "account")

        XCTAssertTrue(try repository.sessions(for: "account").isEmpty)
        XCTAssertTrue(try repository.entries(for: deleted.id).isEmpty)
        XCTAssertEqual(try repository.sessions(for: "other").map(\.id), [retained.id])
    }

    /// Mac取込証跡と集計を残したまま現在端末のRaw Payloadだけを除去します。
    ///
    /// 責務: iPhoneローカル除去が履歴、車両、件数、およびMac受領証を破壊しないことを確認します。
    func testLocalRemovalKeepsSummaryAndMatchingMacReceipt() throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let rawAppender = GRDBConnectionSessionRawLogTestAppender(queue: queue)
        var session = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 100))
        try repository.save(session)
        try rawAppender.append(
            OBDRawResponseObservation(
                observedAt: Date(timeIntervalSince1970: 101),
                batchElapsedNanoseconds: 2_000_000,
                request: OBDPIDRequest(service: 0x01, pid: 0x0D),
                payload: [0x32]
            ),
            to: session.id
        )
        session.endedAt = Date(timeIntervalSince1970: 102)
        session.endReason = .userDisconnected
        try repository.save(session)
        try repository.markCloudUploaded(sessionID: session.id, manifestDigest: "digest")
        let receipt = ConnectionSessionMacImportReceipt(
            deviceID: "mac-installation",
            deviceName: "Garage Mac",
            importedAt: Date(timeIntervalSince1970: 103),
            manifestDigest: "digest"
        )
        try repository.markMacImported(receipt, sessionID: session.id)

        try repository.removeLocalEntries(for: session.id)

        let loaded = try XCTUnwrap(repository.sessions(for: "account").first)
        XCTAssertEqual(loaded.rawLogSummary.recordCount, 1)
        XCTAssertEqual(loaded.rawLogSummary.byteCount, 1)
        XCTAssertEqual(loaded.rawLogSummary.localState, .removed)
        XCTAssertEqual(loaded.rawLogSummary.manifestDigest, "digest")
        XCTAssertEqual(loaded.rawLogSummary.macImportReceipt, receipt)
        XCTAssertTrue(loaded.rawLogSummary.isDurablyImportedByMac)
        XCTAssertTrue(try repository.entries(for: session.id).isEmpty)
    }

    /// 明示ダウンロードした同一セッションIDのRawログを繰り返しローカルへ復元します。
    ///
    /// 責務: ローカル除去とRaw再取込を繰り返してもPayloadと一致するMac受領証を保持することを確認します。
    func testRawTransferImportRestoresRemovedPayloadBySessionID() throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let rawAppender = GRDBConnectionSessionRawLogTestAppender(queue: queue)
        var session = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 100))
        try repository.save(session)
        try rawAppender.append(
            OBDRawResponseObservation(
                observedAt: Date(timeIntervalSince1970: 101),
                batchElapsedNanoseconds: 2_000_000,
                request: OBDPIDRequest(service: 0x01, pid: 0x0D),
                payload: [0x32]
            ),
            to: session.id
        )
        session.endedAt = Date(timeIntervalSince1970: 102)
        session.endReason = .userDisconnected
        try repository.save(session)
        let uploadedSession = try XCTUnwrap(repository.sessions(for: "account").first)
        let uploadedEntries = try repository.entries(for: session.id)
        let transfer = VerifiedConnectionSessionTransfer(
            package: ConnectionSessionTransferPackage(session: uploadedSession, entries: uploadedEntries),
            manifestDigest: "digest"
        )
        try repository.markCloudUploaded(sessionID: session.id, manifestDigest: "digest")
        let receipt = ConnectionSessionMacImportReceipt(
            deviceID: "mac-installation",
            deviceName: "Garage Mac",
            importedAt: Date(timeIntervalSince1970: 103),
            manifestDigest: "digest"
        )
        try repository.markMacImported(receipt, sessionID: session.id)
        try repository.removeLocalEntries(for: session.id)

        try repository.importVerifiedTransfer(transfer)

        let loaded = try XCTUnwrap(repository.sessions(for: "account").first)
        XCTAssertEqual(loaded.rawLogSummary.localState, .available)
        XCTAssertEqual(loaded.rawLogSummary.macImportReceipt, receipt)
        XCTAssertEqual(try repository.entries(for: session.id), uploadedEntries)

        try repository.removeLocalEntries(for: session.id)
        try repository.importVerifiedTransfer(transfer)

        let repeatedlyLoaded = try XCTUnwrap(repository.sessions(for: "account").first)
        XCTAssertEqual(repeatedlyLoaded.rawLogSummary.localState, .available)
        XCTAssertEqual(repeatedlyLoaded.rawLogSummary.macImportReceipt, receipt)
        XCTAssertEqual(try repository.entries(for: session.id), uploadedEntries)
    }

    /// 同一Manifestの空ログセッション再受信では既存のMac受領証を保持します。
    ///
    /// 責務: メタデータのみのセッション取込が冪等で受領証を再生成不要にすることを確認します。
    func testRepeatedMetadataOnlyTransferImportPreservesMacReceipt() throws {
        let repository = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        var session = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 100))
        session.endedAt = Date(timeIntervalSince1970: 102)
        session.endReason = .userDisconnected
        try repository.save(session)
        let transfer = VerifiedConnectionSessionTransfer(
            package: ConnectionSessionTransferPackage(session: session, entries: []),
            manifestDigest: "digest"
        )
        try repository.markCloudUploaded(sessionID: session.id, manifestDigest: "digest")
        let receipt = ConnectionSessionMacImportReceipt(
            deviceID: "mac-installation",
            deviceName: "Garage Mac",
            importedAt: Date(timeIntervalSince1970: 103),
            manifestDigest: "digest"
        )
        try repository.markMacImported(receipt, sessionID: session.id)

        try repository.importVerifiedTransfer(transfer)

        let loaded = try XCTUnwrap(repository.sessions(for: "account").first)
        XCTAssertEqual(loaded.rawLogSummary.localState, .empty)
        XCTAssertEqual(loaded.rawLogSummary.macImportReceipt, receipt)
        XCTAssertTrue(try repository.entries(for: session.id).isEmpty)
    }

    /// Raw転送にセッション日時を含めずローカル概要を保持します。
    ///
    /// 責務: セッションID基準のRaw取込がローカルの高精度日時を変更しないことを確認します。
    func testRawTransferPreservesHigherPrecisionLocalSessionMetadata() throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let rawAppender = GRDBConnectionSessionRawLogTestAppender(queue: queue)
        var session = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100.123_456)
        )
        try repository.save(session)
        try rawAppender.append(
            OBDRawResponseObservation(
                observedAt: Date(timeIntervalSince1970: 101.123_456),
                batchElapsedNanoseconds: 2_000_000,
                request: OBDPIDRequest(service: 0x01, pid: 0x0D),
                payload: [0x32]
            ),
            to: session.id
        )
        session.endedAt = Date(timeIntervalSince1970: 102.123_456)
        session.endReason = .userDisconnected
        try repository.save(session)
        let localSession = try XCTUnwrap(repository.sessions(for: "account").first)
        let localEntries = try repository.entries(for: session.id)
        try repository.markCloudUploaded(sessionID: session.id, manifestDigest: "same-manifest")
        var roundedSession = localSession
        roundedSession.endedAt = Date(timeIntervalSince1970: 102.123)
        var roundedEntry = try XCTUnwrap(localEntries.first)
        roundedEntry = ConnectionSessionRawLogEntry(
            sequence: roundedEntry.sequence,
            observedAt: Date(timeIntervalSince1970: 101.123),
            batchElapsedNanoseconds: roundedEntry.batchElapsedNanoseconds,
            service: roundedEntry.service,
            pid: roundedEntry.pid,
            payload: roundedEntry.payload
        )
        let transfer = VerifiedConnectionSessionTransfer(
            package: ConnectionSessionTransferPackage(session: roundedSession, entries: [roundedEntry]),
            manifestDigest: "same-manifest"
        )

        try repository.importVerifiedTransfer(transfer)

        XCTAssertEqual(try repository.entries(for: session.id), [roundedEntry])
        XCTAssertEqual(try XCTUnwrap(repository.sessions(for: "account").first).endedAt, localSession.endedAt)
    }

    /// JSONのミリ秒日時を含むRaw転送をGRDBの日時表現差で拒否しません。
    ///
    /// 責務: CloudKit Codec往復後のRawログを永続化精度内の日時差として復元できることを確認します。
    func testRawTransferAcceptsDateRepresentationAfterCloudCodecRoundTrip() throws {
        let repository = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        var session = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 1_784_982_574.817)
        )
        session.endedAt = Date(timeIntervalSince1970: 1_784_982_588.797)
        session.endReason = .userDisconnected
        try repository.save(session)
        let entry = ConnectionSessionRawLogEntry(
            sequence: 0,
            observedAt: Date(timeIntervalSince1970: 1_784_982_575.123),
            batchElapsedNanoseconds: 22_000,
            service: 0x01,
            pid: 0x04,
            payload: [0x45]
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        let encoded = try encoder.encode(ConnectionSessionTransferPackage(session: session, entries: [entry]))
        let downloadedPackage = try decoder.decode(ConnectionSessionTransferPackage.self, from: encoded)

        try repository.restoreVerifiedTransfer(
            VerifiedConnectionSessionTransfer(package: downloadedPackage, manifestDigest: "digest")
        )

        let stored = try XCTUnwrap(repository.entries(for: session.id).first)
        XCTAssertEqual(stored.sequence, entry.sequence)
        XCTAssertEqual(stored.observedAt.timeIntervalSince1970, entry.observedAt.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(stored.batchElapsedNanoseconds, entry.batchElapsedNanoseconds)
        XCTAssertEqual(stored.service, entry.service)
        XCTAssertEqual(stored.pid, entry.pid)
        XCTAssertEqual(stored.payload, entry.payload)
    }

    /// 同一Manifest再取込時に欠落した車両と取得端末メタデータを復旧します。
    ///
    /// 責務: ローカル列だけが欠落した同期済みセッションを検証済みPayloadから非破壊で自己修復できることを確認します。
    func testRepeatedTransferImportRepairsMissingVehicleAndAcquisitionDevice() throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let vehicle = ConnectionSessionVehicle(
            id: VehicleID(),
            name: "BRZ",
            displayIdentifier: "ZD8"
        )
        let acquisitionDevice = ConnectionSessionAcquisitionDevice(platform: .iPhone, name: "iPhone 17 Pro")
        var session = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            vehicle: vehicle,
            acquisitionDevice: acquisitionDevice
        )
        session.endedAt = Date(timeIntervalSince1970: 110)
        session.endReason = .userDisconnected
        let metadata = ConnectionSessionCloudMetadata(session: session, manifestDigest: "digest")
        try repository.importCloudMetadata(metadata)
        try queue.write { database in
            try database.execute(
                sql: "UPDATE connection_sessions SET vehicleID = NULL, vehicleName = NULL, vehicleDisplayIdentifier = NULL, acquisitionPlatform = NULL, acquisitionDeviceName = NULL WHERE id = ?",
                arguments: [session.id.rawValue.uuidString.lowercased()]
            )
        }

        try repository.importCloudMetadata(metadata)

        let repaired = try XCTUnwrap(repository.sessions(for: "account").first)
        XCTAssertEqual(repaired.vehicle, vehicle)
        XCTAssertEqual(repaired.acquisitionDevice, acquisitionDevice)
        XCTAssertEqual(repaired.rawLogSummary.cloudState, .uploaded)
        XCTAssertEqual(repaired.rawLogSummary.manifestDigest, "digest")
    }

    /// 同じRawログを持つ旧形式Manifestを検証済み転送Manifestへ整合させます。
    ///
    /// 責務: 端末固有同期状態だけでDigestが変わった既存セッションを内容競合として拒否しないことを確認します。
    func testEquivalentTransferReconcilesStaleManifestWithoutReplacingRawEntries() throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let rawAppender = GRDBConnectionSessionRawLogTestAppender(queue: queue)
        var session = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 100))
        try repository.save(session)
        try rawAppender.append(
            OBDRawResponseObservation(
                observedAt: Date(timeIntervalSince1970: 101),
                batchElapsedNanoseconds: 2_000_000,
                request: OBDPIDRequest(service: 0x01, pid: 0x0D),
                payload: [0x32]
            ),
            to: session.id
        )
        session.endedAt = Date(timeIntervalSince1970: 102)
        session.endReason = .userDisconnected
        try repository.save(session)
        let transferredSession = try XCTUnwrap(repository.sessions(for: "account").first)
        let entries = try repository.entries(for: session.id)
        try repository.markCloudUploaded(sessionID: session.id, manifestDigest: "stale-local-manifest")
        let transfer = VerifiedConnectionSessionTransfer(
            package: ConnectionSessionTransferPackage(session: transferredSession, entries: entries),
            manifestDigest: "verified-remote-manifest"
        )

        try repository.importVerifiedTransfer(transfer)

        let reconciled = try XCTUnwrap(repository.sessions(for: "account").first)
        XCTAssertEqual(reconciled.rawLogSummary.manifestDigest, "verified-remote-manifest")
        XCTAssertEqual(reconciled.rawLogSummary.cloudState, .uploaded)
        XCTAssertEqual(try repository.entries(for: session.id), entries)
    }

    /// Raw転送は同じセッションIDの表示メタデータを変更しません。
    ///
    /// 責務: Raw Payload取込とセッション概要更新が独立した所有境界であることを確認します。
    func testRawTransferDoesNotOverwriteSessionMetadata() throws {
        let repository = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        var session = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 100))
        session.endedAt = Date(timeIntervalSince1970: 102)
        session.endReason = .userDisconnected
        try repository.save(session)
        try repository.markCloudUploaded(sessionID: session.id, manifestDigest: "local-manifest")
        var conflicting = session
        conflicting.endReason = .connectionLost
        let transfer = VerifiedConnectionSessionTransfer(
            package: ConnectionSessionTransferPackage(session: conflicting, entries: []),
            manifestDigest: "remote-manifest"
        )

        try repository.importVerifiedTransfer(transfer)

        let restored = try XCTUnwrap(repository.sessions(for: "account").first)
        XCTAssertEqual(restored.endReason, .userDisconnected)
        XCTAssertEqual(restored.rawLogSummary.manifestDigest, "remote-manifest")
    }

    /// 同じアカウントのRawログを登録車両IDごとにセッション境界付きで抽出します。
    ///
    /// 責務: 将来の学習入力が別車両のRawレコードを混在させず取得できることを確認します。
    func testVehicleScopedEntriesExcludeOtherVehicles() throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let rawAppender = GRDBConnectionSessionRawLogTestAppender(queue: queue)
        let firstVehicle = VehicleProfile(vin: "FIRST-VIN", name: "First BRZ")
        let secondVehicle = VehicleProfile(vin: "SECOND-VIN", name: "Second BRZ")
        var firstSession = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            vehicle: ConnectionSessionVehicle(profile: firstVehicle)
        )
        var secondSession = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 200),
            vehicle: ConnectionSessionVehicle(profile: secondVehicle)
        )
        try repository.save(firstSession)
        try repository.save(secondSession)
        try rawAppender.append(
            OBDRawResponseObservation(
                observedAt: Date(timeIntervalSince1970: 101),
                batchElapsedNanoseconds: 1_000_000,
                request: OBDPIDRequest(service: 0x01, pid: 0x0C),
                payload: [0x01]
            ),
            to: firstSession.id
        )
        try rawAppender.append(
            OBDRawResponseObservation(
                observedAt: Date(timeIntervalSince1970: 201),
                batchElapsedNanoseconds: 2_000_000,
                request: OBDPIDRequest(service: 0x01, pid: 0x0D),
                payload: [0x02]
            ),
            to: secondSession.id
        )
        firstSession.endedAt = Date(timeIntervalSince1970: 110)
        firstSession.endReason = .userDisconnected
        secondSession.endedAt = Date(timeIntervalSince1970: 210)
        secondSession.endReason = .userDisconnected
        try repository.save(firstSession)
        try repository.save(secondSession)

        let extracted = try repository.entries(for: firstVehicle.id, accountIdentifier: "account")

        XCTAssertEqual(extracted.map(\.vehicleID), [firstVehicle.id])
        XCTAssertEqual(extracted.map(\.sessionID), [firstSession.id])
        XCTAssertEqual(extracted.map(\.sessionStartedAt), [Date(timeIntervalSince1970: 100)])
        XCTAssertEqual(extracted.map(\.entry.payload), [[0x01]])
        XCTAssertTrue(try repository.entries(for: firstVehicle.id, accountIdentifier: "other-account").isEmpty)
    }

    /// アカウント削除は対象アカウントのセッションと全Rawログだけを削除します。
    ///
    /// 責務: ローカル運転データ全削除が別アカウントを保持しつつ子RawログをCascade削除することを確認します。
    func testDeleteSessionsRemovesAccountHistoryAndRawEntries() throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let rawAppender = GRDBConnectionSessionRawLogTestAppender(queue: queue)
        let deletedSession = ConnectionSession(accountIdentifier: "delete-account", startedAt: Date(timeIntervalSince1970: 100))
        let retainedSession = ConnectionSession(accountIdentifier: "retain-account", startedAt: Date(timeIntervalSince1970: 200))
        try repository.save(deletedSession)
        try repository.save(retainedSession)
        try rawAppender.append(
            OBDRawResponseObservation(
                observedAt: Date(timeIntervalSince1970: 101),
                batchElapsedNanoseconds: 1_000_000,
                request: OBDPIDRequest(service: 0x01, pid: 0x0C),
                payload: [0x12, 0x34]
            ),
            to: deletedSession.id
        )
        try rawAppender.append(
            OBDRawResponseObservation(
                observedAt: Date(timeIntervalSince1970: 201),
                batchElapsedNanoseconds: 2_000_000,
                request: OBDPIDRequest(service: 0x01, pid: 0x0D),
                payload: [0x56]
            ),
            to: retainedSession.id
        )

        try repository.deleteSessions(for: "delete-account")

        XCTAssertTrue(try repository.sessions(for: "delete-account").isEmpty)
        XCTAssertTrue(try repository.entries(for: deletedSession.id).isEmpty)
        XCTAssertEqual(try repository.sessions(for: "retain-account").map(\.id), [retainedSession.id])
        XCTAssertEqual(try repository.entries(for: retainedSession.id).map(\.payload), [[0x56]])
    }
}
